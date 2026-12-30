//! 萤火虫输入法核心：引擎抽象与会话状态机。
//!
//! 纯逻辑、零 IO、零网络、无平台代码；`#![forbid(unsafe_code)]`。

#![forbid(unsafe_code)]

use std::cmp::Ordering;

/// 输入模式。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum InputMode {
    /// 默认：五笔优先 + 拼音兜底。
    #[default]
    Mixed,
    /// 仅五笔。
    WubiOnly,
    /// 仅拼音。
    PinyinOnly,
}

impl InputMode {
    pub const ALL: [InputMode; 3] = [InputMode::Mixed, InputMode::WubiOnly, InputMode::PinyinOnly];

    pub fn as_str(self) -> &'static str {
        match self {
            InputMode::Mixed => "mixed",
            InputMode::WubiOnly => "wubi",
            InputMode::PinyinOnly => "pinyin",
        }
    }

    /// 循环切换：Mixed → WubiOnly → PinyinOnly → Mixed。
    pub fn next(self) -> Self {
        match self {
            InputMode::Mixed => InputMode::WubiOnly,
            InputMode::WubiOnly => InputMode::PinyinOnly,
            InputMode::PinyinOnly => InputMode::Mixed,
        }
    }
}

impl std::str::FromStr for InputMode {
    type Err = ();

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "mixed" => Ok(InputMode::Mixed),
            "wubi" => Ok(InputMode::WubiOnly),
            "pinyin" => Ok(InputMode::PinyinOnly),
            _ => Err(()),
        }
    }
}

impl std::fmt::Display for InputMode {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(self.as_str())
    }
}

/// 引擎类型。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EngineType {
    CodeTable,
    Pinyin,
}

/// 候选来源。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CandidateSource {
    CodeTable,
    Pinyin,
    Phrase,
    /// 由宿主注入当前时间/日期等环境信息生成的候选；不参与学习（ADR-342）。
    Dynamic,
}

/// 一个候选。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Candidate {
    pub text: String,
    pub code: String,
    pub weight: i32,
    pub source: CandidateSource,
    pub comment: Option<String>,
    pub is_prefix: bool,
    /// A spelling approximation; exact matches rank first within the source.
    pub is_fuzzy: bool,
    /// Initial-letter (简拼) match for pinyin candidates (not part of the C ABI).
    ///
    /// Full-spelling exact matches outrank initial abbreviations at the same match class
    /// (ADR-409); `jsj` → 计算机 remains a normal exact candidate because it has no full-spelling peer.
    pub is_initial: bool,
    /// Effective ranking score produced by the engine (not part of the C ABI).
    ///
    /// Defaults to `weight`; the code table sets a scaled score for ADR-408's
    /// 3-key phrase-completion discount while keeping the displayed/raw `weight`.
    pub rank_weight: i64,
    /// 用户词库条目（自造词/新词，ADR-396）：不是码表给的候选。
    ///
    /// 选择次数 ≥ 2 时排到码表候选之前（一/二级简码命中仍在最前），只选过一次（很可能打错）
    /// 仍按原来的"位次上移"处理，避免一次误选翻盘。
    pub is_user_word: bool,
    /// 简码命中：本候选的码是 `text` 的 1–2 键官方简码，且与本次输入完全相等（ADR-393/394）。
    ///
    /// 只对码表来源有意义；一/二级简码是肌肉记忆的载体，优先级高于静态权重。它不是
    /// `is_prefix` 的反面——「码恰好等于输入但只是生僻字全码」不算简码命中，那种情况按权重排。
    pub is_short_code: bool,
    /// Bytes of the input this candidate stands for; `0` means the whole input.
    ///
    /// A non-zero value smaller than the input marks a *partial* candidate: choosing it keeps the
    /// rest of the input in composition (ADR-330).
    pub consumed: usize,
}

impl Candidate {
    pub fn new(
        text: impl Into<String>,
        code: impl Into<String>,
        weight: i32,
        source: CandidateSource,
    ) -> Self {
        Self {
            text: text.into(),
            code: code.into(),
            weight,
            source,
            comment: None,
            is_prefix: false,
            is_fuzzy: false,
            is_initial: false,
            rank_weight: i64::from(weight),
            is_user_word: false,
            is_short_code: false,
            consumed: 0,
        }
    }

    /// Ordering class within one source: finished match, completion, then partial match.
    ///
    /// A completion still stands for everything typed so far, so it outranks a candidate that
    /// only covers the front of the input (`nih` → 你好 before 你).
    pub fn class(&self) -> u8 {
        if self.is_prefix {
            1
        } else if self.consumed > 0 {
            2
        } else {
            0
        }
    }
}

/// 候选排序：来源优先（五笔在拼音前），再按来源内的次序（ADR-393/394/396/408）。
///
/// - **非拼音来源**（`CodeTable`/`Phrase`/`Dynamic`，实际操作顺序）：
///   `is_short_code → 用户词档 → 模糊 → score → class（精确/补全/分段）→ 文本`。
///   码表的权重顺序在 `ime-table` 生成阶段已经确定（1–2 键简码硬优先、3 键常用精确单字时
///   词组补全折减 ADR-408）；精确码本身不再无条件压住高权重补全（`tsh` 的 㣔 不抢「箱」）。
/// - **拼音**：类别（精确拼写/补全/分段）在前，非模糊在模糊前，完整拼音精确命中在
///   简拼精确命中前，再按学习分与权重。拼音的"精确拼写"就是用户打完了整个音节，
///   类别优先仍是硬约束（ADR-104/409）。
///
/// `score` 是该候选在来源内的频次：拼音用本地学习分、用户词用选择次数、码表用静态权重；
/// `learned` 是该候选的选择分数（码表候选的重码组里也按它排）。
fn compare_candidates(
    a: &Candidate,
    a_score: i64,
    a_learned: u32,
    b: &Candidate,
    b_score: i64,
    b_learned: u32,
) -> Ordering {
    let source_rank = |c: &Candidate| usize::from(c.source == CandidateSource::Pinyin);
    source_rank(a).cmp(&source_rank(b)).then_with(|| {
        if a.source == CandidateSource::Pinyin {
            a.class()
                .cmp(&b.class())
                .then_with(|| a.is_fuzzy.cmp(&b.is_fuzzy))
                .then_with(|| a.is_initial.cmp(&b.is_initial))
                .then_with(|| b_score.cmp(&a_score))
                .then_with(|| b.weight.cmp(&a.weight))
                .then_with(|| a.text.cmp(&b.text))
        } else {
            b.is_short_code
                .cmp(&a.is_short_code)
                .then_with(|| user_word_tier(b, b_learned).cmp(&user_word_tier(a, a_learned)))
                .then_with(|| a.is_fuzzy.cmp(&b.is_fuzzy))
                .then_with(|| b_score.cmp(&a_score))
                .then_with(|| b.weight.cmp(&a.weight))
                .then_with(|| a.class().cmp(&b.class()))
                .then_with(|| a.text.cmp(&b.text))
        }
    })
}

/// 用户词进入"码表之前"档所需的最少选择次数（ADR-396）：一次很可能是误选。
pub const USER_WORD_MIN_PICKS: u32 = 2;

/// 学过的**表内**候选升到首位所需的门槛分（ADR-399，方案 B）。
///
/// 词库记的是 ADR-159 的**自适应分数**（每次主动选择加 `同组最大/4 + 1`），不是裸次数，
/// 所以门槛写成"分数"：**≥ 8 分且严格超过首位**。首位没有历史（或历史很小）时每次只 +1，
/// 等价于字面的 8 次；首位有重历史时增量是 `首位/4`，约 4 次就能越过——那本来就该更快，
/// 因为首位的分大多来自"空格默认提交"而不是主动选择。
/// （曾想用 `2×首位+8` 换算成"永远 8 次"，但首位每被默认提交一次就 +1，门槛会一直往前跑。）
pub const PROMOTE_TO_FIRST_PICKS: u32 = 8;

/// 用户词档位：`1` = 用户词且选择次数达到门槛，`0` = 其它。排序时 `1` 在前。
fn user_word_tier(c: &Candidate, learned: u32) -> u8 {
    u8::from(c.is_user_word && learned >= USER_WORD_MIN_PICKS)
}

/// 一次转换的结果。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ConvertResult {
    pub candidates: Vec<Candidate>,
    /// 自动上屏意向（由协调器复核后放行）。
    pub should_commit: Option<String>,
}

/// 输入引擎抽象。
///
/// 实现必须纯逻辑：不感知平台、UI、网络、文件系统。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EngineOptions {
    pub auto_commit: bool,
    pub z_wildcard: bool,
    pub fuzzy: bool,
    /// Interpret pinyin input as double pinyin (two keys per syllable, ADR-336).
    pub double_pinyin: bool,
}

pub trait Engine: Send {
    fn configure(&mut self, _options: &EngineOptions) {}
    /// Return the preferred reading when reverse lookup is supported.
    fn reverse_lookup(&self, _text: &str) -> Option<String> {
        None
    }
    fn convert(&self, input: &str, max: usize) -> ConvertResult;
    fn engine_type(&self) -> EngineType;
    fn max_code_length(&self) -> usize;
    fn reset(&mut self) {}
    /// 当前本地时间（自 epoch 起的「本地秒」，已由宿主加上时区偏移）；`None` 表示不可用。
    ///
    /// 只有需要生成日期/时间候选的引擎会用它（ADR-342）。
    fn set_now(&mut self, _local_seconds: Option<i64>) {}
}

/// 单个按键的处理结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum KeyOutcome {
    /// 键被消费，候选已更新（调用方应刷新候选）。
    Consumed,
    /// 已上屏一段文本。
    Committed(String),
    /// 与本输入法无关，透传给系统。
    PassThrough,
}

/// 组合缓冲区字符数硬上限（ADR-062）。
///
/// 覆盖所有引擎的合法码长：五笔 4、拼音 32、用户词库编码 64（ADR-029）。
/// 达到上限后忽略后续字母键，避免长串触发超线性代价。
pub const MAX_COMPOSE_LEN: usize = 64;

/// 会话状态机。
///
/// 持有注册的引擎，按 [`InputMode`] 分派，维护组合缓冲与候选。
#[derive(Default)]
pub struct Session {
    mode: InputMode,
    wubi: Option<Box<dyn Engine>>,
    pinyin: Option<Box<dyn Engine>>,
    composing: bool,
    buffer: String,
    candidates: Vec<Candidate>,
    committed: String,
    /// Text already chosen from the front of a long pinyin input, not yet committed (ADR-330).
    pending: String,
    /// Spelling consumed by `pending` (letters only), for learning the assembled phrase.
    pending_code: String,
    /// `(spelling, text)` of the last commit assembled from several choices.
    assembled: Option<(String, String)>,
    page: usize,
    page_size: usize,
    english: bool,
    full_width: bool,
    width_override: Option<bool>,
    chinese_punctuation: bool,
    double_quote_open: bool,
    single_quote_open: bool,
    /// Keep `.` / `:` ASCII right after a digit (ADR-325).
    digit_punctuation: bool,
    /// The previous key was a digit typed outside a composition.
    after_digit: bool,
    /// `;` / `'` pick the second / third candidate (ADR-327).
    select_with_semicolon: bool,
    /// `[` / `]` commit the first / last character of the first candidate (ADR-327).
    pick_char_with_brackets: bool,
    /// Candidate highlighted in the window; `[` / `]` pick from it (ADR-327 extension).
    highlight: usize,
    engine_options: Option<EngineOptions>,
}

impl Session {
    pub fn new(mode: InputMode) -> Self {
        Self {
            mode,
            page_size: 9,
            ..Self::default()
        }
    }

    pub fn set_wubi_engine(&mut self, engine: Box<dyn Engine>) {
        self.wubi = Some(engine);
        self.engine_options = None;
    }

    pub fn set_pinyin_engine(&mut self, engine: Box<dyn Engine>) {
        self.pinyin = Some(engine);
        self.engine_options = None;
    }

    pub fn set_input_options(&mut self, full_width: bool, chinese_punctuation: bool) {
        if self.full_width != full_width {
            self.width_override = None;
        }
        self.full_width = full_width;
        self.chinese_punctuation = chinese_punctuation;
    }
    /// 数字串里紧跟的 `.` / `:` / `,` 是否保持半角（`3.14`、`12:30`、`1,000`，ADR-325/368）。
    pub fn set_digit_punctuation(&mut self, enabled: bool) {
        self.digit_punctuation = enabled;
    }
    /// 组合态选词键：`;` / `'` 选二三候选，`[` / `]` 以词定字（ADR-327）。
    pub fn set_selection_keys(&mut self, semicolon: bool, brackets: bool) {
        self.select_with_semicolon = semicolon;
        self.pick_char_with_brackets = brackets;
    }

    /// 候选窗当前高亮项；`[` / `]` 以词定字按它取字（默认首选）。越界时退回首选。
    pub fn set_highlight(&mut self, index: usize) {
        self.highlight = index;
    }

    /// 把宿主的本地时间交给需要它的引擎（日期/时间候选，ADR-342）。
    pub fn set_now(&mut self, local_seconds: Option<i64>) {
        if let Some(engine) = self.wubi.as_mut() {
            engine.set_now(local_seconds);
        }
        if let Some(engine) = self.pinyin.as_mut() {
            engine.set_now(local_seconds);
        }
    }

    /// 当前按键若是「选第 N 个候选」，返回它在本页的下标；否则 `None`。
    ///
    /// 宿主层（FFI）用它决定学习哪个候选，必须与 [`Session::handle_key`] 的判定同源。
    /// `'` 在混输/拼音下是音节分隔符，只在纯五笔下选第三候选。
    pub fn selection_index(&self, key: char) -> Option<usize> {
        if !self.composing || self.english {
            return None;
        }
        let index = match key {
            ' ' => 0,
            '1'..='9' => (key as u8 - b'1') as usize,
            ';' if self.select_with_semicolon => 1,
            '\'' if self.select_with_semicolon
                && (self.mode == InputMode::WubiOnly || self.pinyin.is_none()) =>
            {
                2
            }
            _ => return None,
        };
        // 没有第二/第三候选时，`;` / `'` 退回原来的标点行为。
        (index < self.candidates().len() || matches!(key, ' ' | '1'..='9')).then_some(index)
    }

    pub fn english(&self) -> bool {
        self.english
    }
    pub fn toggle_english(&mut self) {
        self.english = !self.english;
        self.cancel();
    }
    /// 全角/半角只影响**之后**提交的标点与数字，与当前编码无关（ADR-302）：
    /// 组合中的缓冲区与候选必须保留，否则用户按一次 ⌥F 就会丢掉正在打的字。
    pub fn toggle_width(&mut self) {
        self.width_override = Some(!self.width_override.unwrap_or(self.full_width));
    }

    /// 当前是否全角（含临时切换覆盖）。
    pub fn is_full_width(&self) -> bool {
        self.width_override.unwrap_or(self.full_width)
    }
    fn translate(&mut self, key: char) -> Option<String> {
        self.translate_with(key, true)
    }

    /// `chinese = false` skips the Chinese punctuation table and keeps only width handling.
    fn translate_with(&mut self, key: char, chinese: bool) -> Option<String> {
        if chinese && !self.english && self.chinese_punctuation {
            let mapped = match key {
                '.' => Some('。'),
                ',' => Some('，'),
                '?' => Some('？'),
                '!' => Some('！'),
                ':' => Some('：'),
                ';' => Some('；'),
                '(' => Some('（'),
                ')' => Some('）'),
                '[' => Some('「'),
                ']' => Some('」'),
                '<' => Some('《'),
                '>' => Some('》'),
                '\\' => Some('、'),
                '"' => {
                    self.double_quote_open = !self.double_quote_open;
                    Some(if self.double_quote_open { '“' } else { '”' })
                }
                '\'' => {
                    self.single_quote_open = !self.single_quote_open;
                    Some(if self.single_quote_open { '‘' } else { '’' })
                }
                _ => None,
            };
            if let Some(value) = mapped {
                return Some(value.to_string());
            }
        }
        if self.width_override.unwrap_or(self.full_width) {
            if key == ' ' {
                return Some("　".into());
            }
            if ('!'..='~').contains(&key) {
                return char::from_u32(key as u32 + 0xfee0).map(|c| c.to_string());
            }
        }
        None
    }

    /// Query the installed reading engine without changing composition.
    pub fn reverse_lookup(&self, text: &str) -> Option<String> {
        self.pinyin.as_ref()?.reverse_lookup(text)
    }

    /// Apply changed engine options and refresh composition without committing it.
    pub fn configure_engines(&mut self, options: &EngineOptions) -> bool {
        if self.engine_options.as_ref() == Some(options) {
            return false;
        }
        self.engine_options = Some(*options);
        if let Some(engine) = self.wubi.as_mut() {
            engine.configure(options);
        }
        if let Some(engine) = self.pinyin.as_mut() {
            engine.configure(options);
        }
        if self.composing {
            self.recompute_with_commit(false);
        }
        true
    }

    pub fn mode(&self) -> InputMode {
        self.mode
    }

    /// 切换方案时保留已输入的编码，并按新模式重算候选（ADR-302）。
    ///
    /// 新模式若没有候选，缓冲区仍然保留（用户可以继续补码或按 Esc 取消），
    /// 不再像旧行为那样把整段编码清掉。这里用 `recompute_with_commit(false)`：
    /// 换模式不应触发「四码自动上屏」，那会让用户莫名其妙多出几个字。
    pub fn set_mode(&mut self, mode: InputMode) {
        if self.mode == mode {
            return;
        }
        self.mode = mode;
        if self.composing {
            self.page = 0;
            let _ = self.recompute_with_commit(false);
        }
    }

    pub fn cycle_mode(&mut self) -> InputMode {
        self.set_mode(self.mode.next());
        self.mode
    }

    pub fn composing(&self) -> bool {
        self.composing
    }

    pub fn buffer(&self) -> &str {
        &self.buffer
    }

    /// 预编辑文本：已分段选定的文字 + 还没转换的编码（ADR-330）。没有分段选词时等于 [`Session::buffer`]。
    pub fn preedit(&self) -> String {
        format!("{}{}", self.pending, self.buffer)
    }

    /// 取走最近一次「分段拼出来」的整句（拼写, 文字），供宿主层学成用户词；只能取一次。
    pub fn take_assembled(&mut self) -> Option<(String, String)> {
        self.assembled.take()
    }

    pub fn candidates(&self) -> &[Candidate] {
        let size = self.page_size.max(1);
        let start = (self.page * size).min(self.candidates.len());
        &self.candidates[start..(start + size).min(self.candidates.len())]
    }

    /// Set page length without changing the composition.
    pub fn set_page_size(&mut self, size: usize) {
        let size = size.clamp(3, 9);
        if self.page_size != size {
            self.page_size = size;
            self.arrange_mixed_fallback();
            self.page = 0;
        }
    }

    /// Merge local user entries and rank within each engine source.
    ///
    /// 五笔侧的学习结果**不再改权重刻度**，而是把学过的候选按固定步数上移（ADR-304 P1）：
    /// 学过至少一次上移 1 位、至少 4 次上移 2 位，**永不越过首位**。
    /// 这样"用过一次"不会推翻静态词频排序（老做法 `weight + learned.min(32)` 会让
    /// 一个生僻词永久压住高频词），也修掉了单字完全不吃学习的问题。
    pub fn personalize(&mut self, extra: Vec<Candidate>, score: impl Fn(&Candidate) -> u32) {
        // ADR-396：表里已有的文本不再作为"用户词"重复插入——它的学习次数仍按原候选的码读取，
        // 走原来的有界位次上移；只有**表里没有**的自造词/新词才进入用户词档位。
        let known: std::collections::HashSet<&str> =
            self.candidates.iter().map(|c| c.text.as_str()).collect();
        let extra: Vec<Candidate> = extra
            .into_iter()
            .filter(|c| !known.contains(c.text.as_str()))
            .collect();
        drop(known);
        self.candidates.extend(extra);
        let mut scored: Vec<_> = self
            .candidates
            .drain(..)
            .map(|c| {
                let learned = score(&c);
                // 拼音与用户词按学习分排；码表候选仍用静态权重（ADR-393/396）。
                let frequency = if c.source == CandidateSource::Pinyin || c.is_user_word {
                    i64::from(learned)
                } else {
                    c.rank_weight
                };
                (c, frequency, learned)
            })
            .collect();
        scored.sort_by(|(a, a_score, a_learned), (b, b_score, b_learned)| {
            compare_candidates(a, *a_score, *a_learned, b, *b_score, *b_learned)
        });
        let mut seen = std::collections::HashSet::new();
        let mut scored: Vec<_> = scored
            .into_iter()
            .filter(|(c, _, _)| seen.insert(c.text.clone()))
            .collect();
        let table_count = scored
            .iter()
            .take_while(|(c, _, _)| c.source != CandidateSource::Pinyin)
            .count();
        Self::promote_learned(&mut scored, table_count);
        self.candidates = scored.into_iter().map(|(c, _, _)| c).collect();
        self.arrange_mixed_fallback();
        self.page = self.page.min(self.page_count().saturating_sub(1));
    }

    /// 有界位次上移：只在码表候选段内、按学习次数走固定步长。
    ///
    /// 单字与多字同一规则（老实现给单字 `bonus = 0`，等于单字永远学不动）。
    /// 首位保护（ADR-304）自 ADR-399 起有一个例外：**选满 [`PROMOTE_TO_FIRST_PICKS`] 次**、
    /// 且当前首位**不是一/二级简码命中**时，允许升到第一（否则"永远第二"无解）。
    fn promote_learned(scored: &mut Vec<(Candidate, i64, u32)>, table_count: usize) {
        if table_count < 2 {
            return;
        }
        // 简码命中/用户词/模糊/其余各成一块（排序键里已保证连续），上移不得跨块：
        // 否则"学过"的补全候选会压到简码命中或用户词前面（ADR-393/396）。
        let class =
            |c: &Candidate, learned: u32| (c.is_short_code, user_word_tier(c, learned), c.is_fuzzy);
        // ADR-399：首位只在"首位不是简码命中"时才可被学过的候选推翻。
        let first_is_short_code = scored.first().is_some_and(|(c, _, _)| c.is_short_code);
        let mut index = 0;
        while index < table_count {
            let learned = scored[index].2;
            let steps = match learned {
                0 => 0,
                1..=3 => 1,
                _ => 2,
            };
            if steps == 0 {
                index += 1;
                continue;
            }
            let key = class(&scored[index].0, learned);
            let mut floor = index;
            while floor > 0 && class(&scored[floor - 1].0, scored[floor - 1].2) == key {
                floor -= 1;
            }
            // 首位保护（ADR-304）+ ADR-399 例外（方案 B 修正）：分数 ≥ 8、至少是首位的 2 倍，
            // 且首位不是简码命中。单次主动选择只加 ≈首位/4，永远到不了 2 倍。
            let first_learned = scored.first().map_or(0, |(_, _, learned)| *learned);
            let reaches_first = learned >= PROMOTE_TO_FIRST_PICKS
                && learned >= first_learned.saturating_mul(2)
                && !first_is_short_code;
            let protected = usize::from(index > 0 && !reaches_first);
            let target = index.saturating_sub(steps).max(floor).max(protected);
            if target < index {
                let entry = scored.remove(index);
                scored.insert(target, entry);
            }
            index += 1;
        }
    }

    fn arrange_mixed_fallback(&mut self) {
        if self.mode != InputMode::Mixed {
            return;
        }
        // Stable source partition preserves each engine's learned ordering.
        self.candidates
            .sort_by_key(|c| c.source == CandidateSource::Pinyin);
        let table_count = self
            .candidates
            .iter()
            .take_while(|c| c.source != CandidateSource::Pinyin)
            .count();
        if table_count == 0 {
            return;
        }
        let full = self.buffer.len() >= 3
            && self.candidates[table_count..]
                .iter()
                .take(4)
                .filter(|c| {
                    !c.is_fuzzy
                        && !c.is_initial
                        && !c.is_prefix
                        && c.consumed == 0
                        && c.text.chars().count() == 1
                })
                .count()
                == 4;
        let slots = if full { 4.min(self.page_size - 1) } else { 2 };
        let eligible: Vec<_> = self
            .candidates
            .iter()
            .enumerate()
            .filter(|(_, c)| c.source == CandidateSource::Pinyin && !c.is_fuzzy)
            .take(slots)
            .map(|(index, _)| index)
            .collect();
        if eligible.is_empty() {
            return;
        }
        let insertion = table_count.min(self.page_size - slots);
        let mut fallback = Vec::new();
        for index in eligible.into_iter().rev() {
            fallback.push(self.candidates.remove(index));
        }
        fallback.reverse();
        self.candidates.splice(insertion..insertion, fallback);
    }

    pub fn page_index(&self) -> usize {
        self.page
    }

    pub fn page_count(&self) -> usize {
        self.candidates.len().div_ceil(self.page_size.max(1))
    }

    pub fn page(&mut self, delta: i32) {
        self.page = (self.page as i64 + i64::from(delta))
            .clamp(0, self.page_count().saturating_sub(1) as i64) as usize;
    }

    pub fn committed(&self) -> &str {
        &self.committed
    }

    /// 按当前模式返回活跃引擎（M0：Mixed 只走五笔；拼音兜底 M2 接入）。
    fn active_engines(&self) -> Vec<&dyn Engine> {
        let mut engines: Vec<&dyn Engine> = Vec::new();
        // 分段选词进行中：剩下的编码只按拼音解释，五笔不再插进来（也就不会四码自动上屏）。
        if !self.pending.is_empty() {
            engines.extend(self.pinyin.as_deref());
            return engines;
        }
        match self.mode {
            InputMode::Mixed => {
                if let Some(e) = self.wubi.as_deref() {
                    engines.push(e);
                }
                if let Some(e) = self.pinyin.as_deref() {
                    engines.push(e);
                }
            }
            InputMode::WubiOnly => {
                if let Some(e) = self.wubi.as_deref() {
                    engines.push(e);
                }
            }
            InputMode::PinyinOnly => {
                if let Some(e) = self.pinyin.as_deref() {
                    engines.push(e);
                }
            }
        }
        engines
    }

    /// 处理一个按键。
    pub fn handle_key(&mut self, key: char) -> KeyOutcome {
        self.assembled = None;
        match self.handle_key_inner(key) {
            // 上屏文本以 `commit` 写入的为准：它带上了分段选词已选定的前半段。
            KeyOutcome::Committed(_) => KeyOutcome::Committed(self.committed.clone()),
            other => other,
        }
    }

    fn handle_key_inner(&mut self, key: char) -> KeyOutcome {
        // 只对「紧跟」生效：任何按键都会消耗这个标记（ADR-325）。
        let after_digit = std::mem::take(&mut self.after_digit);
        if self.english {
            if let Some(text) = self.translate(key) {
                self.commit(&text);
                return KeyOutcome::Committed(text);
            }
            return KeyOutcome::PassThrough;
        }
        if !self.composing {
            if key.is_ascii_lowercase() {
                self.composing = true;
                self.buffer.clear();
                self.buffer.push(key);
                return self.recompute();
            }
            // 组合外直接上屏的数字才算数；组合内的数字是选词键，不走到这里。
            self.after_digit = key.is_ascii_digit();
            let keep_ascii =
                after_digit && self.digit_punctuation && matches!(key, '.' | ':' | ',');
            if let Some(text) = self.translate_with(key, !keep_ascii) {
                self.commit(&text);
                return KeyOutcome::Committed(text);
            }
            return KeyOutcome::PassThrough;
        }

        match key {
            '\'' if self.mode != InputMode::WubiOnly && self.pinyin.is_some() => {
                if self.buffer.len() < MAX_COMPOSE_LEN
                    && self
                        .buffer
                        .as_bytes()
                        .last()
                        .is_some_and(u8::is_ascii_lowercase)
                {
                    self.buffer.push(key);
                    self.recompute()
                } else {
                    KeyOutcome::Consumed
                }
            }
            'a'..='z' => {
                // 达上限后忽略字母（ADR-062）：不改缓冲、不误上屏。
                if self.buffer.len() >= MAX_COMPOSE_LEN {
                    return KeyOutcome::Consumed;
                }
                self.buffer.push(key);
                self.recompute()
            }
            ' ' => {
                if let Some(outcome) = self.choose(0) {
                    outcome
                } else {
                    let text = self.buffer.clone();
                    self.commit(&text);
                    KeyOutcome::Committed(text)
                }
            }
            '\r' | '\n' => {
                let text = self.buffer.clone();
                self.commit(&text);
                KeyOutcome::Committed(text)
            }
            '1'..='9' => {
                let idx = (key as u8 - b'1') as usize;
                self.choose(idx).unwrap_or(KeyOutcome::Consumed)
            }
            '-' | '+' | '=' => {
                self.page(if key == '-' { -1 } else { 1 });
                KeyOutcome::Consumed
            }
            '\u{8}' | '\u{7f}' => {
                // 退格
                self.buffer.pop();
                if self.buffer.is_empty() && !self.pending.is_empty() {
                    // 余码删光了：已选定的前半段照常上屏，不丢字。
                    self.commit("");
                    KeyOutcome::Committed(String::new())
                } else if self.buffer.is_empty() {
                    self.cancel();
                    KeyOutcome::Consumed
                } else {
                    self.recompute()
                }
            }
            '\u{1b}' => {
                // Esc
                self.cancel();
                KeyOutcome::Consumed
            }
            ';' | '\'' if self.selection_index(key).is_some() => self
                .selection_index(key)
                .and_then(|index| self.choose(index))
                .unwrap_or(KeyOutcome::Consumed),
            '[' | ']'
                if self.pick_char_with_brackets
                    && self
                        .candidates()
                        .get(self.highlight)
                        .or_else(|| self.candidates().first())
                        .is_some_and(|c| c.text.chars().count() > 1) =>
            {
                // 以词定字：取高亮候选词的首字或末字（默认首选）；单字候选时 `[` `]` 仍是标点。
                let picked = self
                    .candidates()
                    .get(self.highlight)
                    .or_else(|| self.candidates().first())
                    .and_then(|c| {
                        if key == '[' {
                            c.text.chars().next()
                        } else {
                            c.text.chars().last()
                        }
                    });
                let text = picked.map(String::from).unwrap_or_default();
                self.commit(&text);
                KeyOutcome::Committed(text)
            }
            _ => {
                if let Some(punctuation) = self.translate(key) {
                    let text = format!(
                        "{}{}",
                        self.candidates()
                            .first()
                            .map(|c| c.text.as_str())
                            .unwrap_or(&self.buffer),
                        punctuation
                    );
                    self.commit(&text);
                    KeyOutcome::Committed(text)
                } else {
                    KeyOutcome::PassThrough
                }
            }
        }
    }

    /// 选择第 `index` 个候选并上屏，返回上屏文本。
    pub fn select(&mut self, index: usize) -> Option<String> {
        self.assembled = None;
        match self.choose(index)? {
            KeyOutcome::Committed(_) => Some(self.committed.clone()),
            // 分段选词：还没上屏，返回空串；调用方应按 `composing()` 刷新预编辑。
            _ => Some(String::new()),
        }
    }

    /// 选定本页第 `index` 个候选。
    ///
    /// 普通候选直接上屏；**分段候选**（只代表输入的前一段，ADR-330）先记入预编辑，
    /// 余下的编码留在组合里继续选，全部选完才一起上屏。
    fn choose(&mut self, index: usize) -> Option<KeyOutcome> {
        let candidate = self.candidates().get(index)?.clone();
        let partial = candidate.consumed > 0
            && candidate.consumed < self.buffer.len()
            && self.buffer.is_char_boundary(candidate.consumed);
        let letters =
            |code: &str| -> String { code.chars().filter(char::is_ascii_lowercase).collect() };
        if partial {
            self.pending.push_str(&candidate.text);
            self.pending_code.push_str(&letters(&candidate.code));
            self.buffer.drain(..candidate.consumed);
            let rest = self.buffer.trim_start_matches('\'').to_owned();
            self.buffer = rest;
            if self.buffer.is_empty() {
                self.commit("");
                return Some(KeyOutcome::Committed(String::new()));
            }
            self.page = 0;
            let _ = self.recompute_with_commit(false);
            return Some(KeyOutcome::Consumed);
        }
        let assembled = (!self.pending.is_empty()
            && candidate.source == CandidateSource::Pinyin
            && !candidate.is_prefix)
            .then(|| {
                (
                    format!("{}{}", self.pending_code, letters(&candidate.code)),
                    format!("{}{}", self.pending, candidate.text),
                )
            });
        self.commit(&candidate.text);
        self.assembled = assembled;
        Some(KeyOutcome::Committed(String::new()))
    }

    /// End an input context while retaining its mode and transient preferences.
    pub fn focus_out(&mut self) {
        self.cancel();
        self.after_digit = false;
        self.double_quote_open = false;
        self.single_quote_open = false;
    }

    /// 取消当前组合。
    pub fn cancel(&mut self) {
        self.composing = false;
        self.buffer.clear();
        self.candidates.clear();
        self.pending.clear();
        self.pending_code.clear();
        self.page = 0;
        self.highlight = 0;
    }

    /// 上屏：分段选词已选定的前半段（若有）+ `text`。
    fn commit(&mut self, text: &str) {
        self.committed.clear();
        self.committed.push_str(&self.pending);
        self.committed.push_str(text);
        self.cancel();
    }

    fn recompute(&mut self) -> KeyOutcome {
        self.recompute_with_commit(true)
    }

    fn recompute_with_commit(&mut self, allow_commit: bool) -> KeyOutcome {
        let mut merged: Vec<Candidate> = Vec::new();
        let mut auto: Option<String> = None;

        for engine in self.active_engines() {
            // 引擎只处理不超过其声明码长的输入（五笔 4 / 拼音 32），避免长码无用功（ADR-062）。
            if self.buffer.len() > engine.max_code_length() {
                continue;
            }
            let result = engine.convert(&self.buffer, 256);
            if result.should_commit.is_some() && auto.is_none() {
                auto = result.should_commit;
            }
            merged.extend(result.candidates);
        }

        // Deduplicate by source priority, exact spelling and then frequency.
        // Check before deduplication: a pinyin alternative may share text with
        // another table candidate and lose its source during the merge.
        let auto = auto.filter(|text| {
            self.mode != InputMode::Mixed
                || !merged.iter().any(|candidate| {
                    // 拼音补全只是「猜下文」，不能拦住五笔四码唯一上屏（ADR-326）。
                    candidate.source == CandidateSource::Pinyin
                        && !candidate.is_prefix
                        && candidate.text != *text
                })
        });
        merged.sort_by(|a, b| compare_candidates(a, a.rank_weight, 0, b, b.rank_weight, 0));
        let mut seen = std::collections::HashSet::new();
        merged.retain(|c| seen.insert(c.text.clone()));
        self.candidates = merged;
        self.arrange_mixed_fallback();
        self.page = 0;
        self.highlight = 0;

        if let Some(text) = auto.filter(|_| allow_commit) {
            self.commit(&text);
            KeyOutcome::Committed(text)
        } else {
            KeyOutcome::Consumed
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    struct AutoConflictEngine(EngineType, &'static str);
    impl Engine for AutoConflictEngine {
        fn convert(&self, input: &str, _: usize) -> ConvertResult {
            if input != "wang" {
                return ConvertResult::default();
            }
            let source = if self.0 == EngineType::Pinyin {
                CandidateSource::Pinyin
            } else {
                CandidateSource::CodeTable
            };
            ConvertResult {
                candidates: vec![Candidate::new(self.1, input, 10, source)],
                should_commit: if self.0 == EngineType::CodeTable {
                    Some(self.1.into())
                } else {
                    None
                },
            }
        }
        fn engine_type(&self) -> EngineType {
            self.0
        }
        fn max_code_length(&self) -> usize {
            32
        }
    }

    #[test]
    fn mixed_auto_commit_waits_for_distinct_pinyin_and_allows_explicit_choice() {
        for key in ['1', '2', ' ', '\u{1b}', '\u{8}', 'a'] {
            let mut s = Session::new(InputMode::Mixed);
            s.set_wubi_engine(Box::new(AutoConflictEngine(EngineType::CodeTable, "佢")));
            s.set_pinyin_engine(Box::new(AutoConflictEngine(EngineType::Pinyin, "王")));
            for ch in "wang".chars() {
                assert_eq!(s.handle_key(ch), KeyOutcome::Consumed);
            }
            assert_eq!(s.buffer(), "wang");
            assert_eq!(s.committed(), "");
            let result = s.handle_key(key);
            match key {
                '1' | ' ' => assert_eq!(result, KeyOutcome::Committed("佢".into())),
                '2' => assert_eq!(result, KeyOutcome::Committed("王".into())),
                '\u{1b}' => assert_eq!(s.buffer(), ""),
                '\u{8}' => assert_eq!(s.buffer(), "wan"),
                _ => assert_eq!(s.buffer(), "wanga"),
            }
        }
    }

    #[test]
    fn pinyin_completions_do_not_block_unique_wubi_auto_commit() {
        struct CompletionOnly;
        impl Engine for CompletionOnly {
            fn convert(&self, input: &str, _: usize) -> ConvertResult {
                let mut guess = Candidate::new("王国", "wang guo", 1, CandidateSource::Pinyin);
                guess.is_prefix = true;
                ConvertResult {
                    candidates: if input == "wang" {
                        vec![guess]
                    } else {
                        Vec::new()
                    },
                    should_commit: None,
                }
            }
            fn engine_type(&self) -> EngineType {
                EngineType::Pinyin
            }
            fn max_code_length(&self) -> usize {
                32
            }
        }
        let mut s = Session::new(InputMode::Mixed);
        s.set_wubi_engine(Box::new(AutoConflictEngine(EngineType::CodeTable, "佢")));
        s.set_pinyin_engine(Box::new(CompletionOnly));
        for ch in "wan".chars() {
            assert_eq!(s.handle_key(ch), KeyOutcome::Consumed);
        }
        assert_eq!(s.handle_key('g'), KeyOutcome::Committed("佢".into()));
    }

    #[test]
    fn pure_wubi_and_same_text_mixed_keep_unique_auto_commit() {
        for mode in [InputMode::WubiOnly, InputMode::Mixed] {
            let mut s = Session::new(mode);
            s.set_wubi_engine(Box::new(AutoConflictEngine(EngineType::CodeTable, "佢")));
            s.set_pinyin_engine(Box::new(AutoConflictEngine(
                EngineType::Pinyin,
                if mode == InputMode::Mixed {
                    "佢"
                } else {
                    "王"
                },
            )));
            for ch in "wan".chars() {
                s.handle_key(ch);
            }
            assert_eq!(s.handle_key('g'), KeyOutcome::Committed("佢".into()));
        }
    }

    #[test]
    fn full_pinyin_expands_without_displacing_wubi_first() {
        let mut s = Session::new(InputMode::Mixed);
        s.set_page_size(7);
        s.set_wubi_engine(Box::new(ManyEngine));
        s.handle_key('a');
        s.handle_key('n');
        s.handle_key('i');
        let extra = ["爱", "哎", "艾", "矮"]
            .into_iter()
            .map(|text| Candidate::new(text, "ani", 10, CandidateSource::Pinyin))
            .collect();
        s.personalize(extra, |_| 0);
        assert_eq!(s.candidates()[0].text, "词00");
        assert!(s.candidates()[3..7]
            .iter()
            .all(|c| c.source == CandidateSource::Pinyin));
        s.set_page_size(3);
        assert_eq!(s.candidates()[0].text, "词00");
    }

    #[test]
    fn mixed_fallback_has_a_fixed_start_for_one_or_two_pinyin_candidates() {
        for size in [3, 5, 9] {
            for count in [1, 2] {
                let mut s = Session::new(InputMode::Mixed);
                s.set_page_size(size);
                s.set_wubi_engine(Box::new(ManyEngine));
                s.handle_key('a');
                let extra = (0..count)
                    .map(|i| Candidate::new(format!("拼{i}"), "a", 10 - i, CandidateSource::Pinyin))
                    .collect();
                s.personalize(extra, |_| 0);
                assert_eq!(s.candidates()[size - 2].text, "拼0");
                for index in 0..size - 2 {
                    assert_eq!(s.candidates()[index].text, format!("词{index:02}"));
                }
                assert_eq!(
                    s.handle_key(char::from(b'1' + (size - 2) as u8)),
                    KeyOutcome::Committed("拼0".into())
                );
            }
        }
    }

    #[test]
    fn mixed_fallback_stays_visible_after_learning_and_page_size_changes() {
        let mut s = Session::new(InputMode::Mixed);
        s.set_wubi_engine(Box::new(ManyEngine));
        s.handle_key('a');
        let pin = |text: &str, weight| Candidate::new(text, "a", weight, CandidateSource::Pinyin);
        let mut fuzzy = pin("模糊", 1000);
        fuzzy.is_fuzzy = true;
        s.personalize(vec![pin("拼一", 20), pin("拼二", 10), fuzzy], |_| 0);
        let texts = |s: &Session| -> Vec<String> {
            s.candidates().iter().map(|c| c.text.clone()).collect()
        };
        assert_eq!(texts(&s)[0], "词00");
        assert_eq!(texts(&s)[7], "拼一");
        assert_eq!(texts(&s)[8], "拼二");

        // 首位保护：选择次数未到门槛（<8）时，最多升到第 2 位（ADR-304）。
        s.personalize(vec![], |c| if c.text == "词01" { 7 } else { 0 });
        assert_eq!(texts(&s)[0], "词00");
        assert_eq!(texts(&s)[1], "词01");
        assert_eq!(texts(&s)[7], "拼一");

        // ADR-399：选满 8 次即可推翻首位（此时首位不是简码命中）。
        s.personalize(vec![], |c| if c.text == "词01" { 8 } else { 0 });
        assert_eq!(texts(&s)[0], "词01", "选满 8 次应升到第一");
        assert_eq!(texts(&s)[1], "词00");
        assert_eq!(texts(&s)[7], "拼一", "兜底位置不因学习改变");

        // 第三位学过一次仍只上移一位。
        s.personalize(vec![], |c| u32::from(c.text == "词02"));
        let texts_after = texts(&s);
        let index = texts_after.iter().position(|t| t == "词02").unwrap();
        assert!(index <= 2, "一次选择最多上移一位：{texts_after:?}");

        // 翻页与原顺序无关；缩小每页后兜底仍在前两页之内。
        s.page(1);
        assert_eq!(
            texts(&s)[0],
            "词07",
            "第二页从第 10 位开始（前两位已被学习改写）"
        );
        s.page(-1);
        s.set_page_size(3);
        assert_eq!(texts(&s)[0], "词00");
        assert_eq!(texts(&s)[1], "拼一", "缩小每页后兜底必须仍然可见");
        assert_eq!(s.handle_key('2'), KeyOutcome::Committed("拼一".into()));
    }

    #[test]
    fn pinyin_separator_preserves_raw_buffer_editing_and_mode_quotes() {
        for mode in [InputMode::Mixed, InputMode::PinyinOnly] {
            let mut s = Session::new(mode);
            s.set_pinyin_engine(Box::new(AutoConflictEngine(EngineType::Pinyin, "王")));
            s.set_input_options(false, true);
            for ch in "xi''an".chars() {
                assert_eq!(s.handle_key(ch), KeyOutcome::Consumed);
            }
            assert_eq!(s.buffer(), "xi'an");
            assert_eq!(s.committed(), "");
            s.handle_key('\u{8}');
            s.handle_key('\u{8}');
            assert_eq!(s.buffer(), "xi'");
            s.handle_key('\u{8}');
            assert_eq!(s.buffer(), "xi");
            s.handle_key('\'');
            assert_eq!(s.handle_key('\r'), KeyOutcome::Committed("xi'".into()));
            assert_eq!(s.handle_key('\''), KeyOutcome::Committed("‘".into()));
        }
        let mut s = session_with_wubi(InputMode::WubiOnly);
        s.set_input_options(false, true);
        s.handle_key('a');
        assert_eq!(s.handle_key('\''), KeyOutcome::Committed("甲‘".into()));
    }

    struct MockEngine;

    impl Engine for MockEngine {
        fn convert(&self, input: &str, _max: usize) -> ConvertResult {
            let mut candidates = Vec::new();
            if input.contains('a') {
                candidates.push(Candidate::new("甲", input, 10, CandidateSource::CodeTable));
            }
            if input.contains('b') {
                candidates.push(Candidate::new("乙", input, 9, CandidateSource::CodeTable));
            }
            ConvertResult {
                candidates,
                should_commit: None,
            }
        }

        fn engine_type(&self) -> EngineType {
            EngineType::CodeTable
        }

        fn max_code_length(&self) -> usize {
            4
        }
    }

    fn session_with_wubi(mode: InputMode) -> Session {
        let mut s = Session::new(mode);
        s.set_wubi_engine(Box::new(MockEngine));
        s
    }

    struct ManyEngine;
    impl Engine for ManyEngine {
        fn convert(&self, input: &str, max: usize) -> ConvertResult {
            ConvertResult {
                candidates: (0..20)
                    .take(max)
                    .map(|i| {
                        Candidate::new(
                            format!("词{i:02}"),
                            input,
                            100 - i,
                            CandidateSource::CodeTable,
                        )
                    })
                    .collect(),
                should_commit: None,
            }
        }
        fn engine_type(&self) -> EngineType {
            EngineType::CodeTable
        }
        fn max_code_length(&self) -> usize {
            4
        }
    }

    struct ChangingEngine(bool);
    impl Engine for ChangingEngine {
        fn configure(&mut self, options: &EngineOptions) {
            self.0 = options.fuzzy;
        }
        fn convert(&self, input: &str, _max: usize) -> ConvertResult {
            ConvertResult {
                candidates: (0..20)
                    .map(|i| {
                        Candidate::new(
                            format!("{}-{i:02}", if self.0 { "new" } else { "old" }),
                            input,
                            100 - i,
                            CandidateSource::Pinyin,
                        )
                    })
                    .collect(),
                should_commit: if self.0 {
                    Some("must-not-commit-on-config".into())
                } else {
                    None
                },
            }
        }
        fn engine_type(&self) -> EngineType {
            EngineType::Pinyin
        }
        fn max_code_length(&self) -> usize {
            32
        }
    }

    #[test]
    fn engine_option_changes_recompute_without_commit_and_duplicates_preserve_page() {
        let mut first = Session::new(InputMode::PinyinOnly);
        let mut second = Session::new(InputMode::PinyinOnly);
        let mut options = EngineOptions {
            auto_commit: false,
            z_wildcard: true,
            fuzzy: false,
            double_pinyin: false,
        };
        for session in [&mut first, &mut second] {
            session.set_pinyin_engine(Box::new(ChangingEngine(false)));
            session.configure_engines(&options);
            session.handle_key('a');
            session.page(1);
        }
        assert_eq!(first.page_index(), 1);
        assert!(!first.configure_engines(&options));
        assert_eq!(first.page_index(), 1);
        options.fuzzy = true;
        assert!(first.configure_engines(&options));
        assert_eq!(first.buffer(), "a");
        assert!(first.composing());
        assert_eq!(first.committed(), "");
        assert_eq!(first.page_index(), 0);
        assert_eq!(first.candidates()[0].text, "new-00");
        assert_eq!(second.candidates()[0].text, "old-09");
        second.configure_engines(&options);
        assert_eq!(second.candidates()[0].text, "new-00");
        first.page(1);
        assert!(!first.configure_engines(&options));
        assert_eq!(first.page_index(), 1);
    }

    #[test]
    fn return_commits_raw_composition_and_passes_through_when_idle() {
        for key in ['\r', '\n'] {
            let mut s = session_with_wubi(InputMode::Mixed);
            assert_eq!(s.handle_key(key), KeyOutcome::PassThrough);
            s.handle_key('a');
            assert_eq!(s.handle_key(key), KeyOutcome::Committed("a".into()));
            assert_eq!(s.committed(), "a");
            assert!(s.buffer().is_empty());
            assert!(s.candidates().is_empty());
            assert_eq!(s.handle_key(key), KeyOutcome::PassThrough);
        }
    }

    #[test]
    fn pagination_selects_visible_candidates_and_resets_on_edit() {
        let mut s = Session::new(InputMode::WubiOnly);
        s.set_wubi_engine(Box::new(ManyEngine));
        s.set_page_size(7);
        s.handle_key('a');
        assert_eq!(s.page_count(), 3);
        s.page(-1);
        assert_eq!(s.page_index(), 0);
        s.page(1);
        assert_eq!(s.candidates()[0].text, "词07");
        assert_eq!(s.handle_key('2'), KeyOutcome::Committed("词08".into()));
        s.handle_key('a');
        s.page(i32::MAX);
        assert_eq!(s.page_index(), 2);
        assert_eq!(s.candidates().len(), 6);
        s.handle_key('b');
        assert_eq!(s.page_index(), 0);
        s.page(1);
        s.handle_key('\u{7f}');
        assert_eq!(s.page_index(), 0);
        s.page(1);
        s.set_page_size(3);
        assert_eq!(s.page_index(), 0);
        assert_eq!(s.page_count(), 7);
        s.page(1);
        assert_eq!(s.select(0), Some("词03".into()));
        assert_eq!(s.page_count(), 0);
    }

    #[test]
    fn punctuation_quotes_width_and_english_are_session_state() {
        let mut s = session_with_wubi(InputMode::Mixed);
        s.set_input_options(false, true);
        s.handle_key('a');
        assert_eq!(s.handle_key(','), KeyOutcome::Committed("甲，".into()));
        assert_eq!(s.handle_key('"'), KeyOutcome::Committed("“".into()));
        assert_eq!(s.handle_key('"'), KeyOutcome::Committed("”".into()));
        s.toggle_english();
        assert_eq!(s.handle_key('a'), KeyOutcome::PassThrough);
        assert_eq!(s.handle_key('.'), KeyOutcome::PassThrough);
        s.toggle_width();
        assert_eq!(s.handle_key('A'), KeyOutcome::Committed("Ａ".into()));
        assert_eq!(s.handle_key(' '), KeyOutcome::Committed("　".into()));
        s.toggle_width();
        s.toggle_english();
        s.handle_key('x');
        assert_eq!(s.handle_key(' '), KeyOutcome::Committed("x".into()));
    }

    #[test]
    fn focus_out_resets_quotes_without_resetting_mode_or_width() {
        let mut s = session_with_wubi(InputMode::WubiOnly);
        s.set_input_options(false, true);
        assert_eq!(s.handle_key('"'), KeyOutcome::Committed("“".into()));
        s.cancel();
        assert_eq!(s.handle_key('"'), KeyOutcome::Committed("”".into()));
        assert_eq!(s.handle_key('\''), KeyOutcome::Committed("‘".into()));
        s.handle_key('a');
        s.focus_out();
        assert!(!s.composing());
        assert!(s.buffer().is_empty());
        assert_eq!(s.mode(), InputMode::WubiOnly);
        assert_eq!(s.handle_key('\''), KeyOutcome::Committed("‘".into()));
        assert_eq!(s.handle_key('"'), KeyOutcome::Committed("“".into()));
        s.toggle_english();
        s.toggle_width();
        s.focus_out();
        assert!(s.english());
        assert_eq!(s.handle_key('A'), KeyOutcome::Committed("Ａ".into()));
    }

    #[test]
    fn personalization_evaluates_each_frequency_once() {
        use std::cell::Cell;
        let mut s = session_with_wubi(InputMode::Mixed);
        s.handle_key('a');
        let original = s.candidates.len();
        let extra = vec![Candidate::new("新增", "a", 0, CandidateSource::CodeTable)];
        let calls = Cell::new(0);
        s.personalize(extra, |c| {
            calls.set(calls.get() + 1);
            u32::from(c.text == "新增")
        });
        assert_eq!(calls.get(), original + 1);
        assert_eq!(s.candidates[0].text, "甲");
    }

    #[test]
    fn wubi_learning_promotes_singles_and_phrases_by_bounded_steps() {
        // ADR-304 P1：单字与多字同一规则——学过至少一次上移 1 位、至少 4 次上移 2 位，
        // 且任何候选都不得挤掉当前首选（"首选位保护"）。
        let mut s = Session::new(InputMode::WubiOnly);
        let candidates = vec![
            Candidate::new("甲", "a", 100, CandidateSource::CodeTable),
            Candidate::new("乙", "a", 90, CandidateSource::CodeTable),
            Candidate::new("常用词", "a", 80, CandidateSource::Phrase),
            Candidate::new("冷门词", "a", 1, CandidateSource::Phrase),
        ];
        s.personalize(candidates, |c| match c.text.as_str() {
            "甲" => 0,
            "乙" => 1,     // 一次：上移 1 位，但首选位受保护
            "常用词" => 4, // 四次：上移 2 位
            _ => 9,        // 冷门词：也是上移 2 位
        });
        let texts: Vec<_> = s.candidates().iter().map(|c| c.text.as_str()).collect();
        assert_eq!(texts, ["甲", "冷门词", "常用词", "乙"]);

        // 单字确实会动（老实现 bonus 恒为 0，单字永远学不动）。
        s.personalize(vec![], |c| u32::from(c.text == "乙") * 4);
        let texts: Vec<_> = s.candidates().iter().map(|c| c.text.as_str()).collect();
        assert_eq!(texts[0], "甲", "首选位保护：学多少次都不越首位");
        assert_eq!(texts[1], "乙", "学过的单字上移到第二位");
    }

    #[test]
    fn short_code_precedes_high_frequency_completion_on_every_path() {
        // ADR-304 P0 + ADR-393：官方简码（码短于全码的 1–3 键取码）优先级高于静态权重，
        // 任何学习步进也不得把它挤下去。
        struct BoundaryEngine;
        impl Engine for BoundaryEngine {
            fn convert(&self, input: &str, _: usize) -> ConvertResult {
                let mut prefix = Candidate::new("乙", "ab", 1000, CandidateSource::CodeTable);
                prefix.is_prefix = input != "ab";
                let mut short = Candidate::new("甲", input, 1, CandidateSource::CodeTable);
                short.is_short_code = input == "a";
                ConvertResult {
                    candidates: vec![prefix, short],
                    should_commit: None,
                }
            }
            fn engine_type(&self) -> EngineType {
                EngineType::CodeTable
            }
            fn max_code_length(&self) -> usize {
                4
            }
        }
        for mode in [InputMode::WubiOnly, InputMode::Mixed] {
            let mut s = Session::new(mode);
            s.set_wubi_engine(Box::new(BoundaryEngine));
            for _ in 0..3 {
                s.handle_key('a');
                assert_eq!(s.candidates()[0].text, "甲", "简码命中必须首选");
                s.personalize(vec![], |_| u32::MAX);
                assert_eq!(s.candidates()[0].text, "甲", "学习不得越过简码命中");
                s.handle_key('b');
                assert_eq!(s.candidates()[0].text, "乙");
                s.handle_key('\u{8}');
                assert_eq!(s.candidates()[0].text, "甲");
                assert_eq!(s.handle_key('2'), KeyOutcome::Committed("乙".into()));
            }
        }
    }

    #[test]
    fn rare_exact_code_does_not_outrank_common_completion() {
        // ADR-393：码恰好等于输入但只是生僻字全码（非简码）时按权重排。
        // `tsh` = 㣔（权重 1，非简码）不能压住 4 码的「箱」（权重 1196）。
        struct RareExactEngine;
        impl Engine for RareExactEngine {
            fn convert(&self, input: &str, _: usize) -> ConvertResult {
                let mut rare = Candidate::new("㣔", input, 1, CandidateSource::CodeTable);
                rare.is_prefix = false;
                let mut common = Candidate::new("箱", "tshf", 1196, CandidateSource::CodeTable);
                common.is_prefix = true;
                ConvertResult {
                    candidates: vec![rare, common],
                    should_commit: None,
                }
            }
            fn engine_type(&self) -> EngineType {
                EngineType::CodeTable
            }
            fn max_code_length(&self) -> usize {
                4
            }
        }
        let mut s = Session::new(InputMode::WubiOnly);
        s.set_wubi_engine(Box::new(RareExactEngine));
        s.handle_key('t');
        assert_eq!(s.candidates()[0].text, "箱");
        assert_eq!(s.candidates()[1].text, "㣔");
        // 学习只能在码表段内做有界上移，且不越首选位保护。
        s.personalize(vec![], |c| u32::from(c.text == "㣔") * 4);
        assert_eq!(s.candidates()[0].text, "箱");
        assert_eq!(s.candidates()[1].text, "㣔");
    }

    #[test]
    fn learning_reaches_first_after_enough_picks_but_never_displaces_a_short_code() {
        // ADR-399：选满 8 次的表内候选可以升到第一……
        let mut s = Session::new(InputMode::WubiOnly);
        let a = Candidate::new("甲", "a", 100, CandidateSource::CodeTable);
        let mut b = Candidate::new("乙", "a", 90, CandidateSource::CodeTable);
        b.is_prefix = false;
        s.personalize(vec![a, b], |c| u32::from(c.text == "乙") * 7);
        assert_eq!(s.candidates()[0].text, "甲", "7 次仍不越首位");
        s.personalize(vec![], |c| u32::from(c.text == "乙") * 8);
        assert_eq!(s.candidates()[0].text, "乙", "8 次允许升到第一");
        assert_eq!(s.candidates()[1].text, "甲");

        // 方案 B（修正）：≥8 分且**至少是首位的 2 倍**。首位 1000 分时 1999 不够、2000 才够；
        // 首位没有历史（或历史很小）时就是字面的 8 次；单次主动选择（≈首位/4）永远不够。
        let first = Candidate::new("历史", "a", 100, CandidateSource::CodeTable);
        let other = Candidate::new("常选", "a", 1, CandidateSource::CodeTable);
        for (challenger, expected) in [
            (7u32, "历史"),
            (8, "历史"),
            (1000, "历史"),
            (1999, "历史"),
            (2000, "常选"),
        ] {
            let mut s = Session::new(InputMode::WubiOnly);
            s.personalize(vec![first.clone(), other.clone()], |c| {
                match c.text.as_str() {
                    "历史" => 1000,
                    _ => challenger,
                }
            });
            assert_eq!(
                s.candidates()[0].text,
                expected,
                "挑战者 {challenger} 分时的首位"
            );
        }

        // ……但首位是简码命中时例外：简码承诺不动（ADR-304/394）。
        let mut s = Session::new(InputMode::WubiOnly);
        let mut short = Candidate::new("你", "wq", 234_587, CandidateSource::CodeTable);
        short.is_short_code = true;
        let other = Candidate::new("像", "wqje", 31_874, CandidateSource::CodeTable);
        s.personalize(vec![short, other], |c| u32::from(c.text == "像") * 50);
        assert_eq!(s.candidates()[0].text, "你", "简码命中永不被学习推翻");
        assert_eq!(s.candidates()[1].text, "像");
    }

    #[test]
    fn user_word_with_two_or_more_picks_goes_before_table_candidates() {
        // ADR-396：自造词/新词选过 ≥2 次就是明确意图，排在码表候选之前；简码命中仍在最前。
        let mut s = Session::new(InputMode::WubiOnly);
        let mut short = Candidate::new("你", "wq", 234_587, CandidateSource::CodeTable);
        short.is_short_code = true;
        let table = Candidate::new("像", "wqje", 31_874, CandidateSource::CodeTable);
        let mut user = Candidate::new("甲乙丙", "wq", 0, CandidateSource::CodeTable);
        user.is_user_word = true;
        s.personalize(vec![short, table, user], |c| {
            u32::from(c.text == "甲乙丙") * 3
        });
        let texts: Vec<_> = s.candidates().iter().map(|c| c.text.as_str()).collect();
        let mut expected = vec!["甲乙丙", "像"];
        expected.insert(0, "你");
        assert_eq!(texts, expected, "简码命中 → 用户词（≥2 次）→ 码表权重");
    }

    #[test]
    fn user_word_with_a_single_pick_keeps_the_bounded_promotion() {
        // ADR-396：只选过一次（很可能打错）不走用户词档位，仍按 ADR-304 的 +1 位次上移。
        let mut s = Session::new(InputMode::WubiOnly);
        let mut short = Candidate::new("你", "wq", 234_587, CandidateSource::CodeTable);
        short.is_short_code = true;
        let a = Candidate::new("像", "wqje", 31_874, CandidateSource::CodeTable);
        let b = Candidate::new("你们", "wqwu", 21_386, CandidateSource::CodeTable);
        let mut user = Candidate::new("丁戊己", "wq", 0, CandidateSource::CodeTable);
        user.is_user_word = true;
        s.personalize(vec![short, a, b, user], |c| u32::from(c.text == "丁戊己"));
        let texts: Vec<_> = s.candidates().iter().map(|c| c.text.as_str()).collect();
        assert_eq!(texts, ["你", "像", "丁戊己", "你们"], "一次选择只上移一位");
    }

    #[test]
    fn personalization_keeps_exact_pinyin_before_fuzzy_even_with_maximal_learning() {
        let mut session = Session::new(InputMode::PinyinOnly);
        let exact = Candidate::new("张", "zhang", 9, CandidateSource::Pinyin);
        let mut fuzzy = Candidate::new("脏", "zang", i32::MAX, CandidateSource::Pinyin);
        fuzzy.is_fuzzy = true;
        session.personalize(
            vec![fuzzy, exact],
            |c| if c.is_fuzzy { u32::MAX } else { 0 },
        );
        assert_eq!(session.candidates()[0].text, "张");
        assert_eq!(session.candidates()[1].text, "脏");
    }

    #[test]
    fn compose_buffer_is_bounded_and_backspace_recovers() {
        let mut s = session_with_wubi(InputMode::WubiOnly);
        for _ in 0..MAX_COMPOSE_LEN {
            assert_eq!(s.handle_key('a'), KeyOutcome::Consumed);
        }
        assert_eq!(s.buffer().len(), MAX_COMPOSE_LEN);
        // 超限字母被忽略：不改变组合、不误上屏。
        assert_eq!(s.handle_key('b'), KeyOutcome::Consumed);
        assert_eq!(s.buffer().len(), MAX_COMPOSE_LEN);
        assert_eq!(s.committed(), "");
        // 退格后恢复可输入。
        assert_eq!(s.handle_key('\u{7f}'), KeyOutcome::Consumed);
        assert_eq!(s.buffer().len(), MAX_COMPOSE_LEN - 1);
        s.handle_key('b');
        assert_eq!(s.buffer().len(), MAX_COMPOSE_LEN);
    }

    #[test]
    fn engines_are_skipped_beyond_declared_code_length() {
        use std::sync::atomic::{AtomicUsize, Ordering};
        use std::sync::Arc;

        struct CountingEngine(Arc<AtomicUsize>);
        impl Engine for CountingEngine {
            fn convert(&self, input: &str, _max: usize) -> ConvertResult {
                self.0.fetch_add(1, Ordering::SeqCst);
                ConvertResult {
                    candidates: vec![Candidate::new("甲", input, 1, CandidateSource::CodeTable)],
                    should_commit: None,
                }
            }
            fn engine_type(&self) -> EngineType {
                EngineType::CodeTable
            }
            fn max_code_length(&self) -> usize {
                2
            }
        }

        let calls = Arc::new(AtomicUsize::new(0));
        let mut s = Session::new(InputMode::WubiOnly);
        s.set_wubi_engine(Box::new(CountingEngine(Arc::clone(&calls))));
        s.handle_key('a');
        s.handle_key('b');
        assert_eq!(calls.load(Ordering::SeqCst), 2);
        // 超出引擎声明码长后不再调用引擎（ADR-062）。
        s.handle_key('c');
        s.handle_key('d');
        assert_eq!(calls.load(Ordering::SeqCst), 2);
        assert_eq!(s.buffer(), "abcd");
        assert!(s.candidates().is_empty());
    }

    #[test]
    fn punctuation_right_after_a_digit_stays_ascii_when_enabled() {
        let mut s = session_with_wubi(InputMode::Mixed);
        s.set_input_options(false, true);
        // Off: the historical behaviour (3.14 -> 3。14) is unchanged.
        assert_eq!(s.handle_key('3'), KeyOutcome::PassThrough);
        assert_eq!(s.handle_key('.'), KeyOutcome::Committed("。".into()));

        s.set_digit_punctuation(true);
        for (key, expected) in [
            ('3', KeyOutcome::PassThrough),
            ('.', KeyOutcome::PassThrough),
            ('1', KeyOutcome::PassThrough),
            (':', KeyOutcome::PassThrough),
            ('4', KeyOutcome::PassThrough),
            // ADR-368：数字串里的逗号也保持半角（千分位 `1,000`）。
            (',', KeyOutcome::PassThrough),
            ('0', KeyOutcome::PassThrough),
            ('.', KeyOutcome::PassThrough),
            // 数字外的句点仍中文（标记已被 `.` 消耗）。
            ('.', KeyOutcome::Committed("。".into())),
        ] {
            assert_eq!(s.handle_key(key), expected, "key {key:?}");
        }
        // The marker is consumed by any key and by losing focus.
        s.handle_key('5');
        s.handle_key(' ');
        assert_eq!(s.handle_key('.'), KeyOutcome::Committed("。".into()));
        s.handle_key('5');
        s.focus_out();
        assert_eq!(s.handle_key('.'), KeyOutcome::Committed("。".into()));
        // A digit that selects a candidate is not a typed number.
        s.handle_key('a');
        assert!(matches!(s.handle_key('1'), KeyOutcome::Committed(_)));
        assert_eq!(s.handle_key('.'), KeyOutcome::Committed("。".into()));
        // Full width keeps the width conversion but not the Chinese mapping.
        s.set_input_options(true, true);
        assert_eq!(s.handle_key('3'), KeyOutcome::Committed("３".into()));
        assert_eq!(s.handle_key('.'), KeyOutcome::Committed("．".into()));
        assert_eq!(s.handle_key('.'), KeyOutcome::Committed("。".into()));
    }

    #[test]
    fn semicolon_quote_and_brackets_select_only_when_enabled_and_meaningful() {
        struct Words;
        impl Engine for Words {
            fn convert(&self, input: &str, _: usize) -> ConvertResult {
                let texts: &[&str] = match input {
                    "ab" => &["你好", "世界", "我们"],
                    "a" => &["工"],
                    _ => &[],
                };
                ConvertResult {
                    candidates: texts
                        .iter()
                        .enumerate()
                        .map(|(i, t)| {
                            Candidate::new(*t, input, 100 - i as i32, CandidateSource::CodeTable)
                        })
                        .collect(),
                    should_commit: None,
                }
            }
            fn engine_type(&self) -> EngineType {
                EngineType::CodeTable
            }
            fn max_code_length(&self) -> usize {
                4
            }
        }
        let typed = |mode: InputMode, enabled: bool, keys: &str| -> KeyOutcome {
            let mut s = Session::new(mode);
            s.set_wubi_engine(Box::new(Words));
            s.set_input_options(false, true);
            s.set_selection_keys(enabled, enabled);
            let mut last = KeyOutcome::Consumed;
            for key in keys.chars() {
                last = s.handle_key(key);
            }
            last
        };
        let committed = |text: &str| KeyOutcome::Committed(text.into());
        // Off: unchanged punctuation behaviour.
        assert_eq!(
            typed(InputMode::WubiOnly, false, "ab;"),
            committed("你好；")
        );
        assert_eq!(
            typed(InputMode::WubiOnly, false, "ab["),
            committed("你好「")
        );
        // On: second / third candidate, first / last character.
        assert_eq!(typed(InputMode::WubiOnly, true, "ab;"), committed("世界"));
        assert_eq!(typed(InputMode::WubiOnly, true, "ab'"), committed("我们"));
        assert_eq!(typed(InputMode::WubiOnly, true, "ab["), committed("你"));
        assert_eq!(typed(InputMode::WubiOnly, true, "ab]"), committed("好"));
        // Highlighted candidate drives `[` / `]`; out-of-range falls back to the first.
        let typed_highlight = |index: usize, keys: &str| -> KeyOutcome {
            let mut s = Session::new(InputMode::WubiOnly);
            s.set_wubi_engine(Box::new(Words));
            s.set_input_options(false, true);
            s.set_selection_keys(true, true);
            s.handle_key('a');
            s.handle_key('b');
            s.set_highlight(index);
            let mut last = KeyOutcome::Consumed;
            for key in keys.chars() {
                last = s.handle_key(key);
            }
            last
        };
        assert_eq!(typed_highlight(1, "["), committed("世"));
        assert_eq!(typed_highlight(1, "]"), committed("界"));
        assert_eq!(typed_highlight(2, "["), committed("我"));
        assert_eq!(typed_highlight(2, "]"), committed("们"));
        assert_eq!(typed_highlight(99, "["), committed("你"));
        // Highlighting a single-character candidate keeps the punctuation fallback.
        let mut s = Session::new(InputMode::WubiOnly);
        s.set_wubi_engine(Box::new(Words));
        s.set_input_options(false, true);
        s.set_selection_keys(true, true);
        s.handle_key('a');
        s.set_highlight(0);
        assert_eq!(s.handle_key('['), committed("工「"));
        // Nothing to pick: fall back to punctuation instead of swallowing the key.
        assert_eq!(typed(InputMode::WubiOnly, true, "a;"), committed("工；"));
        assert_eq!(typed(InputMode::WubiOnly, true, "a["), committed("工「"));
        // Outside a composition the keys are plain punctuation.
        assert_eq!(typed(InputMode::WubiOnly, true, ";"), committed("；"));
        // With a pinyin engine in play `'` stays the syllable separator.
        let mut s = Session::new(InputMode::Mixed);
        s.set_wubi_engine(Box::new(Words));
        s.set_pinyin_engine(Box::new(Words));
        s.set_selection_keys(true, true);
        s.handle_key('a');
        s.handle_key('b');
        assert_eq!(s.selection_index('\''), None);
        assert_eq!(s.handle_key('\''), KeyOutcome::Consumed);
        assert_eq!(s.buffer(), "ab'");
        assert_eq!(s.selection_index(';'), None, "no candidates for ab'");
    }

    #[test]
    fn full_width_reflects_options_and_override() {
        let mut s = Session::new(InputMode::Mixed);
        s.set_input_options(false, false);
        assert!(!s.is_full_width());
        s.toggle_width();
        assert!(s.is_full_width());
        s.set_input_options(false, false);
        assert!(
            s.is_full_width(),
            "unchanged configure preserves temporary toggle"
        );
        s.set_input_options(true, false);
        assert!(s.is_full_width());
        s.set_input_options(false, false);
        assert!(!s.is_full_width());
        assert_eq!(s.handle_key('1'), KeyOutcome::PassThrough);
        s.toggle_english();
        s.set_input_options(true, false);
        assert!(s.english());
        assert_eq!(s.handle_key('1'), KeyOutcome::Committed("１".into()));
    }

    #[test]
    fn width_preference_does_not_cancel_composition_or_change_other_state() {
        let mut s = session_with_wubi(InputMode::Mixed);
        s.set_input_options(false, true);
        s.handle_key('a');
        let candidates = s.candidates().to_vec();
        s.set_input_options(true, true);
        assert_eq!(s.buffer(), "a");
        assert_eq!(s.candidates(), candidates);
        assert!(s.composing());
        assert!(!s.english());
        assert_eq!(s.mode(), InputMode::Mixed);
        assert_eq!(s.handle_key(','), KeyOutcome::Committed("甲，".into()));
    }

    #[test]
    fn mode_cycle() {
        assert_eq!(InputMode::Mixed.next(), InputMode::WubiOnly);
        assert_eq!(InputMode::WubiOnly.next(), InputMode::PinyinOnly);
        assert_eq!(InputMode::PinyinOnly.next(), InputMode::Mixed);
    }

    #[test]
    fn toggle_width_keeps_the_composition() {
        let mut s = session_with_wubi(InputMode::WubiOnly);
        assert_eq!(s.handle_key('w'), KeyOutcome::Consumed);
        assert_eq!(s.handle_key('a'), KeyOutcome::Consumed);
        let before = s.candidates().to_vec();
        assert!(!before.is_empty());
        s.toggle_width();
        assert!(s.is_full_width(), "width toggles");
        assert!(
            s.composing(),
            "width switch must keep the composition (ADR-302)"
        );
        assert_eq!(s.buffer(), "wa", "buffer survives the width switch");
        assert_eq!(
            s.candidates(),
            before.as_slice(),
            "candidates survive unchanged"
        );
    }

    #[test]
    fn set_mode_keeps_the_buffer_and_recomputes() {
        let mut s = session_with_wubi(InputMode::WubiOnly);
        assert_eq!(s.handle_key('a'), KeyOutcome::Consumed);
        assert_eq!(s.buffer(), "a");
        assert!(!s.candidates().is_empty());
        s.set_mode(InputMode::Mixed);
        assert_eq!(s.mode(), InputMode::Mixed);
        assert!(
            s.composing(),
            "switching mode must keep the composition (ADR-302)"
        );
        assert_eq!(s.buffer(), "a", "buffer survives the mode switch");
        assert!(
            !s.candidates().is_empty(),
            "candidates are recomputed for the new mode"
        );
    }

    #[test]
    fn set_mode_without_candidates_keeps_the_buffer_for_escape() {
        // 新模式没有任何候选时也不能清空编码：用户还可以 Esc 或继续补码。
        let mut s = Session::new(InputMode::Mixed);
        s.set_wubi_engine(Box::new(MockEngine));
        assert_eq!(s.handle_key('c'), KeyOutcome::Consumed);
        assert!(s.candidates().is_empty());
        s.set_mode(InputMode::PinyinOnly);
        assert_eq!(s.buffer(), "c");
        assert!(s.candidates().is_empty());
        assert_eq!(s.handle_key('\u{1b}'), KeyOutcome::Consumed);
        assert!(!s.composing(), "escape still cancels");
    }

    #[test]
    fn mode_from_str() {
        assert_eq!("mixed".parse::<InputMode>(), Ok(InputMode::Mixed));
        assert!("nope".parse::<InputMode>().is_err());
    }

    #[test]
    fn typing_produces_candidates() {
        let mut s = session_with_wubi(InputMode::Mixed);
        assert_eq!(s.handle_key('a'), KeyOutcome::Consumed);
        assert!(s.composing());
        assert!(s.candidates().iter().any(|c| c.text == "甲"));
    }

    #[test]
    fn space_commits_first() {
        let mut s = session_with_wubi(InputMode::Mixed);
        s.handle_key('a');
        match s.handle_key(' ') {
            KeyOutcome::Committed(text) => assert_eq!(text, "甲"),
            other => panic!("expected commit, got {other:?}"),
        }
        assert!(!s.composing());
        assert_eq!(s.committed(), "甲");
    }

    #[test]
    fn digit_selects_candidate() {
        let mut s = session_with_wubi(InputMode::Mixed);
        s.handle_key('a');
        s.handle_key('b');
        match s.handle_key('2') {
            KeyOutcome::Committed(text) => assert_eq!(text, "乙"),
            other => panic!("expected commit, got {other:?}"),
        }
    }

    #[test]
    fn backspace_and_escape() {
        let mut s = session_with_wubi(InputMode::Mixed);
        s.handle_key('a');
        s.handle_key('b');
        assert_eq!(s.buffer(), "ab");
        s.handle_key('\u{8}');
        assert_eq!(s.buffer(), "a");
        s.handle_key('\u{8}');
        assert!(!s.composing());
        s.handle_key('x');
        s.handle_key('\u{1b}');
        assert!(!s.composing());
    }

    #[test]
    fn pinyin_mode_without_engine_yields_no_candidates() {
        let mut s = session_with_wubi(InputMode::PinyinOnly);
        assert_eq!(s.handle_key('a'), KeyOutcome::Consumed);
        assert!(s.candidates().is_empty());
    }
}
