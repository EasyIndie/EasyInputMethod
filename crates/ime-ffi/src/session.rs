//! 会话 ABI（`docs/技术方案.md` §5.3）。
//!
//! 不透明句柄 `ImeSession` 包装 [`ime_core::Session`]。默认用内置样本引擎（见
//! [`crate::samples`]）；[`ime_session_new_with_data`] 可从真实 TSV 数据文件加载。
//! 线程绑定：同一会话仅限单线程使用。
//!
//! 候选指针与缓冲区指针为借用，有效期至下一次会话变更
//! （`key` / `select` / `set_mode` / `reset` / `focus_out`）。

use std::ffi::{c_char, CString};
use std::ptr;
use std::sync::Arc;

use ime_core::{CandidateSource, Engine, InputMode, KeyOutcome, Session};
use ime_pinyin::PinyinEngine;
use ime_table::CodeTableEngine;

use crate::variant::VariantMap;

use crate::error::{
    catch_ptr, catch_status, catch_value, cstr_arg, IME_ERR_DISABLED, IME_ERR_INVALID_INPUT,
    IME_ERR_IO, IME_ERR_NULL, IME_OK,
};
use crate::samples;

/// 键被消费，候选已更新（与 `ime_session_key` 返回值一致）。
pub const IME_KEY_CONSUMED: i32 = 0;
/// 键触发了上屏，调用方应随后取 `ime_session_commit`。
pub const IME_KEY_COMMITTED: i32 = 1;
/// 键与本输入法无关，宿主应透传给系统。
pub const IME_KEY_PASS_THROUGH: i32 = 2;
/// [`ime_session_select`] 选中了分段候选：没有上屏，组合继续（ADR-330）。
pub const IME_SELECT_PARTIAL: i32 = 1;

/// 候选来源（与 C 头文件 `IME_SOURCE_*` 一致）。
const SOURCE_CODE_TABLE: i32 = 0;
const SOURCE_PINYIN: i32 = 1;
const SOURCE_PHRASE: i32 = 2;
const SOURCE_DYNAMIC: i32 = 3;

/// 库所有的 UTF-8 字符串（调用方负责 [`ime_string_free`]）。
#[repr(C)]
#[derive(Clone, Copy)]
pub struct ImeString {
    /// NUL 结尾 UTF-8；空串为 `""`，绝不 `NULL`。
    pub data: *const c_char,
    /// 字节长度（不含结尾 NUL）。
    pub len: u32,
}

/// 一个候选（借用自会话）。
#[repr(C)]
#[derive(Clone, Copy)]
pub struct ImeCandidate {
    /// 候选文本（UTF-8）。
    pub text: *const c_char,
    /// 五笔码或拼音（UTF-8）。
    pub code: *const c_char,
    pub weight: i32,
    /// [`CandidateSource`] 映射：0=码表、1=拼音、2=词组。
    pub source: i32,
    /// 是否为前缀预测候选（0/1）。
    pub is_prefix: i32,
}

/// 候选列表（借用自会话，见模块注释）。
#[repr(C)]
#[derive(Clone, Copy)]
pub struct ImeCandidates {
    pub items: *const ImeCandidate,
    pub len: u32,
}

/// 会话句柄（不透明）。
pub struct ImeSession {
    session: Session,
    /// 会话候选的 FFI 视图；`text`/`code` 指针指向 `session` 内的字符串，
    /// 在下次会话变更前保持有效。
    ffi_candidates: Vec<ImeCandidate>,
    /// 组合缓冲区的 NUL 结尾视图（借用给 C/Swift），随会话变更刷新。
    ffi_buffer: Option<CString>,
    batch_learning: bool,
    /// Fixed at construction: practice sessions never touch the personal dictionary.
    practice: bool,
    dictionary: Option<ime_dict::Store>,
    dictionary_read_failed: bool,
    dictionary_write_failed: bool,
    dictionary_operation_error: Option<String>,
    ffi_strings: Vec<(Option<CString>, Option<CString>)>,
    /// 简→繁转换表（懒加载，键为 `variant_path`；ADR-082）。
    variant: Option<Arc<VariantMap>>,
    /// 简→繁表路径（由宿主注入 `ime_session_set_variant_data`）；未注入为 `None`。
    variant_path: Option<String>,
    /// 是否输出繁体（来自配置 `input.chinese_variant`）。
    traditional: bool,
    variant_error: i32,
    variant_attempted: bool,
}

fn source_to_int(source: CandidateSource) -> i32 {
    match source {
        CandidateSource::CodeTable => SOURCE_CODE_TABLE,
        CandidateSource::Pinyin => SOURCE_PINYIN,
        CandidateSource::Phrase => SOURCE_PHRASE,
        CandidateSource::Dynamic => SOURCE_DYNAMIC,
    }
}

/// Select user entries without cloning the whole prefix result.
fn user_candidates(
    entries: &ime_dict::Entries,
    buffer: &str,
    mode: InputMode,
    max: usize,
) -> Vec<ime_core::Candidate> {
    use std::cmp::Reverse;
    use std::collections::BinaryHeap;
    if max == 0 {
        return Vec::new();
    }
    let schemes: &[&str] = match mode {
        InputMode::WubiOnly => &["wubi"],
        InputMode::PinyinOnly => &["pinyin"],
        InputMode::Mixed => &["wubi", "pinyin"],
    };
    let mut best = BinaryHeap::with_capacity(max);
    for scheme in schemes {
        let scheme = *scheme;
        // 键按 (scheme, code, text) 排序：用 range 直接跳到前缀区间，避免全表扫描（T-MVP-07）。
        let start = (scheme.to_string(), buffer.to_string(), String::new());
        for ((s, code, text), count) in entries.range(start..) {
            if s.as_str() != scheme || !code.starts_with(buffer) {
                break;
            }
            let wubi = scheme == "wubi";
            // 与核心排序一致：权重（使用次数）优先，精确码只在同权重时抢先（ADR-393）。
            let rank = (
                wubi,
                *count,
                code.as_str() == buffer,
                Reverse(text.as_str()),
                Reverse(code.as_str()),
            );
            if best.len() < max {
                best.push(Reverse(rank));
            } else if best.peek().is_some_and(|lowest| rank > lowest.0) {
                best.pop();
                best.push(Reverse(rank));
            }
        }
    }
    best.into_iter()
        .map(|Reverse((wubi, _, exact, Reverse(text), Reverse(code)))| {
            let mut c = ime_core::Candidate::new(
                text,
                code,
                0,
                if wubi {
                    CandidateSource::CodeTable
                } else {
                    CandidateSource::Pinyin
                },
            );
            c.is_prefix = !exact;
            // ADR-396：用户词库条目走单独的档位（选择次数 ≥2 时排在码表候选之前）。
            c.is_user_word = true;
            c
        })
        .collect()
}

impl ImeSession {
    /// 用内置样本引擎创建会话（供 CLI 冒烟 / 无数据文件场景）。
    fn new() -> Box<ImeSession> {
        let wubi: Box<dyn Engine> = Box::new(CodeTableEngine::new(samples::wubi_table(), 4));
        let pinyin: Box<dyn Engine> =
            Box::new(PinyinEngine::new(Box::new(samples::pinyin_backend()), 32));
        ImeSession::from_engines(InputMode::Mixed, Some(wubi), Some(pinyin))
    }

    /// 组装会话并建立初始 FFI 视图。
    fn from_engines(
        mode: InputMode,
        wubi: Option<Box<dyn Engine>>,
        pinyin: Option<Box<dyn Engine>>,
    ) -> Box<ImeSession> {
        let mut session = Session::new(mode);
        if let Some(e) = wubi {
            session.set_wubi_engine(e);
        }
        if let Some(e) = pinyin {
            session.set_pinyin_engine(e);
        }
        let mut s = Box::new(ImeSession {
            session,
            ffi_candidates: Vec::new(),
            ffi_buffer: None,
            batch_learning: false,
            practice: false,
            dictionary: None,
            dictionary_read_failed: false,
            dictionary_write_failed: false,
            dictionary_operation_error: None,
            ffi_strings: Vec::new(),
            variant: None,
            variant_path: None,
            traditional: false,
            variant_error: IME_OK,
            variant_attempted: false,
        });
        s.refresh();
        s
    }

    /// 按需载入简→繁表（仅首次需要繁体时解析；ADR-082）。
    fn ensure_variant(&mut self) -> Option<Arc<VariantMap>> {
        if !self.variant_attempted {
            self.variant_attempted = true;
            match self
                .variant_path
                .as_deref()
                .ok_or(IME_ERR_IO)
                .and_then(crate::data::variant)
            {
                Ok(map) => {
                    self.variant = Some(map);
                    self.variant_error = IME_OK;
                }
                Err(code) => {
                    self.variant = None;
                    self.variant_error = code;
                }
            }
        }
        self.variant.clone()
    }

    fn ensure_dictionary(&mut self) {
        if self.practice {
            self.dictionary = None;
            return;
        }
        if self.dictionary.is_none() {
            match ime_dict::Store::load(crate::config::user_dictionary_path()) {
                Ok(store) => {
                    self.dictionary = Some(store);
                    self.dictionary_read_failed = false;
                }
                Err(_) => {
                    self.dictionary_read_failed = true;
                }
            }
        }
    }
    fn personalize(&mut self) {
        if self.practice {
            return;
        }
        let Some(store) = self.dictionary.as_mut() else {
            return;
        };
        self.dictionary_read_failed = store.refresh().is_err();
        if !self.session.composing() {
            return;
        }
        let mode = self.session.mode();
        let buffer = self.session.buffer();
        let extra = user_candidates(store.entries(), buffer, mode, 256);
        self.session.personalize(extra, |c| {
            let scheme = if c.source == CandidateSource::Pinyin {
                "pinyin"
            } else {
                "wubi"
            };
            let code: String = c.code.chars().filter(|c| !c.is_whitespace()).collect();
            store
                .entries()
                .get(&(scheme.into(), code, c.text.clone()))
                .copied()
                .unwrap_or(0)
        });
    }
    fn learn(&mut self, candidate: Option<ime_core::Candidate>, preferred: bool, input: &str) {
        if self.practice {
            let _ = self.session.take_assembled();
            return;
        }
        let Some(c) = candidate else {
            return;
        };
        // 日期/时间候选来自环境而不是用户选择，学进词库只会污染（ADR-342）。
        if c.source == CandidateSource::Dynamic {
            return;
        }
        let Some(store) = self.dictionary.as_mut() else {
            return;
        };
        let scheme = if c.source == CandidateSource::Pinyin {
            "pinyin"
        } else {
            "wubi"
        };
        let code: String = c.code.chars().filter(|c| !c.is_whitespace()).collect();
        let result = if preferred && scheme == "wubi" {
            store.learn_preferred(&code, &c.text, input)
        } else if self.batch_learning {
            store.stage(scheme, &code, &c.text)
        } else {
            store.learn(scheme, &code, &c.text)
        };
        // Both writes belong to one selection. A successful phrase update cannot
        // erase a failure to save its last segment (or vice versa).
        self.dictionary_write_failed = result.is_err();
        if result.is_ok() {
            // Store::update refreshes the backing file before writing it.
            self.dictionary_read_failed = false;
        }
        if let Some((code, text)) = self.session.take_assembled() {
            if (2..=8).contains(&text.chars().count()) {
                self.dictionary_write_failed |= store.learn("pinyin", &code, &text).is_err();
            }
        }
    }

    /// 由核心候选重建 FFI 视图（指针借用核心 `Candidate` 的字符串缓冲）。
    fn refresh(&mut self) {
        let traditional = self.traditional;
        let variant = if traditional {
            self.ensure_variant()
        } else {
            None
        };
        self.ffi_strings = self
            .session
            .candidates()
            .iter()
            .map(|c| {
                let text = match (&variant, traditional) {
                    (Some(map), true) => map.to(&c.text),
                    _ => c.text.clone(),
                };
                (CString::new(text).ok(), CString::new(c.code.as_str()).ok())
            })
            .collect();
        let mut view: Vec<ImeCandidate> = Vec::with_capacity(self.session.candidates().len());
        for (c, (text, code)) in self.session.candidates().iter().zip(&self.ffi_strings) {
            view.push(ImeCandidate {
                text: text.as_ref().map_or(ptr::null(), |s| s.as_ptr()),
                code: code.as_ref().map_or(ptr::null(), |s| s.as_ptr()),
                weight: c.weight,
                source: source_to_int(c.source),
                is_prefix: i32::from(c.is_prefix),
            });
        }
        self.ffi_candidates = view;
        // 宿主看到的是预编辑（分段选词已选定的文字 + 余码，ADR-330）。
        self.ffi_buffer = CString::new(self.session.preedit()).ok();
    }
}

/// 创建会话（内置样本引擎，`Mixed` 模式）；失败返回 `NULL`。
#[no_mangle]
pub extern "C" fn ime_session_new() -> *mut ImeSession {
    catch_ptr(|| Ok(Box::into_raw(ImeSession::new())))
}

/// 从真实数据文件创建会话（`Mixed` 模式）。
///
/// - `wubi_path`：五笔码表 TSV（必填，`code\ttext\tweight`）；
/// - `pinyin_chars_path`：拼音字表 TSV；为 `NULL` 时不启用拼音；
/// - `pinyin_words_path`：拼音词表 TSV；为 `NULL` 时只用字表（单音节）。
///
/// 任一路径非法、文件不存在或解析失败，返回 `NULL`（不 panic）。
fn new_with_data_from_paths(
    wubi_path: *const c_char,
    pinyin_chars_path: *const c_char,
    pinyin_words_path: *const c_char,
    practice: bool,
) -> *mut ImeSession {
    catch_ptr(|| {
        // SAFETY：契约见 `cstr_arg`。
        let wubi_path = unsafe { cstr_arg(wubi_path)? };
        let wubi: Box<dyn Engine> = Box::new(CodeTableEngine::new_shared(
            crate::data::wubi(wubi_path)?,
            4,
        ));
        let pinyin: Option<Box<dyn Engine>> = if pinyin_chars_path.is_null() {
            None
        } else {
            // SAFETY：契约见 `cstr_arg`（已确认非 NULL）。
            let chars = unsafe { cstr_arg(pinyin_chars_path)? };
            let words = if pinyin_words_path.is_null() {
                None
            } else {
                // SAFETY：同上。
                Some(unsafe { cstr_arg(pinyin_words_path)? })
            };
            Some(Box::new(PinyinEngine::new_shared(
                crate::data::pinyin(chars, words)?,
                32,
            )))
        };
        let mut s = ImeSession::from_engines(InputMode::Mixed, Some(wubi), pinyin);
        s.practice = practice;
        Ok(Box::into_raw(s))
    })
}

#[no_mangle]
pub extern "C" fn ime_session_new_with_data(
    wubi_path: *const c_char,
    pinyin_chars_path: *const c_char,
    pinyin_words_path: *const c_char,
) -> *mut ImeSession {
    new_with_data_from_paths(wubi_path, pinyin_chars_path, pinyin_words_path, false)
}

/// 创建练习用途会话：复用加载器与配置，永不读写个人词库。
#[no_mangle]
pub extern "C" fn ime_session_new_for_practice(
    wubi_path: *const c_char,
    pinyin_chars_path: *const c_char,
    pinyin_words_path: *const c_char,
) -> *mut ImeSession {
    new_with_data_from_paths(wubi_path, pinyin_chars_path, pinyin_words_path, true)
}

/// 释放会话；`NULL` 为安全 no-op。
#[no_mangle]
pub extern "C" fn ime_session_free(session: *mut ImeSession) {
    if session.is_null() {
        return;
    }
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        // SAFETY：指针由 `ime_session_new` 产生，且调用方保证只释放一次。
        unsafe { drop(Box::from_raw(session)) };
    }));
}

/// 注入简→繁转换表（宿主在创建会话后调用；路径非法返回负错误码）。
#[no_mangle]
pub extern "C" fn ime_session_set_variant_data(
    session: *mut ImeSession,
    path: *const c_char,
) -> i32 {
    catch_status(|| {
        // SAFETY：契约见模块注释。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        // SAFETY：契约见 `cstr_arg`。
        let path = unsafe { cstr_arg(path)? };
        // Lazy registration (ADR-097): first traditional use validates readability and contents.
        s.variant_path = Some(path.to_string());
        s.variant = None;
        s.variant_attempted = false;
        s.variant_error = IME_OK;
        s.refresh();
        Ok(IME_OK)
    })
}

/// Query the resource error without forcing a lazy load.
#[no_mangle]
pub extern "C" fn ime_session_variant_error(session: *const ImeSession) -> i32 {
    catch_status(|| {
        // SAFETY: a non-null pointer must identify a live session.
        let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
        Ok(s.variant_error)
    })
}

/// Whether the current output can actually use the traditional map.
#[no_mangle]
pub extern "C" fn ime_session_is_traditional(session: *const ImeSession) -> i32 {
    catch_status(|| {
        // SAFETY: a non-null pointer must identify a live session.
        let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
        Ok(i32::from(s.traditional && s.variant.is_some()))
    })
}

/// 喂入一个 Unicode 码点（等价 `Session::handle_key`）。
///
/// 成功时返回 `IME_KEY_*`（`0` 消费 / `1` 上屏 / `2` 透传）；失败返回负数错误码。
#[no_mangle]
pub extern "C" fn ime_session_key(session: *mut ImeSession, codepoint: u32) -> i32 {
    catch_status(|| {
        // SAFETY：契约见模块注释（仅单线程使用）。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        let ch = char::from_u32(codepoint).ok_or(IME_ERR_INVALID_INPUT)?;
        // 选词键的判定与核心同源（含 `;` / `'`，ADR-327），学到的才是用户真正选的那个。
        let selected = s
            .session
            .selection_index(ch)
            .and_then(|index| s.session.candidates().get(index).cloned());
        let input = s.session.buffer().to_owned();
        let preferred = (matches!(ch, ';' | '\'') && selected.is_some())
            || (matches!(ch, '1'..='9') && (ch != '1' || s.session.page_index() > 0))
            || (ch == ' ' && s.session.page_index() > 0);
        // 分段候选选中后不上屏，但同样是一次明确的选择，要学。
        let partial = selected
            .as_ref()
            .is_some_and(|c| c.consumed > 0 && c.consumed < input.len());
        let outcome = s.session.handle_key(ch);
        if matches!(outcome, KeyOutcome::Committed(_)) || partial {
            s.learn(selected, preferred, &input);
        }
        s.personalize();
        s.refresh();
        Ok(match outcome {
            KeyOutcome::Consumed => IME_KEY_CONSUMED,
            KeyOutcome::Committed(_) => IME_KEY_COMMITTED,
            KeyOutcome::PassThrough => IME_KEY_PASS_THROUGH,
        })
    })
}

/// Apply engine options from the single configuration snapshot.
#[no_mangle]
pub extern "C" fn ime_session_configure(session: *mut ImeSession) -> i32 {
    catch_status(|| {
        // SAFETY: the caller owns a live session.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.ensure_dictionary();
        let cfg = crate::config::snapshot();
        let boolean = |key| cfg.get(key).and_then(|v| v.as_bool()).unwrap_or(false);
        s.session.set_input_options(
            cfg.get("input.full_width").and_then(|v| v.as_str()) == Some("full"),
            cfg.get("input.punctuation").and_then(|v| v.as_str()) == Some("chinese"),
        );
        s.session
            .set_digit_punctuation(boolean("input.digit_punctuation"));
        s.session.set_selection_keys(
            boolean("candidate.select_with_semicolon"),
            boolean("candidate.pick_char_with_brackets"),
        );
        let changed = s.session.configure_engines(&ime_core::EngineOptions {
            auto_commit: boolean("wubi.auto_commit"),
            fuzzy: boolean("pinyin.fuzzy"),
            z_wildcard: cfg.get("wubi.z_key").and_then(|v| v.as_str()) == Some("wildcard"),
            // 双拼键与五笔码无法共存：只在纯拼音模式下启用（ADR-336）。
            double_pinyin: s.session.mode() == InputMode::PinyinOnly
                && cfg.get("pinyin.scheme").and_then(|v| v.as_str()) == Some("xiaohe"),
        });
        let traditional =
            cfg.get("input.chinese_variant").and_then(|v| v.as_str()) == Some("traditional");
        let variant_changed = s.traditional != traditional;
        s.traditional = traditional;
        if variant_changed {
            s.variant_attempted = false;
            s.variant_error = IME_OK;
        }
        if changed {
            s.personalize();
        }
        if changed || variant_changed {
            s.refresh();
        }
        Ok(IME_OK)
    })
}

#[no_mangle]
pub extern "C" fn ime_session_toggle_english(session: *mut ImeSession) -> i32 {
    catch_status(|| {
        // SAFETY: the caller owns a live session.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.session.toggle_english();
        s.refresh();
        Ok(IME_OK)
    })
}
#[no_mangle]
pub extern "C" fn ime_session_toggle_width(session: *mut ImeSession) -> i32 {
    catch_status(|| {
        // SAFETY: the caller owns a live session.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.session.toggle_width();
        s.refresh();
        Ok(IME_OK)
    })
}
#[no_mangle]
pub extern "C" fn ime_session_is_english(session: *mut ImeSession) -> i32 {
    catch_value(
        || {
            // SAFETY: the caller owns a live session.
            let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
            Ok(i32::from(s.session.english()))
        },
        -1,
    )
}

/// 当前是否全角（含全/半角快捷键的会话级临时切换）；非法/空会话返回 -1。
#[no_mangle]
pub extern "C" fn ime_session_is_full_width(session: *mut ImeSession) -> i32 {
    catch_value(
        || {
            // SAFETY: the caller owns a live session.
            let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
            Ok(i32::from(s.session.is_full_width()))
        },
        -1,
    )
}

/// Current session mode: mixed=0, wubi=1, pinyin=2.
#[no_mangle]
pub extern "C" fn ime_session_mode(session: *mut ImeSession) -> i32 {
    catch_value(
        || {
            // SAFETY: the caller owns a live session.
            let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
            Ok(match s.session.mode() {
                InputMode::Mixed => 0,
                InputMode::WubiOnly => 1,
                InputMode::PinyinOnly => 2,
            })
        },
        -1,
    )
}

/// 取组合缓冲区（借用，NUL 结尾 UTF-8；下次会话变更前有效）。
/// `NULL` 会话返回 `NULL`。
#[no_mangle]
pub extern "C" fn ime_session_buffer(session: *mut ImeSession) -> *const c_char {
    catch_value(
        || {
            // SAFETY：契约见模块注释。
            let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
            Ok(s.ffi_buffer
                .as_ref()
                .map_or(ptr::null(), |c| c.as_ptr() as *const c_char))
        },
        ptr::null(),
    )
}

/// 切换输入模式（`"mixed"` / `"wubi"` / `"pinyin"`）；非法值返回
/// [`IME_ERR_INVALID_INPUT`]。切换会取消当前组合。
#[no_mangle]
pub extern "C" fn ime_session_set_mode(session: *mut ImeSession, mode: *const c_char) -> i32 {
    catch_status(|| {
        // SAFETY：契约见模块注释。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        // SAFETY：契约见 `cstr_arg`。
        let mode = unsafe { cstr_arg(mode)? };
        let parsed: InputMode = mode.parse().map_err(|_| IME_ERR_INVALID_INPUT)?;
        s.session.set_mode(parsed);
        s.refresh();
        Ok(IME_OK)
    })
}

/// 取当前候选（借用）；`NULL` 会话或 panic 时返回空列表。
#[no_mangle]
pub extern "C" fn ime_session_candidates(session: *mut ImeSession) -> ImeCandidates {
    catch_value(
        || {
            // SAFETY：契约见模块注释。
            let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
            Ok(ImeCandidates {
                items: s.ffi_candidates.as_ptr(),
                len: s.ffi_candidates.len() as u32,
            })
        },
        ImeCandidates {
            items: ptr::null(),
            len: 0,
        },
    )
}

/// 选择第 `index` 个候选并上屏；越界返回 [`IME_ERR_INVALID_INPUT`]。
#[no_mangle]
pub extern "C" fn ime_session_select(session: *mut ImeSession, index: i32) -> i32 {
    catch_status(|| {
        // SAFETY：契约见模块注释。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        if index < 0 {
            return Err(IME_ERR_INVALID_INPUT);
        }
        let selected = s.session.candidates().get(index as usize).cloned();
        let input = s.session.buffer().to_owned();
        let preferred = index > 0 || s.session.page_index() > 0;
        if s.session.select(index as usize).is_none() {
            return Err(IME_ERR_INVALID_INPUT);
        }
        s.learn(selected, preferred, &input);
        // 分段候选：还在组合中，重排余码的候选并告诉宿主「没有上屏」。
        let partial = s.session.composing();
        if partial {
            s.personalize();
        }
        s.refresh();
        Ok(if partial { IME_SELECT_PARTIAL } else { IME_OK })
    })
}

/// 候选窗当前高亮项：`[` / `]` 以词定字按它取字（ADR-327）。越界视为首选。
#[no_mangle]
pub extern "C" fn ime_session_set_highlight(session: *mut ImeSession, index: i32) -> i32 {
    catch_status(|| {
        // SAFETY：契约见模块注释。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        if index < 0 {
            return Err(IME_ERR_INVALID_INPUT);
        }
        s.session.set_highlight(index as usize);
        Ok(IME_OK)
    })
}

/// 宿主本地时间（自 epoch 起的「本地秒」，已加时区偏移）；`local_seconds < 0` 表示不可用。
#[no_mangle]
pub extern "C" fn ime_session_set_now(session: *mut ImeSession, local_seconds: i64) -> i32 {
    catch_status(|| {
        // SAFETY：契约见模块注释。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.session
            .set_now((local_seconds >= 0).then_some(local_seconds));
        Ok(IME_OK)
    })
}

#[no_mangle]
pub extern "C" fn ime_session_batch_learning(session: *mut ImeSession) -> i32 {
    catch_status(|| {
        // SAFETY: the caller owns a live session.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.batch_learning = true;
        Ok(IME_OK)
    })
}

#[no_mangle]
pub extern "C" fn ime_session_flush_learning(session: *mut ImeSession) -> i32 {
    catch_status(|| {
        // SAFETY: the caller owns a live session.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        if let Some(store) = s.dictionary.as_mut() {
            if store.flush().is_err() {
                s.dictionary_write_failed = true;
                return Err(IME_ERR_IO);
            }
        }
        Ok(IME_OK)
    })
}

#[no_mangle]
pub extern "C" fn ime_session_dictionary_error(session: *mut ImeSession) -> i32 {
    catch_value(
        || {
            // SAFETY: the caller owns a live session.
            let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
            Ok(if s.dictionary_read_failed || s.dictionary_write_failed {
                IME_ERR_IO
            } else {
                IME_OK
            })
        },
        IME_ERR_NULL,
    )
}

#[no_mangle]
pub extern "C" fn ime_session_dictionary_error_message(session: *mut ImeSession) -> ImeString {
    catch_value(
        || {
            // SAFETY: the caller owns a live session; returned text is copied.
            let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
            Ok(owned_string(
                s.dictionary_operation_error.as_deref().unwrap_or_default(),
            ))
        },
        ImeString {
            data: ptr::null(),
            len: 0,
        },
    )
}

#[no_mangle]
pub extern "C" fn ime_session_dictionary_add(
    session: *mut ImeSession,
    scheme: *const c_char,
    code: *const c_char,
    text: *const c_char,
) -> i32 {
    catch_status(|| {
        // SAFETY: pointers follow the live-session and NUL-terminated input contracts.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.dictionary_operation_error = None;
        let (scheme, code, text) = unsafe { (cstr_arg(scheme)?, cstr_arg(code)?, cstr_arg(text)?) };
        ime_dict::validate(scheme, code, text).map_err(|_| IME_ERR_INVALID_INPUT)?;
        if s.practice {
            s.dictionary_operation_error = Some("练习会话禁用个人词库操作".into());
            return Err(IME_ERR_DISABLED);
        }
        s.ensure_dictionary();
        let result = s
            .dictionary
            .as_mut()
            .ok_or(IME_ERR_IO)?
            .learn(scheme, code, text);
        s.dictionary_write_failed = result.is_err();
        result.map_err(|_| IME_ERR_IO)?;
        s.personalize();
        s.refresh();
        Ok(IME_OK)
    })
}
#[no_mangle]
pub extern "C" fn ime_session_dictionary_remove(
    session: *mut ImeSession,
    scheme: *const c_char,
    code: *const c_char,
    text: *const c_char,
) -> i32 {
    catch_status(|| {
        // SAFETY: pointers follow the live-session and NUL-terminated input contracts.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.dictionary_operation_error = None;
        let (scheme, code, text) = unsafe { (cstr_arg(scheme)?, cstr_arg(code)?, cstr_arg(text)?) };
        ime_dict::validate(scheme, code, text).map_err(|_| IME_ERR_INVALID_INPUT)?;
        if s.practice {
            s.dictionary_operation_error = Some("练习会话禁用个人词库操作".into());
            return Err(IME_ERR_DISABLED);
        }
        s.ensure_dictionary();
        s.dictionary
            .as_mut()
            .ok_or(IME_ERR_IO)?
            .remove(scheme, code, text)
            .map_err(|error| {
                if error.kind() == std::io::ErrorKind::NotFound {
                    crate::error::IME_ERR_NOT_FOUND
                } else {
                    s.dictionary_write_failed = true;
                    IME_ERR_IO
                }
            })?;
        s.dictionary_write_failed = false;
        s.dictionary_read_failed = false;
        s.session.cancel();
        s.refresh();
        Ok(IME_OK)
    })
}

#[no_mangle]
pub extern "C" fn ime_session_dictionary_import(
    session: *mut ImeSession,
    path: *const c_char,
) -> i32 {
    catch_status(|| {
        // SAFETY: pointers follow the live-session and NUL-terminated input contracts.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.dictionary_operation_error = None;
        let path = std::path::Path::new(unsafe { cstr_arg(path)? });
        if s.practice {
            s.dictionary_operation_error = Some("练习会话禁用个人词库操作".into());
            return Err(IME_ERR_DISABLED);
        }
        if !path.is_file() {
            return Err(IME_ERR_IO);
        }
        s.ensure_dictionary();
        let result = s.dictionary.as_mut().ok_or(IME_ERR_IO)?.import(path);
        s.dictionary_operation_error = result.as_ref().err().map(ToString::to_string);
        result.map_err(|error| {
            if error.kind() == std::io::ErrorKind::InvalidData {
                crate::error::IME_ERR_PARSE
            } else {
                IME_ERR_IO
            }
        })?;
        s.dictionary_write_failed = false;
        s.personalize();
        s.refresh();
        Ok(IME_OK)
    })
}
#[no_mangle]
pub extern "C" fn ime_session_dictionary_export(
    session: *mut ImeSession,
    path: *const c_char,
) -> i32 {
    catch_status(|| {
        // SAFETY: pointers follow the live-session and NUL-terminated input contracts.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.dictionary_operation_error = None;
        let path = std::path::Path::new(unsafe { cstr_arg(path)? });
        if s.practice {
            s.dictionary_operation_error = Some("练习会话禁用个人词库操作".into());
            return Err(IME_ERR_DISABLED);
        }
        let profile = crate::config::user_dictionary_path();
        let config = profile.with_file_name("config.toml");
        if path == config
            || path == profile
            || (path.exists()
                && (path.canonicalize().ok() == config.canonicalize().ok()
                    || path.canonicalize().ok() == profile.canonicalize().ok()))
        {
            return Err(IME_ERR_INVALID_INPUT);
        }
        s.ensure_dictionary();
        let store = s.dictionary.as_mut().ok_or(IME_ERR_IO)?;
        let refresh = store.flush().and_then(|_| store.refresh());
        s.dictionary_read_failed = refresh.is_err();
        let result = refresh.and_then(|_| store.export(path));
        s.dictionary_operation_error = result.as_ref().err().map(ToString::to_string);
        result.map_err(|_| IME_ERR_IO)?;
        Ok(IME_OK)
    })
}

/// Move by a signed page delta; clamp at both ends.
#[no_mangle]
pub extern "C" fn ime_session_page(session: *mut ImeSession, delta: i32) -> i32 {
    catch_status(|| {
        // SAFETY: the caller owns a live, thread-bound session.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.session.page(delta);
        s.refresh();
        Ok(IME_OK)
    })
}

#[no_mangle]
pub extern "C" fn ime_session_set_page_size(session: *mut ImeSession, size: i32) -> i32 {
    catch_status(|| {
        if !(3..=9).contains(&size) {
            return Err(IME_ERR_INVALID_INPUT);
        }
        // SAFETY: the caller owns a live, thread-bound session.
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.session.set_page_size(size as usize);
        s.refresh();
        Ok(IME_OK)
    })
}

#[no_mangle]
pub extern "C" fn ime_session_page_index(session: *mut ImeSession) -> i32 {
    // SAFETY: a non-null pointer must be a live session, per the ABI contract.
    unsafe { session.as_ref() }.map_or(-1, |s| s.session.page_index() as i32)
}

#[no_mangle]
pub extern "C" fn ime_session_page_count(session: *mut ImeSession) -> i32 {
    // SAFETY: a non-null pointer must be a live session, per the ABI contract.
    unsafe { session.as_ref() }.map_or(-1, |s| s.session.page_count() as i32)
}

/// Read-only reverse lookup; NULL on invalid input, empty on unknown text.
#[no_mangle]
pub extern "C" fn ime_session_reverse_lookup(
    session: *const ImeSession,
    text: *const c_char,
) -> ImeString {
    catch_value(
        || {
            // SAFETY: callers supply a live session and a valid NUL-terminated string.
            let s = unsafe { session.as_ref().ok_or(IME_ERR_NULL)? };
            let text = unsafe { cstr_arg(text)? };
            if text.is_empty() || text.len() > 256 || text.chars().any(char::is_control) {
                return Err(IME_ERR_INVALID_INPUT);
            }
            Ok(owned_string(
                &s.session.reverse_lookup(text).unwrap_or_default(),
            ))
        },
        ImeString {
            data: ptr::null(),
            len: 0,
        },
    )
}

/// Return bounded, owned TSV v1 teaching data without touching any input session.
#[no_mangle]
pub extern "C" fn ime_wubi_learning(text: *const c_char) -> ImeString {
    catch_value(
        || {
            // SAFETY: callers supply a valid NUL-terminated UTF-8 string.
            let text = unsafe { cstr_arg(text)? };
            let learning = ime_table::learning::query(text).ok_or(IME_ERR_INVALID_INPUT)?;
            let mut lines = vec![format!(
                "wubi-learning-v1\t{}\t{}",
                learning.full_code.as_deref().unwrap_or_default(),
                learning.rule
            )];
            for item in learning.characters {
                let (category, rule, roots, recognition) = match item.decomposition {
                    Some(d) => (
                        d.category,
                        d.rule,
                        d.roots
                            .iter()
                            .map(|r| format!("{}:{}", r.root, r.key))
                            .collect::<Vec<_>>()
                            .join(" "),
                        d.recognition
                            .map(|r| format!("{}:{}", r.root, r.key))
                            .unwrap_or_default(),
                    ),
                    None => ("", "", String::new(), String::new()),
                };
                lines.push(format!(
                    "{}\t{}\t{}\t{}\t{}\t{}",
                    item.character,
                    item.full_code.unwrap_or_default(),
                    category,
                    rule,
                    roots,
                    recognition
                ));
            }
            let payload = lines.join("\n");
            if payload.len() > 65536 {
                return Err(IME_ERR_INVALID_INPUT);
            }
            Ok(owned_string(&payload))
        },
        ImeString {
            data: ptr::null(),
            len: 0,
        },
    )
}

/// 取已上屏文本（库分配，调用方负责 [`ime_string_free`]）。
#[no_mangle]
pub extern "C" fn ime_session_commit(session: *mut ImeSession) -> ImeString {
    catch_value(
        || {
            // SAFETY：契约见模块注释。
            let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
            let committed = s.session.committed().to_string();
            let variant = if s.traditional {
                s.ensure_variant()
            } else {
                None
            };
            let text = match &variant {
                Some(map) if s.traditional => map.to(&committed),
                _ => committed,
            };
            Ok(owned_string(&text))
        },
        ImeString {
            data: ptr::null(),
            len: 0,
        },
    )
}

/// 失焦：取消当前组合，不改变模式。
#[no_mangle]
pub extern "C" fn ime_session_focus_out(session: *mut ImeSession) {
    let _ = catch_status(|| {
        // SAFETY：契约见模块注释。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.session.focus_out();
        if let Some(store) = s.dictionary.as_mut() {
            if store.flush().is_err() {
                s.dictionary_write_failed = true;
            } else {
                s.dictionary = None;
            }
        }
        s.refresh();
        Ok(IME_OK)
    });
}

/// 复位：取消当前组合。
#[no_mangle]
pub extern "C" fn ime_session_reset(session: *mut ImeSession) {
    let _ = catch_status(|| {
        // SAFETY：契约见模块注释。
        let s = unsafe { session.as_mut().ok_or(IME_ERR_NULL)? };
        s.session.focus_out();
        s.refresh();
        Ok(IME_OK)
    });
}

/// 释放 [`ImeString`]（对应 `ime_session_commit` 的返回值）；`NULL` 为安全 no-op。
#[no_mangle]
pub extern "C" fn ime_string_free(s: ImeString) {
    if s.data.is_null() {
        return;
    }
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        // SAFETY：指针由 `owned_string` 经 `CString::into_raw` 产生，所有权唯一。
        unsafe { drop(CString::from_raw(s.data as *mut c_char)) };
    }));
}

/// 把 `&str` 复制为调用方所有的 [`ImeString`]。
fn owned_string(text: &str) -> ImeString {
    match CString::new(text) {
        Ok(c) => {
            let len = c.as_bytes().len() as u32;
            ImeString {
                data: c.into_raw(),
                len,
            }
        }
        Err(_) => ImeString {
            data: ptr::null(),
            len: 0,
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ime_table::Table;
    use std::ffi::CStr;

    /// 测试辅助：把候选 `text` 指针读成 `&str`（内部使用，仅测试）。
    unsafe fn cstr<'a>(ptr: *const c_char) -> Option<&'a str> {
        if ptr.is_null() {
            return None;
        }
        // SAFETY：指针来自会话内部字符串，测试期间保持有效。
        unsafe { CStr::from_ptr(ptr) }.to_str().ok()
    }

    #[test]
    fn learning_abi_is_bounded_owned_and_distinguishes_missing_explanations() {
        for (text, code) in [
            ("你", "wqiy"),
            ("你好", "wqvb"),
            ("中华人民共和国", "kwwl"),
            ("😀", ""),
        ] {
            let value = CString::new(text).unwrap();
            let result = ime_wubi_learning(value.as_ptr());
            assert!(!result.data.is_null());
            // SAFETY: result is live and owned until the free below.
            let bytes = unsafe {
                std::slice::from_raw_parts(result.data.cast::<u8>(), result.len as usize)
            };
            let payload = std::str::from_utf8(bytes).unwrap();
            assert!(payload.starts_with(&format!("wubi-learning-v1\t{code}\t")));
            assert_eq!(payload.lines().count(), text.chars().count() + 1);
            if text == "中华人民共和国" {
                assert!(payload.contains("民\tnav\tcompound\t"));
            }
            ime_string_free(result);
        }
        for text in [
            String::new(),
            "a".repeat(257),
            "人".repeat(86),
            "你\t好".into(),
        ] {
            assert!(ime_wubi_learning(CString::new(text).unwrap().as_ptr())
                .data
                .is_null());
        }
        assert!(ime_wubi_learning(ptr::null()).data.is_null());
        assert!(ime_wubi_learning([0xff_u8, 0].as_ptr().cast())
            .data
            .is_null());
    }

    #[test]
    fn lazy_variant_errors_are_visible_and_reinjection_recovers_effective_output() {
        let root =
            std::env::temp_dir().join(format!("lampyris-variant-errors-{}", std::process::id()));
        std::fs::create_dir_all(&root).unwrap();
        let path = root.join("variant.tsv");
        let argument = CString::new(path.to_str().unwrap()).unwrap();
        let mut s = ImeSession::new();
        assert_eq!(
            ime_session_set_variant_data(&mut *s, argument.as_ptr()),
            IME_OK
        );
        assert!(!s.variant_attempted);
        assert_eq!(ime_session_variant_error(&*s), IME_OK);
        s.session.handle_key('w');
        s.session.handle_key('q');
        s.traditional = true;
        s.refresh();
        assert_eq!(ime_session_variant_error(&*s), IME_ERR_IO);
        assert_eq!(ime_session_is_traditional(&*s), 0);
        assert_eq!(s.ffi_strings[0].0.as_ref().unwrap().to_str().unwrap(), "你");
        for invalid in ["", "# comment", "broken", "你\t妳\nbroken"] {
            std::fs::write(&path, invalid).unwrap();
            ime_session_set_variant_data(&mut *s, argument.as_ptr());
            assert_eq!(ime_session_variant_error(&*s), crate::error::IME_ERR_PARSE);
            assert_eq!(ime_session_is_traditional(&*s), 0);
            assert_eq!(s.session.buffer(), "wq");
        }
        std::fs::write(&path, "你\t妳\n").unwrap();
        ime_session_set_variant_data(&mut *s, argument.as_ptr());
        assert_eq!(ime_session_variant_error(&*s), IME_OK);
        assert_eq!(ime_session_is_traditional(&*s), 1);
        assert_eq!(s.ffi_strings[0].0.as_ref().unwrap().to_str().unwrap(), "妳");
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn focus_out_releases_user_snapshot_but_reset_keeps_active_data() {
        let path =
            std::env::temp_dir().join(format!("yinghuo-focus-user-{}.tsv", std::process::id()));
        let s = ime_session_new();
        // SAFETY: s is live and exclusively owned by this test.
        unsafe { (*s).dictionary = Some(ime_dict::Store::load(path).unwrap()) };
        ime_session_reset(s);
        assert!(unsafe { (*s).dictionary.is_some() });
        ime_session_focus_out(s);
        assert!(unsafe { (*s).dictionary.is_none() });
        ime_session_free(s);
    }

    #[test]
    #[ignore = "timing probe; run with --ignored --nocapture"]
    fn user_candidates_scan_cost_probe() {
        let mut entries = ime_dict::Entries::new();
        for i in 0..10_000 {
            entries.insert(("wubi".into(), format!("ab{i:04}"), format!("词{i}")), 1);
        }
        let start = std::time::Instant::now();
        for _ in 0..1000 {
            let _ = user_candidates(&entries, "a", InputMode::Mixed, 256);
        }
        println!("1000 scans over 10k entries: {:?}", start.elapsed());
    }

    #[test]
    fn failed_learning_survives_refresh_until_a_successful_write() {
        for action in [' ', '2', 'm'] {
            let dir = std::env::temp_dir().join(format!(
                "lampyris-locked-{}-{}",
                std::process::id(),
                action as u32
            ));
            std::fs::create_dir_all(&dir).unwrap();
            let path = dir.join("user.tsv");
            let lock = path.with_extension("lock");
            let original = "wubi\txy\t旧\t1\n";
            std::fs::write(&path, original).unwrap();
            std::fs::write(&lock, "").unwrap();
            let table = Table::from_tsv("ab\t甲\t100\nab\t乙\t90\n").unwrap();
            let mut s = ImeSession::from_engines(
                InputMode::WubiOnly,
                Some(Box::new(CodeTableEngine::new(table, 4))),
                None,
            );
            s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
            let type_code = |raw: &mut ImeSession| {
                for ch in "ab".chars() {
                    assert_eq!(ime_session_key(raw, ch as u32), IME_KEY_CONSUMED);
                }
            };
            type_code(&mut s);
            if action == 'm' {
                assert_eq!(ime_session_select(&mut *s, 1), IME_OK);
            } else {
                assert_eq!(ime_session_key(&mut *s, action as u32), IME_KEY_COMMITTED);
            }
            assert_eq!(
                s.session.committed(),
                if action == ' ' { "甲" } else { "乙" }
            );
            assert_eq!(std::fs::read_to_string(&path).unwrap(), original);
            assert_eq!(
                ime_session_dictionary_error(&mut *s),
                IME_ERR_IO,
                "{action:?}"
            );
            ime_session_focus_out(&mut *s);
            ime_session_reset(&mut *s);
            assert_eq!(ime_session_dictionary_error(&mut *s), IME_ERR_IO);
            std::fs::remove_file(lock).unwrap();
            // Reopen the private store just as configure does after focus loss.
            s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
            type_code(&mut s);
            assert_eq!(ime_session_dictionary_error(&mut *s), IME_ERR_IO);
            assert_eq!(ime_session_key(&mut *s, ' ' as u32), IME_KEY_COMMITTED);
            assert_eq!(ime_session_dictionary_error(&mut *s), IME_OK);
            assert!(std::fs::read_to_string(&path).unwrap().contains("甲"));
            drop(s);
            std::fs::remove_dir_all(dir).unwrap();
        }
    }

    #[test]
    fn dictionary_read_recovery_is_independent_of_writes() {
        let dir = std::env::temp_dir().join(format!("lampyris-read-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("user.tsv");
        let export = CString::new(dir.join("export.tsv").to_str().unwrap()).unwrap();
        let mut s = ImeSession::new();
        s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
        let raw: *mut ImeSession = &mut *s;
        let valid = "wubi\tab\t甲\t1\n";
        let read = || ime_session_dictionary_export(raw, export.as_ptr());
        std::fs::write(&path, "broken").unwrap();
        assert_eq!(read(), IME_ERR_IO);
        assert_eq!(ime_session_dictionary_error(raw), IME_ERR_IO);
        std::fs::write(&path, valid).unwrap();
        assert_eq!(read(), IME_OK);
        assert_eq!(ime_session_dictionary_error(raw), IME_OK);

        let lock = path.with_extension("lock");
        std::fs::write(&lock, "").unwrap();
        assert_eq!(
            ime_session_dictionary_add(raw, c"wubi".as_ptr(), c"ab".as_ptr(), c"乙".as_ptr()),
            IME_ERR_IO
        );
        std::fs::remove_file(lock).unwrap();
        assert_eq!(read(), IME_OK);
        assert_eq!(ime_session_dictionary_error(raw), IME_ERR_IO);
        std::fs::write(&path, "broken").unwrap();
        assert_eq!(read(), IME_ERR_IO);
        std::fs::write(&path, valid).unwrap();
        assert_eq!(
            ime_session_dictionary_remove(raw, c"wubi".as_ptr(), c"ab".as_ptr(), c"甲".as_ptr()),
            IME_OK
        );
        assert_eq!(ime_session_dictionary_error(raw), IME_OK);
        drop(s);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn full_dictionary_reports_failed_segment_even_when_assembled_word_saves() {
        let dir = std::env::temp_dir().join(format!("lampyris-full-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("user.tsv");
        let mut data = String::from("pinyin\tnihao\t你好\t1\npinyin\tni\t你\t1\n");
        for i in 2..10_000 {
            data.push_str(&format!("wubi\txy\t词{i}\t1\n"));
        }
        std::fs::write(&path, data).unwrap();
        let mut s = ImeSession::new();
        let backend = ime_pinyin::TablePinyinBackend::from_tsv(
            "ni\t你\t900\nhao\t好\t700\n",
            "ni hao\t你好\t50\n",
            "capacity",
        )
        .unwrap();
        s.session
            .set_pinyin_engine(Box::new(ime_pinyin::PinyinEngine::new(
                Box::new(backend),
                32,
            )));
        s.session.set_mode(InputMode::PinyinOnly);
        s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
        for ch in "nihao".chars() {
            assert_eq!(ime_session_key(&mut *s, ch as u32), IME_KEY_CONSUMED);
        }
        let front = s
            .session
            .candidates()
            .iter()
            .position(|c| c.text == "你")
            .unwrap();
        assert_eq!(
            ime_session_select(&mut *s, front as i32),
            IME_SELECT_PARTIAL
        );
        assert_eq!(ime_session_dictionary_error(&mut *s), IME_OK);
        assert_eq!(ime_session_key(&mut *s, ' ' as u32), IME_KEY_COMMITTED);
        assert_eq!(s.session.committed(), "你好");
        let saved = std::fs::read_to_string(&path).unwrap();
        assert!(saved.contains("nihao\t你好\t2"));
        assert!(!saved.contains("hao\t好\t"));
        assert_eq!(ime_session_dictionary_error(&mut *s), IME_ERR_IO);
        drop(s);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn later_page_first_choices_are_explicit_but_default_space_is_not() {
        for action in ['1', ' ', 'm'] {
            let dir = std::env::temp_dir().join(format!(
                "lampyris-page-learning-{}-{action}",
                std::process::id()
            ));
            std::fs::create_dir_all(&dir).unwrap();
            let path = dir.join("user.tsv");
            std::fs::write(&path, "wubi\tab\t候选0\t1000\n").unwrap();
            let mut table = Table::new();
            for i in 0..4 {
                table.insert("ab", &format!("候选{i}"), 100 - i);
            }
            table.finalize();
            let mut s = ImeSession::from_engines(
                InputMode::WubiOnly,
                Some(Box::new(CodeTableEngine::new(table, 4))),
                None,
            );
            s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
            ime_session_set_page_size(&mut *s, 3);
            ime_session_key(&mut *s, 'a' as u32);
            ime_session_key(&mut *s, 'b' as u32);
            assert_eq!(ime_session_key(&mut *s, ' ' as u32), IME_KEY_COMMITTED);
            assert_eq!(
                s.dictionary.as_ref().unwrap().entries()
                    [&("wubi".into(), "ab".into(), "候选0".into())],
                1001
            );
            ime_session_key(&mut *s, 'a' as u32);
            ime_session_key(&mut *s, 'b' as u32);
            assert_eq!(ime_session_page(&mut *s, 1), IME_OK);
            assert_eq!(s.session.candidates()[0].text, "候选3");
            if action == 'm' {
                assert_eq!(ime_session_select(&mut *s, 0), IME_OK);
            } else {
                assert_eq!(ime_session_key(&mut *s, action as u32), IME_KEY_COMMITTED);
            }
            assert_eq!(s.session.committed(), "候选3");
            assert_eq!(
                s.dictionary.as_ref().unwrap().entries()
                    [&("wubi".into(), "ab".into(), "候选3".into())],
                251
            );
            assert_eq!(ime_session_dictionary_error(&mut *s), IME_OK);
            std::fs::remove_dir_all(dir).unwrap();
        }
    }

    #[test]
    fn partial_choices_keep_composing_then_commit_and_learn_the_assembled_phrase() {
        let dir =
            std::env::temp_dir().join(format!("lampyris-partial-choice-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut s = ImeSession::new();
        let backend = ime_pinyin::TablePinyinBackend::from_tsv(
            "ni\t你\t900\nhao\t好\t700\nshi\t是\t950\njie\t界\t600\n",
            "ni hao\t你好\t50\nshi jie\t世界\t60\nshi jie\t视界\t10\n",
            "partial",
        )
        .unwrap();
        s.session
            .set_pinyin_engine(Box::new(ime_pinyin::PinyinEngine::new(
                Box::new(backend),
                32,
            )));
        s.session.set_mode(ime_core::InputMode::PinyinOnly);
        s.dictionary = Some(ime_dict::Store::load(dir.join("user.tsv")).unwrap());
        let raw: *mut ImeSession = &mut *s;
        for ch in "nihaoshijie".chars() {
            assert_eq!(ime_session_key(raw, ch as u32), IME_KEY_CONSUMED);
        }
        let texts = |s: &ImeSession| -> Vec<String> {
            s.session
                .candidates()
                .iter()
                .map(|c| c.text.clone())
                .collect()
        };
        assert_eq!(texts(&s)[..2], ["你好世界", "你好"]);
        // 选走前半段：不上屏，预编辑变成「已选文字 + 余码」，候选换成余码的。
        assert_eq!(ime_session_key(raw, '2' as u32), IME_KEY_CONSUMED);
        assert_eq!(s.session.preedit(), "你好shijie");
        assert_eq!(s.session.buffer(), "shijie");
        assert_eq!(texts(&s)[..2], ["世界", "视界"]);
        // 鼠标点选走同一条路：返回「分段」而不是「已上屏」时组合仍在。
        assert_eq!(ime_session_key(raw, 0x8), IME_KEY_CONSUMED);
        assert_eq!(s.session.preedit(), "你好shiji");
        assert_eq!(ime_session_key(raw, 'e' as u32), IME_KEY_CONSUMED);
        // 选完后半段：整句一起上屏。
        assert_eq!(ime_session_key(raw, '2' as u32), IME_KEY_COMMITTED);
        assert_eq!(s.session.committed(), "你好视界");
        assert!(!s.session.composing());
        let entries = s.dictionary.as_ref().unwrap().entries();
        // 每一段各学一次，整句学成一个用户拼音词。
        assert_eq!(
            entries[&("pinyin".into(), "nihao".into(), "你好".into())],
            1
        );
        assert_eq!(
            entries[&("pinyin".into(), "shijie".into(), "视界".into())],
            1
        );
        assert_eq!(
            entries[&("pinyin".into(), "nihaoshijie".into(), "你好视界".into())],
            1
        );
        // 下次打同一串拼音，学到的整句直接是首选。
        for ch in "nihaoshijie".chars() {
            ime_session_key(raw, ch as u32);
        }
        assert_eq!(texts(&s)[0], "你好视界");
        // Esc 丢弃全部；退格删光余码则把已选的前半段上屏，不丢字。
        assert_eq!(ime_session_key(raw, 0x1b), IME_KEY_CONSUMED);
        assert!(!s.session.composing());
        for ch in "nihaos".chars() {
            ime_session_key(raw, ch as u32);
        }
        // 刚学会的整句此时作为补全排在最前（符合预期）；这里按文字找到只覆盖前半段的「你好」。
        assert_eq!(texts(&s)[0], "你好视界");
        let front = texts(&s).iter().position(|t| t == "你好").unwrap() as i32;
        assert_eq!(ime_session_select(raw, front), IME_SELECT_PARTIAL);
        assert_eq!(s.session.preedit(), "你好s");
        assert_eq!(ime_session_key(raw, 0x8), IME_KEY_COMMITTED);
        assert_eq!(s.session.committed(), "你好");
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn explicit_pinyin_choices_keep_unit_learning() {
        let dir =
            std::env::temp_dir().join(format!("lampyris-pinyin-learning-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("user.tsv");
        std::fs::write(&path, "pinyin\tab\t历史\t1000\n").unwrap();
        let mut s = ImeSession::new();
        s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
        s.learn(
            Some(ime_core::Candidate::new(
                "目标",
                "ab",
                1,
                CandidateSource::Pinyin,
            )),
            true,
            "ab",
        );
        assert_eq!(
            s.dictionary.as_ref().unwrap().entries()
                [&("pinyin".into(), "ab".into(), "目标".into())],
            1
        );
        assert_eq!(ime_session_dictionary_error(&mut *s), IME_OK);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn personal_dictionary_correction_export_import_and_reload_use_the_same_store() {
        let root = std::env::temp_dir().join(format!(
            "lampyris-dictionary-workflow-{}",
            std::process::id()
        ));
        std::fs::create_dir_all(&root).unwrap();
        let path = root.join("user.tsv");
        let export = CString::new(root.join("export.tsv").to_str().unwrap()).unwrap();
        let scheme = CString::new("wubi").unwrap();
        let code = CString::new("ab").unwrap();
        let typo = CString::new("词枯").unwrap();
        let corrected = CString::new("词库").unwrap();
        let mut s = ImeSession::new();
        s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
        assert_eq!(
            ime_session_dictionary_add(&mut *s, scheme.as_ptr(), code.as_ptr(), typo.as_ptr()),
            IME_OK
        );
        assert_eq!(
            ime_session_dictionary_remove(&mut *s, scheme.as_ptr(), code.as_ptr(), typo.as_ptr()),
            IME_OK
        );
        assert_eq!(
            ime_session_dictionary_add(&mut *s, scheme.as_ptr(), code.as_ptr(), corrected.as_ptr()),
            IME_OK
        );
        assert_eq!(
            ime_session_dictionary_export(&mut *s, export.as_ptr()),
            IME_OK
        );
        assert_eq!(
            ime_session_dictionary_remove(
                &mut *s,
                scheme.as_ptr(),
                code.as_ptr(),
                corrected.as_ptr()
            ),
            IME_OK
        );
        assert_eq!(
            ime_session_dictionary_import(&mut *s, export.as_ptr()),
            IME_OK
        );
        s.session.set_mode(InputMode::WubiOnly);
        for ch in ['a', 'b'] {
            ime_session_key(&mut *s, ch as u32);
        }
        assert_eq!(s.session.candidates()[0].text, "词库");
        assert_eq!(ime_session_key(&mut *s, '1' as u32), IME_KEY_COMMITTED);
        assert_eq!(s.session.committed(), "词库");
        drop(s);
        let loaded = ime_dict::Store::load(&path).unwrap();
        assert!(!loaded.entries().keys().any(|(_, _, text)| text == "词枯"));
        assert!(loaded.entries()[&("wubi".into(), "ab".into(), "词库".into())] > 0);
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn rare_single_choice_keeps_rank_after_backspace_paging_and_store_reload() {
        // 目录名带时间戳：上一次失败可能留下同 pid 的残留，导致学习次数不是从 0 开始。
        let stamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let root = std::env::temp_dir().join(format!(
            "lampyris-fixed-single-{}-{stamp}",
            std::process::id()
        ));
        std::fs::create_dir_all(&root).unwrap();
        let path = root.join("user.tsv");
        let mut table = Table::new();
        for (text, weight) in [("甲", 100), ("乙", 90), ("丙", 80), ("龘", 1)] {
            table.insert("ab", text, weight);
        }
        table.finalize();
        let mut selections = 0u32;
        for mode in [InputMode::WubiOnly, InputMode::Mixed] {
            for round in 0..3 {
                let _ = round;
                let mut s = ImeSession::from_engines(
                    mode,
                    Some(Box::new(CodeTableEngine::new(table.clone(), 4))),
                    None,
                );
                s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
                ime_session_set_page_size(&mut *s, 3);
                for key in ['a', 'b', '\u{8}', 'b'] {
                    ime_session_key(&mut *s, key as u32);
                    assert_eq!(s.session.candidates()[0].text, "甲");
                }
                // ADR-304 P1：学习结果按固定步数上移（≥1 次升 1 位、≥4 次升 2 位，
                // 首选位保护），所以它的位置随磁盘里的学习次数变化，而不是靠 weight+bonus 冲顶。
                let count = s
                    .dictionary
                    .as_ref()
                    .unwrap()
                    .entries()
                    .get(&("wubi".into(), "ab".into(), "龘".into()))
                    .copied()
                    .unwrap_or(0);
                let steps = match count {
                    0 => 0,
                    1..=3 => 1,
                    _ => 2,
                };
                let expected = 3usize.saturating_sub(steps).max(1);
                assert_eq!(count, selections, "每次选择各学一次");
                if expected >= 3 {
                    ime_session_page(&mut *s, 1);
                    assert_eq!(s.session.candidates()[0].text, "龘");
                    assert_eq!(ime_session_key(&mut *s, '1' as u32), IME_KEY_COMMITTED);
                } else {
                    assert_eq!(s.session.candidates()[expected].text, "龘");
                    assert_eq!(
                        ime_session_key(&mut *s, (b'1' + expected as u8) as u32),
                        IME_KEY_COMMITTED
                    );
                }
                assert_eq!(s.session.committed(), "龘");
                selections += 1;
            }
        }
        let store = ime_dict::Store::load(&path).unwrap();
        assert!(store.entries()[&("wubi".into(), "ab".into(), "龘".into())] > 0);

        // ADR-304 P1：学习记录落盘后重新加载，生僻单字应按"有界位次上移"升一位，
        // 从第二页升进首页第三格（老实现靠 weight+bonus，龘 权重 1 永远升不动）。
        let mut reloaded = ImeSession::from_engines(
            InputMode::WubiOnly,
            Some(Box::new(CodeTableEngine::new(table, 4))),
            None,
        );
        reloaded.dictionary = Some(store);
        ime_session_set_page_size(&mut *reloaded, 3);
        for key in ['a', 'b'] {
            ime_session_key(&mut *reloaded, key as u32);
        }
        eprintln!(
            "DEBUG counts={:?}",
            reloaded.dictionary.as_ref().map(|d| d.entries().len())
        );
        eprintln!(
            "DEBUG order={:?}",
            reloaded
                .session
                .candidates()
                .iter()
                .map(|c| (c.text.clone(), c.code.clone()))
                .collect::<Vec<_>>()
        );
        assert_eq!(reloaded.session.candidates()[0].text, "甲", "首选位保护");
        assert_eq!(
            reloaded.session.candidates()[1].text,
            "龘",
            "学过 6 次：上移 2 位，但停在第二位"
        );
        assert_eq!(
            ime_session_key(&mut *reloaded, '2' as u32),
            IME_KEY_COMMITTED
        );
        assert_eq!(reloaded.session.committed(), "龘");
        drop(reloaded);
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn explicit_wubi_choices_respect_base_frequency_gap_after_reload() {
        for mode in [InputMode::WubiOnly, InputMode::Mixed] {
            for input in ["ab", "a"] {
                let dir = std::env::temp_dir().join(format!(
                    "lampyris-preference-{}-{}",
                    std::process::id(),
                    std::time::SystemTime::now()
                        .duration_since(std::time::UNIX_EPOCH)
                        .unwrap()
                        .as_nanos()
                ));
                std::fs::create_dir_all(&dir).unwrap();
                let path = dir.join("user.tsv");
                // 基础分给 3（不是 1000）：ADR-399 方案 B 要求"分数 ≥8 且超过首位"，
                // 这样 4 次主动选择（每次 +1）仍不越首位，正好考"有基础频次时不被学习轻易推翻"。
                std::fs::write(&path, "wubi\tab\t历史首项\t3\n").unwrap();
                let mut table = Table::new();
                table.insert("ab", "历史首项", 100);
                table.insert(if input == "a" { "ac" } else { "ab" }, "常选后项", 1);
                table.finalize();
                let create = || {
                    let mut s = ImeSession::from_engines(
                        mode,
                        Some(Box::new(CodeTableEngine::new(table.clone(), 4))),
                        None,
                    );
                    s.dictionary = Some(ime_dict::Store::load(&path).unwrap());
                    s
                };
                let mut s = create();
                for choice in 0..4 {
                    for key in input.chars() {
                        assert_eq!(ime_session_key(&mut *s, key as u32), IME_KEY_CONSUMED);
                    }
                    assert_eq!(s.session.candidates()[0].text, "历史首项");
                    let index = s
                        .session
                        .candidates()
                        .iter()
                        .position(|c| c.text == "常选后项")
                        .unwrap();
                    if choice % 2 == 0 {
                        assert_eq!(ime_session_select(&mut *s, index as i32), IME_OK);
                    } else {
                        assert_eq!(
                            ime_session_key(&mut *s, ('1' as u32) + index as u32),
                            IME_KEY_COMMITTED
                        );
                    }
                    assert_eq!(s.session.committed(), "常选后项");
                    assert_eq!(ime_session_dictionary_error(&mut *s), IME_OK);
                }
                drop(s);
                let mut reloaded = create();
                for key in input.chars() {
                    ime_session_key(&mut *reloaded, key as u32);
                }
                assert_eq!(reloaded.session.candidates()[0].text, "历史首项");
                drop(reloaded);
                std::fs::remove_dir_all(dir).unwrap();
            }
        }
    }

    #[test]
    fn user_candidates_keep_source_frequency_then_exact_priority_with_a_bound() {
        // ADR-393：用户词也是“频次优先，精确只在同频次时抢先”。
        let mut entries = ime_dict::Entries::new();
        for i in 0..1000 {
            entries.insert(("wubi".into(), "ab".into(), format!("词{i}")), i + 1);
        }
        // 与「词997」（频次 998）同频，精确码抢在同频前缀之前。
        entries.insert(("wubi".into(), "a".into(), "精确".into()), 998);
        entries.insert(("pinyin".into(), "a".into(), "拼音".into()), u32::MAX);
        let selected = user_candidates(&entries, "a", InputMode::Mixed, 3);
        assert_eq!(selected.len(), 3);
        let mut texts: Vec<_> = selected.iter().map(|c| c.text.as_str()).collect();
        texts.sort_unstable();
        assert_eq!(
            texts,
            ["精确", "词998", "词999"],
            "频次优先，同频次时精确码抢先；五笔整体仍先于拼音"
        );
        assert_eq!(
            user_candidates(&entries, "a", InputMode::PinyinOnly, 3)[0].text,
            "拼音"
        );
        assert!(user_candidates(&entries, "a", InputMode::Mixed, 0).is_empty());
    }

    #[test]
    fn reverse_lookup_is_owned_read_only_and_handles_invalid_input() {
        let s = ime_session_new();
        assert!(!s.is_null());
        assert_eq!(ime_session_key(s, 'w' as u32), IME_KEY_CONSUMED);
        let before = ime_session_candidates(s);
        let query = CString::new("你好").unwrap();
        let reading = ime_session_reverse_lookup(s, query.as_ptr());
        assert_eq!(unsafe { cstr(reading.data) }, Some("ni hao"));
        assert_eq!(ime_session_candidates(s).items, before.items);
        let unknown = CString::new("🙂").unwrap();
        let empty = ime_session_reverse_lookup(s, unknown.as_ptr());
        assert_eq!(unsafe { cstr(empty.data) }, Some(""));
        let invalid = CString::new("a".repeat(257)).unwrap();
        assert!(ime_session_reverse_lookup(s, invalid.as_ptr())
            .data
            .is_null());
        assert!(ime_session_reverse_lookup(ptr::null(), query.as_ptr())
            .data
            .is_null());
        assert!(ime_session_reverse_lookup(s, ptr::null()).data.is_null());
        ime_session_free(s);
        // The owned result remains valid after its session is destroyed.
        assert_eq!(unsafe { cstr(reading.data) }, Some("ni hao"));
        ime_string_free(reading);
        ime_string_free(empty);
    }

    #[test]
    fn create_key_candidates_select_commit() {
        let s = ime_session_new();
        assert!(!s.is_null());

        assert_eq!(ime_session_key(s, 'w' as u32), IME_OK);
        assert_eq!(ime_session_key(s, 'q' as u32), IME_OK);

        let cands = ime_session_candidates(s);
        assert!(cands.len >= 1);
        // SAFETY：候选指针借自会话，测试期间保持有效。
        unsafe {
            assert_eq!(cstr((*cands.items).text), Some("你"));
            assert_eq!(cstr((*cands.items).code), Some("wq"));
        }

        assert_eq!(ime_session_select(s, 0), IME_OK);
        let committed = ime_session_commit(s);
        // SAFETY：commit 指针在 ime_string_free 前有效。
        unsafe {
            assert_eq!(cstr(committed.data), Some("你"));
        }
        ime_string_free(committed);

        ime_session_free(s);
    }

    #[test]
    fn full_width_accessor_tracks_toggle() {
        let s = ime_session_new();
        assert_eq!(ime_session_is_full_width(s), 0);
        ime_session_toggle_width(s);
        assert_eq!(ime_session_is_full_width(s), 1);
        ime_session_toggle_width(s);
        assert_eq!(ime_session_is_full_width(s), 0);
        assert_eq!(ime_session_is_full_width(ptr::null_mut()), -1);
        ime_session_free(s);
    }

    #[test]
    fn null_session_is_safe() {
        assert_eq!(ime_session_key(ptr::null_mut(), 'a' as u32), IME_ERR_NULL);
        let cands = ime_session_candidates(ptr::null_mut());
        assert_eq!(cands.len, 0);
        assert!(cands.items.is_null());
        ime_session_select(ptr::null_mut(), 0); // 返回错误码，不崩
        ime_session_focus_out(ptr::null_mut()); // 无返回值，不崩
        ime_session_free(ptr::null_mut());
        ime_string_free(ImeString {
            data: ptr::null(),
            len: 0,
        });
    }

    #[test]
    fn invalid_codepoint_returns_error() {
        let s = ime_session_new();
        // 超出 Unicode 范围与代理区。
        assert_eq!(ime_session_key(s, 0x11_0000), IME_ERR_INVALID_INPUT);
        assert_eq!(ime_session_key(s, 0xD800), IME_ERR_INVALID_INPUT);
        ime_session_free(s);
    }

    #[test]
    fn select_out_of_range_returns_error() {
        let s = ime_session_new();
        assert_eq!(ime_session_key(s, 'k' as u32), IME_OK);
        assert_eq!(ime_session_select(s, 99), IME_ERR_INVALID_INPUT);
        assert_eq!(ime_session_select(s, -1), IME_ERR_INVALID_INPUT);
        ime_session_free(s);
    }

    #[test]
    fn candidate_strings_are_terminated_and_owned_across_pages() {
        let mut table = Table::new();
        for i in 0..20 {
            table.insert("ab", &format!("候选词语{i:02}"), 100 - i);
        }
        table.finalize();
        let boxed = ImeSession::from_engines(
            InputMode::WubiOnly,
            Some(Box::new(CodeTableEngine::new(table, 4))),
            None,
        );
        let s = Box::into_raw(boxed);
        assert_eq!(ime_session_set_page_size(s, 7), IME_OK);
        assert_eq!(ime_session_set_page_size(s, 10), IME_ERR_INVALID_INPUT);
        ime_session_key(s, 'a' as u32);
        ime_session_key(s, 'b' as u32);
        assert_eq!(ime_session_page_count(s), 3);
        assert_eq!(ime_session_page(s, 1), IME_OK);
        let list = ime_session_candidates(s);
        assert_eq!(list.len, 7);
        // SAFETY: list strings are borrowed from a live session until the next mutation.
        let first = unsafe { &*list.items };
        assert_eq!(
            unsafe { std::ffi::CStr::from_ptr(first.text) }
                .to_str()
                .unwrap(),
            "候选词语07"
        );
        assert_eq!(
            unsafe { std::ffi::CStr::from_ptr(first.code) }.to_bytes(),
            b"ab"
        );
        assert_eq!(ime_session_select(s, 1), IME_OK);
        let committed = ime_session_commit(s);
        assert_eq!(
            unsafe { std::ffi::CStr::from_ptr(committed.data) }
                .to_str()
                .unwrap(),
            "候选词语08"
        );
        ime_string_free(committed);
        ime_session_free(s);
    }

    #[test]
    fn page_without_composition_is_safe() {
        let s = ime_session_new();
        assert_eq!(ime_session_page(s, 1), IME_OK);
        assert_eq!(ime_session_page(s, -1), IME_OK);
        ime_session_free(s);
    }

    #[test]
    fn key_outcome_and_buffer() {
        let s = ime_session_new();
        assert_eq!(ime_session_key(s, 'w' as u32), IME_KEY_CONSUMED);
        assert_eq!(ime_session_key(s, 'q' as u32), IME_KEY_CONSUMED);
        // SAFETY：缓冲指针借自会话，测试期间有效。
        unsafe { assert_eq!(cstr(ime_session_buffer(s)), Some("wq")) };

        // 空格上屏首个候选。
        assert_eq!(ime_session_key(s, ' ' as u32), IME_KEY_COMMITTED);
        // SAFETY：同上。
        unsafe { assert_eq!(cstr(ime_session_buffer(s)), Some("")) };

        // 与输入法无关的键透传。
        assert_eq!(ime_session_key(s, '@' as u32), IME_KEY_PASS_THROUGH);
        ime_session_free(s);
    }

    #[test]
    fn set_mode_validates_and_switches() {
        let s = ime_session_new();
        let pinyin = CString::new("pinyin").unwrap();
        assert_eq!(ime_session_set_mode(s, pinyin.as_ptr()), IME_OK);
        for ch in "nihao".chars() {
            ime_session_key(s, ch as u32);
        }
        let cands = ime_session_candidates(s);
        assert!(cands.len >= 1);
        // SAFETY：候选指针借自会话，测试期间有效。
        unsafe { assert_eq!(cstr((*cands.items).text), Some("你好")) };

        let bad = CString::new("klingon").unwrap();
        assert_eq!(ime_session_set_mode(s, bad.as_ptr()), IME_ERR_INVALID_INPUT);
        assert_eq!(ime_session_set_mode(s, ptr::null()), IME_ERR_NULL);
        ime_session_free(s);
    }

    #[test]
    fn candidates_expose_source_codes() {
        let s = ime_session_new();
        // 码表（五笔）候选。
        assert_eq!(ime_session_key(s, 'w' as u32), IME_KEY_CONSUMED);
        assert_eq!(ime_session_key(s, 'q' as u32), IME_KEY_CONSUMED);
        let wubi = ime_session_candidates(s);
        assert!(wubi.len >= 1);
        // SAFETY：候选指针借自会话，测试期间保持有效。
        assert_eq!(unsafe { (*wubi.items).source }, SOURCE_CODE_TABLE);

        // 拼音候选。ADR-302 起切换方案会**保留**已输入的编码，所以先显式取消，
        // 否则五笔的 "wq" 会被带进拼音缓冲（这正是新语义要的效果，本用例只是要干净的起点）。
        assert_eq!(ime_session_key(s, 0x1b), IME_KEY_CONSUMED);
        let pinyin_mode = CString::new("pinyin").unwrap();
        assert_eq!(ime_session_set_mode(s, pinyin_mode.as_ptr()), IME_OK);
        for ch in "nihao".chars() {
            ime_session_key(s, ch as u32);
        }
        let pinyin = ime_session_candidates(s);
        assert!(pinyin.len >= 1);
        // SAFETY：同上。
        assert_eq!(unsafe { (*pinyin.items).source }, SOURCE_PINYIN);
        ime_session_free(s);
    }

    #[test]
    fn new_with_data_loads_tsv() {
        let dir = std::env::temp_dir();
        let tag = format!("ime-ffi-data-{}", std::process::id());
        let wubi_path = dir.join(format!("{tag}-wubi.tsv"));
        let chars_path = dir.join(format!("{tag}-chars.tsv"));
        let words_path = dir.join(format!("{tag}-words.tsv"));
        std::fs::write(&wubi_path, "wq\t你\t100\nkwwl\t中华人民共和国\t90\n").unwrap();
        std::fs::write(&chars_path, "ni\t你\t90\nhao\t好\t80\n").unwrap();
        std::fs::write(&words_path, "ni hao\t你好\t200\n").unwrap();

        let wubi = CString::new(wubi_path.to_str().unwrap()).unwrap();
        let chars = CString::new(chars_path.to_str().unwrap()).unwrap();
        let words = CString::new(words_path.to_str().unwrap()).unwrap();
        let s = ime_session_new_with_data(wubi.as_ptr(), chars.as_ptr(), words.as_ptr());
        assert!(!s.is_null());
        assert_eq!(ime_session_key(s, 'w' as u32), IME_KEY_CONSUMED);
        assert_eq!(ime_session_key(s, 'q' as u32), IME_KEY_CONSUMED);
        let cands = ime_session_candidates(s);
        assert!(cands.len >= 1);
        // SAFETY：候选指针借自会话，测试期间有效。
        unsafe { assert_eq!(cstr((*cands.items).text), Some("你")) };
        ime_session_free(s);

        for path in [&wubi_path, &chars_path, &words_path] {
            let _ = std::fs::remove_file(path);
        }
    }

    #[test]
    fn new_with_data_missing_file_returns_null() {
        let missing = CString::new("/nonexistent/ime-ffi-nope.tsv").unwrap();
        let s = ime_session_new_with_data(missing.as_ptr(), ptr::null(), ptr::null());
        assert!(s.is_null());
        // 空指针路径同样返回 NULL（不 panic）。
        assert!(ime_session_new_with_data(ptr::null(), ptr::null(), ptr::null()).is_null());
    }
}
