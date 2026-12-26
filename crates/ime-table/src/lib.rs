//! 码表引擎（五笔）。
//!
//! 排序数组 + 文本 TSV；精确二分 + 前缀区间扫描。cedarwood/二进制/mmap 为带触发条件的可选优化（ADR-060）。
//!
//! 内存：`code` 与候选文本存在各自的连续字节缓冲里，用偏移索引；候选扁平存储（ADR-082）。
//! 对外仍暴露 owned 的 [`Entry`]（查询时物化），热路径直接用紧凑存储。

#![forbid(unsafe_code)]

pub mod learning;

use std::error::Error;
use std::fmt;
use std::sync::{Arc, OnceLock};

use ime_core::{Candidate, CandidateSource, ConvertResult, Engine, EngineType};

/// 码表词条（对外拥有的视图；内部为紧凑偏移存储）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Entry {
    pub text: String,
    pub weight: i32,
}

/// 解析 TSV 码表（`code\ttext\tweight`）时的错误。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TsvError {
    /// 行缺列（列数不是 3，或 code/text 为空）。
    MissingColumn { line: usize },
    /// weight 不是合法整数。
    InvalidWeight { line: usize, value: String },
}

impl fmt::Display for TsvError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            TsvError::MissingColumn { line } => {
                write!(f, "第 {line} 行缺列（应为 code\\ttext\\tweight）")
            }
            TsvError::InvalidWeight { line, value } => {
                write!(f, "第 {line} 行权重非法：{value}")
            }
        }
    }
}

impl Error for TsvError {}

/// 一个 code 组：指向 [`Table::codes`] 的区间，以及其候选在 [`Table::entries`] 的下标区间。
#[derive(Debug, Clone, Copy)]
struct Group {
    code_start: u32,
    code_len: u32,
    entry_start: u32,
    entry_end: u32,
}

/// 构建期的行索引：code/text 已写入连续缓冲，这里只保留偏移与权重。
///
/// 单遍解析用它替代每行 `String`+`Vec<Entry>` 中间表，避免加载期大量
/// 临时小分配造成分配器碎片（ADR-255）。
#[derive(Debug, Clone, Copy)]
struct RawEntry {
    code_start: u32,
    code_len: u32,
    text_start: u32,
    text_len: u32,
    weight: i32,
}

/// 紧凑候选：指向 [`Table::texts`] 的区间 + 权重。
#[derive(Debug, Clone, Copy)]
struct Packed {
    text_start: u32,
    text_len: u32,
    weight: i32,
}

/// 享有硬优先的简码最大码长（ADR-394）。
///
/// 只有**官方按高频裁定**的一级（25 条）与二级（598 条）简码保留"命中即首选"；
/// 三级简码表（D17-ter，3,362 条）是机械筛选「全码前三位成立且不撞码」，不是高频集合
/// （该表字频中位数只有 114，47% 的条目弱于同前缀的更热补全），因此 3 键回归权重排序。
const PRIVILEGED_SHORT_CODE_MAX_LEN: usize = 2;

/// 3 键输入里“常用精确单字”的门槛权重（ADR-408）。
///
/// 经验证：阈值 500 覆盖 `讯`(4086)、`否`(1000)、若/五/性/加 等常用三码字，
/// 同时保住 `aat`→荛(1) / `adg`→葳(5) 这类生僻字不抢回首位。权重来自 jieba 词频
/// （ADR-400），阈值用于区分“真实常用字”与低频/兜底条目，不是新的数据列。
const COMMON_EXACT_SINGLE_MIN_WEIGHT: i32 = 500;

/// 命中门槛时，多字词组补全相对单字的权重折减倍数（ADR-408）。
///
/// `weight` 是 jieba 的同源词频（ADR-400），但 3 键补全一个尚未打完的词组时，
/// 词组词频天然高于精确单字词频；折减 8 倍后 `讯`/`否` 等常用精确单字回到首位，
/// 同时仍让真正更热门的词组保持竞争力。实现用整数比：非词组补全乘 8，词组补全保持原值。
const PHRASE_COMPLETION_DISCOUNT: i64 = 8;

/// 内存码表：紧凑连续存储 + 按 `code` 字典序排列的组索引。
///
/// 精确查询用二分；前缀预测用区间扫描（同前缀的 code 在排序后连续）。
#[derive(Debug, Clone, Default)]
pub struct Table {
    /// 全部 code 拼接（按 code 字典序）。
    codes: Box<str>,
    /// 全部候选文本拼接。
    texts: Box<str>,
    /// 按 code 升序的组索引。
    groups: Vec<Group>,
    /// 扁平候选（按组连续）。
    entries: Vec<Packed>,
    /// Only the four all-wildcard queries at the session limit, shared by this snapshot.
    all_wildcards: [OnceLock<ConvertResult>; 4],
}

impl Table {
    pub fn new() -> Self {
        Self::default()
    }

    /// 追加一条候选（构建期使用；查询前需 [`Table::finalize`]）。
    pub fn insert(&mut self, code: &str, text: &str, weight: i32) {
        let mut rows = self.rows();
        match rows.iter_mut().find(|(c, _)| c == code) {
            Some((_, list)) => list.push(Entry {
                text: text.to_string(),
                weight,
            }),
            None => rows.push((
                code.to_string(),
                vec![Entry {
                    text: text.to_string(),
                    weight,
                }],
            )),
        }
        *self = Self::from_rows(rows);
    }

    /// 从 TSV 文本（`code\ttext\tweight`）构建码表。
    ///
    /// 解析规则（对不可信输入）：
    /// - 空行与 `#` 开头的注释行忽略；
    /// - 每行必须是 3 列且 code/text 非空，否则 [`TsvError::MissingColumn`]；
    /// - weight 必须可解析为 `i32`，否则 [`TsvError::InvalidWeight`]；
    /// - 同码多候选全部保留，构建完成后组内按 `weight` 降序（等权按 text 升序）。
    pub fn from_tsv(input: &str) -> Result<Table, TsvError> {
        // 单遍解析：不再为每行构造 String/Vec<Entry> 中间表（ADR-255）。
        let mut codes = String::with_capacity(input.len() / 4);
        let mut texts = String::with_capacity(input.len() / 2);
        let mut raw: Vec<RawEntry> = Vec::new();
        for (idx, raw_line) in input.lines().enumerate() {
            let line_no = idx + 1;
            let line = raw_line.trim_start_matches('\u{feff}').trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let mut fields = line.split('\t');
            let (Some(code), Some(text), Some(weight_str), None) =
                (fields.next(), fields.next(), fields.next(), fields.next())
            else {
                return Err(TsvError::MissingColumn { line: line_no });
            };
            let code = code.trim();
            let text = text.trim();
            let weight_str = weight_str.trim();
            if code.is_empty() || text.is_empty() {
                return Err(TsvError::MissingColumn { line: line_no });
            }
            let weight = weight_str
                .parse::<i32>()
                .map_err(|_| TsvError::InvalidWeight {
                    line: line_no,
                    value: weight_str.to_string(),
                })?;
            let code_start = codes.len() as u32;
            codes.push_str(code);
            let text_start = texts.len() as u32;
            texts.push_str(text);
            raw.push(RawEntry {
                code_start,
                code_len: code.len() as u32,
                text_start,
                text_len: text.len() as u32,
                weight,
            });
        }
        let code_of = |entry: &RawEntry| {
            &codes[entry.code_start as usize..(entry.code_start + entry.code_len) as usize]
        };
        let text_of = |entry: &RawEntry| {
            &texts[entry.text_start as usize..(entry.text_start + entry.text_len) as usize]
        };
        raw.sort_by(|a, b| code_of(a).cmp(code_of(b)));
        let mut groups: Vec<Group> = Vec::new();
        let mut entries: Vec<Packed> = Vec::with_capacity(raw.len());
        let mut i = 0;
        while i < raw.len() {
            let code = code_of(&raw[i]);
            let mut end = i + 1;
            while end < raw.len() && code_of(&raw[end]) == code {
                end += 1;
            }
            let run = &mut raw[i..end];
            run.sort_by(|a, b| {
                b.weight
                    .cmp(&a.weight)
                    .then_with(|| text_of(a).cmp(text_of(b)))
            });
            let first = run[0];
            let entry_start = entries.len() as u32;
            entries.extend(run.iter().map(|entry| Packed {
                text_start: entry.text_start,
                text_len: entry.text_len,
                weight: entry.weight,
            }));
            groups.push(Group {
                code_start: first.code_start,
                code_len: first.code_len,
                entry_start,
                entry_end: entries.len() as u32,
            });
            i = end;
        }
        drop(raw);
        codes.shrink_to_fit();
        texts.shrink_to_fit();
        entries.shrink_to_fit();
        groups.shrink_to_fit();
        Ok(Self {
            codes: codes.into_boxed_str(),
            texts: texts.into_boxed_str(),
            groups,
            entries,
            all_wildcards: Default::default(),
        })
    }

    /// 构建完成后调用一次：组内按权重降序，组间按 code 字典序。
    pub fn finalize(&mut self) {
        let mut rows = self.rows();
        for (_, list) in rows.iter_mut() {
            list.sort_by(|a, b| b.weight.cmp(&a.weight).then_with(|| a.text.cmp(&b.text)));
            list.shrink_to_fit();
        }
        rows.sort_by(|a, b| a.0.cmp(&b.0));
        rows.shrink_to_fit();
        *self = Self::from_rows(rows);
    }

    /// 精确查询：返回该码下的候选（按权重降序）。
    pub fn exact(&self, code: &str) -> Option<Vec<Entry>> {
        let i = self.group_index(code)?;
        Some(
            self.group_entries(i)
                .map(|(text, weight)| Entry {
                    text: text.to_string(),
                    weight,
                })
                .collect(),
        )
    }

    /// 前缀预测：返回所有 `code` 以 `prefix` 开头的 `(code, entry)`，最多 `limit` 条。
    pub fn prefix(&self, prefix: &str, limit: usize) -> Vec<(String, Entry)> {
        let mut out = Vec::new();
        let start = self.groups.partition_point(|g| self.code_of(g) < prefix);
        for i in start..self.groups.len() {
            let code = self.code_of_index(i);
            if !code.starts_with(prefix) {
                break;
            }
            for (text, weight) in self.group_entries(i) {
                if out.len() >= limit {
                    return out;
                }
                out.push((
                    code.to_string(),
                    Entry {
                        text: text.to_string(),
                        weight,
                    },
                ));
            }
        }
        out
    }

    pub fn len(&self) -> usize {
        self.groups.len()
    }

    pub fn is_empty(&self) -> bool {
        self.groups.is_empty()
    }

    // ---- 紧凑存储的内部视图（crate 内使用）----

    fn code_of(&self, g: &Group) -> &str {
        let start = g.code_start as usize;
        &self.codes[start..start + g.code_len as usize]
    }

    fn code_of_index(&self, i: usize) -> &str {
        self.code_of(&self.groups[i])
    }

    fn group_entries(&self, i: usize) -> impl Iterator<Item = (&str, i32)> {
        let g = self.groups[i];
        self.entries[g.entry_start as usize..g.entry_end as usize]
            .iter()
            .map(move |p| {
                let start = p.text_start as usize;
                (&self.texts[start..start + p.text_len as usize], p.weight)
            })
    }

    /// `code` 是否为 `text` 的 1–2 键简码（ADR-393/394）。
    ///
    /// 判定规则：`code` 是 1–2 键，且**同一文字还有一个以它为前缀的更长的码**。官方一级/二级
    /// 简码表（D17/D17-bis）的入表校验正是「简码 = 全码前缀」（报告 238），所以这条派生规则与
    /// 权威表在当前数据上完全一致；「生僻字的三码全码」（如 `tsh` = 㣔）没有更长的码，也不会被误判。
    fn code_is_short_for(&self, code: &str, text: &str) -> bool {
        if code.len() > PRIVILEGED_SHORT_CODE_MAX_LEN {
            return false;
        }
        let start = self.groups.partition_point(|g| self.code_of(g) < code);
        for i in start..self.groups.len() {
            let other = self.code_of_index(i);
            if !other.starts_with(code) {
                break;
            }
            if other.len() > code.len() && self.group_entries(i).any(|(t, _)| t == text) {
                return true;
            }
        }
        false
    }

    fn group_index(&self, code: &str) -> Option<usize> {
        self.groups
            .binary_search_by(|g| self.code_of(g).cmp(code))
            .ok()
    }

    /// 精确码 `code` 下是否存在权重达到门槛的单字条目（ADR-408）。
    fn has_common_exact_single(&self, code: &str) -> bool {
        let Some(index) = self.group_index(code) else {
            return false;
        };
        self.group_entries(index).any(|(text, weight)| {
            text.chars().nth(1).is_none() && weight >= COMMON_EXACT_SINGLE_MIN_WEIGHT
        })
    }

    /// 解码为可变的 `(code, 候选)` 行（仅供构建/自测）。
    fn rows(&self) -> Vec<(String, Vec<Entry>)> {
        (0..self.groups.len())
            .map(|i| {
                let list = self
                    .group_entries(i)
                    .map(|(text, weight)| Entry {
                        text: text.to_string(),
                        weight,
                    })
                    .collect();
                (self.code_of_index(i).to_string(), list)
            })
            .collect()
    }

    /// 把 `(code, 候选)` 行编码为紧凑存储。
    fn from_rows(rows: Vec<(String, Vec<Entry>)>) -> Self {
        let mut codes = String::new();
        let mut texts = String::new();
        let mut groups = Vec::with_capacity(rows.len());
        let mut entries: Vec<Packed> = Vec::new();
        for (code, list) in rows {
            let code_start = codes.len() as u32;
            codes.push_str(&code);
            let code_len = code.len() as u32;
            let entry_start = entries.len() as u32;
            for e in list {
                let text_start = texts.len() as u32;
                let text_len = e.text.len() as u32;
                texts.push_str(&e.text);
                entries.push(Packed {
                    text_start,
                    text_len,
                    weight: e.weight,
                });
            }
            let entry_end = entries.len() as u32;
            groups.push(Group {
                code_start,
                code_len,
                entry_start,
                entry_end,
            });
        }
        entries.shrink_to_fit();
        groups.shrink_to_fit();
        Self {
            codes: codes.into_boxed_str(),
            texts: texts.into_boxed_str(),
            groups,
            entries,
            all_wildcards: Default::default(),
        }
    }
}

/// 候选排序键：一/二级简码命中优先 → 有效权重降序 → 原始权重降序 → 精确命中 → 文本升序 → 码升序。
///
/// 有效权重默认等于原始权重；ADR-408 的 3 键常用精确单字门槛命中时，
/// 非词组补全候选乘 [`PHRASE_COMPLETION_DISCOUNT`]，等价于把多字词组补全折减后再比较。
type Rank<'a> = (
    bool,
    i64,
    i32,
    bool,
    std::cmp::Reverse<&'a str>,
    std::cmp::Reverse<&'a str>,
);

/// ADR-410：只索引入围文本，借用码表数据，空间随候选上限而非匹配数增长。
#[derive(Default)]
struct DistinctTop<'a> {
    ranked: std::collections::BTreeSet<Rank<'a>>,
    by_text: std::collections::HashMap<&'a str, Rank<'a>>,
}

impl<'a> DistinctTop<'a> {
    fn insert(&mut self, rank: Rank<'a>, max: usize) {
        if max == 0 || (self.ranked.len() == max && self.ranked.first().is_some_and(|r| rank <= *r))
        {
            return;
        }
        let (_, _, _, _, std::cmp::Reverse(text), _) = rank;
        if let Some(old) = self.by_text.get(text) {
            if rank <= *old {
                return;
            }
            self.ranked.remove(old);
        } else if self.ranked.len() == max {
            let Some((_, _, _, _, std::cmp::Reverse(worst), _)) = self.ranked.pop_first() else {
                return;
            };
            self.by_text.remove(worst);
        }
        self.by_text.insert(text, rank);
        self.ranked.insert(rank);
    }
}

fn push_ranked<'a>(
    top: &mut DistinctTop<'a>,
    table: &Table,
    input: &str,
    code: &'a str,
    entries: impl Iterator<Item = (&'a str, i32)>,
    max: usize,
    discount_phrase_completions: bool,
) {
    let exact = code == input;
    // 1 键精确命中一律算简码命中（ADR-304，一级简码里有 7 个不是全码前缀）；
    // 2 键才需要判断"这个码是不是该字的二级简码"；3 键按权重排（ADR-394），
    // 但同码存在常用精确单字时多字词组补全按 ADR-408 折减。
    let derive = exact && input.len() == PRIVILEGED_SHORT_CODE_MAX_LEN;
    for (text, weight) in entries {
        let short_hit =
            exact && (input.len() == 1 || (derive && table.code_is_short_for(code, text)));
        let score = if discount_phrase_completions && (exact || text.chars().nth(1).is_none()) {
            i64::from(weight) * PHRASE_COMPLETION_DISCOUNT
        } else {
            i64::from(weight)
        };
        let rank: Rank<'a> = (
            short_hit,
            score,
            weight,
            exact,
            std::cmp::Reverse(text),
            std::cmp::Reverse(code),
        );
        top.insert(rank, max);
    }
}

/// 码表引擎：把 [`Table`] 适配到 [`Engine`] trait。
pub struct CodeTableEngine {
    table: Arc<Table>,
    max_code_len: usize,
    auto_commit: bool,
    z_wildcard: bool,
}

impl CodeTableEngine {
    pub fn new(table: Table, max_code_len: usize) -> Self {
        Self::new_shared(Arc::new(table), max_code_len)
    }

    /// Share immutable table data while retaining independent engine options.
    pub fn new_shared(table: Arc<Table>, max_code_len: usize) -> Self {
        Self {
            table,
            max_code_len,
            auto_commit: true,
            z_wildcard: false,
        }
    }
}

impl Engine for CodeTableEngine {
    fn configure(&mut self, options: &ime_core::EngineOptions) {
        self.auto_commit = options.auto_commit;
        self.z_wildcard = options.z_wildcard;
    }
    fn convert(&self, input: &str, max: usize) -> ConvertResult {
        let wildcard = self.z_wildcard && input.contains('z');
        if wildcard && max == 256 && input.len() <= 4 && input.bytes().all(|b| b == b'z') {
            return self.table.all_wildcards[input.len() - 1]
                .get_or_init(|| self.lookup(input, max, true))
                .clone();
        }
        self.lookup(input, max, wildcard)
    }

    fn engine_type(&self) -> EngineType {
        EngineType::CodeTable
    }

    fn max_code_length(&self) -> usize {
        self.max_code_len
    }
}

impl CodeTableEngine {
    fn lookup(&self, input: &str, max: usize, wildcard: bool) -> ConvertResult {
        use std::cmp::Reverse;
        // ADR-408：仅 3 键、非通配、存在常用精确单字时，3 键词组补全才折减。
        let discount_phrase_completions =
            !wildcard && input.len() == 3 && self.table.has_common_exact_single(input);
        let mut top = DistinctTop::default();
        let all_wildcards = wildcard && input.bytes().all(|b| b == b'z');
        let mut visit = |i: usize| {
            let code = self.table.code_of_index(i);
            if !wildcard
                || (code.len() >= input.len()
                    && (all_wildcards
                        || input
                            .bytes()
                            .zip(code.bytes())
                            .all(|(a, b)| a == b'z' || a == b)))
            {
                push_ranked(
                    &mut top,
                    &self.table,
                    input,
                    code,
                    self.table.group_entries(i),
                    max,
                    discount_phrase_completions,
                );
            }
        };
        let groups = &self.table.groups;
        let bytes = |g: &Group| self.table.code_of(g).as_bytes();
        if let (true, [b'z', second, ..]) = (wildcard, input.as_bytes()) {
            if *second == b'z' {
                (0..groups.len()).for_each(visit);
            } else {
                // For zh…, seek to the h interval in each actual first-byte bucket.
                let mut start = groups.partition_point(|g| bytes(g).is_empty());
                while start < groups.len() {
                    let first = bytes(&groups[start])[0];
                    let end = start + groups[start..].partition_point(|g| bytes(g)[0] == first);
                    let prefix = [first, *second];
                    let lo = start
                        + groups[start..end].partition_point(|g| bytes(g) < prefix.as_slice());
                    for (i, group) in groups.iter().enumerate().take(end).skip(lo) {
                        if !bytes(group).starts_with(&prefix) {
                            break;
                        }
                        visit(i);
                    }
                    start = end;
                }
            }
        } else {
            let head = if wildcard {
                input.split('z').next().unwrap_or("")
            } else {
                input
            };
            let start = groups.partition_point(|g| self.table.code_of(g) < head);
            for (i, group) in groups.iter().enumerate().skip(start) {
                if !self.table.code_of(group).starts_with(head) {
                    break;
                }
                visit(i);
            }
        }
        let candidates = top
            .ranked
            .into_iter()
            .rev()
            .map(
                |(short_hit, score, weight, exact, Reverse(text), Reverse(code))| {
                    let mut c = Candidate::new(text, code, weight, CandidateSource::CodeTable);
                    c.is_prefix = !exact;
                    c.is_short_code = short_hit;
                    c.rank_weight = score;
                    c
                },
            )
            .collect();

        // 自动上屏：仅当输入为满码长度且精确唯一（"四码唯一自动上屏"的保守实现）。
        let should_commit = if self.auto_commit && !wildcard && input.len() == self.max_code_len {
            match self.table.exact(input) {
                Some(list) if list.len() == 1 => Some(list[0].text.clone()),
                _ => None,
            }
        } else {
            None
        };

        ConvertResult {
            candidates,
            should_commit,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adversarial_corpus_is_handled_without_panicking() {
        let long_number = "9".repeat(1000);
        let cases: Vec<String> = vec![
            String::new(),
            "\n\n".into(),
            "# only comment\n".into(),
            "\u{feff}wq\t你\t1\n".into(),
            "wq\t你\t1\r\n".into(),
            "wq\t你\n".into(),
            "wq\t\t1\n".into(),
            "\t你\t1\n".into(),
            format!("wq\t你\t{long_number}\n"),
            "wq\t你\tx\n".into(),
            "wq\t你\t1\textra\n".into(),
            "wq\t🦄\t1\n".into(),
            "a".repeat(100_000),
        ];
        for case in cases {
            let _ = Table::from_tsv(&case);
        }
    }

    /// 真实样本的迷你核心码表（与 `data/generated/wubi86-core.tsv` 同构）。
    fn core_table() -> Table {
        Table::from_tsv(
            "# code\ttext\tweight\n\
             \n\
             wqay\t低\t15504\n\
             wqiy\t你\t234587\n\
             wqje\t像\t31874\n\
             kwwl\t中华人民共和国\t9989\n\
             kwwl\t中集集团\t5\n\
             gggg\t王\t19704\n\
             gggg\t龶\t1\n",
        )
        .unwrap()
    }

    #[test]
    fn level1_code_is_an_exact_hit_and_never_auto_commits() {
        // ADR-304 P0：一级简码以 1 字母入表后必须是「精确命中」——
        // 排在所有同前缀全码候选之前，且**不**触发自动上屏（自动上屏仍要求 4 码）。
        let mut table = Table::new();
        table.insert("g", "一", 217_830);
        table.insert("gggg", "王", 19_704);
        table.insert("gggg", "一", 400);
        table.insert("ggll", "五", 3_000);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        let result = engine.convert("g", 9);
        assert_eq!(result.candidates[0].text, "一");
        assert!(!result.candidates[0].is_prefix, "简码必须是精确命中");
        assert!(result.candidates[1].is_prefix, "其余仍是补全候选");
        assert_eq!(result.should_commit, None, "1 码不得自动上屏");

        // 四码唯一仍然自动上屏，简码不改变这条既有行为。
        assert_eq!(engine.convert("ggll", 9).should_commit, Some("五".into()));
    }

    #[test]
    fn rare_exact_code_does_not_outrank_a_common_longer_code() {
        // ADR-393：`tsh` 既是生僻字「㣔」的三码全码，也是「箱」(tshf) 的前缀。
        // 前者不是简码（没有更长的码），所以不能凭“码恰好等于输入”抢首选。
        let mut table = Table::new();
        table.insert("tsh", "㣔", 1);
        table.insert("tshf", "箱", 1196);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        let result = engine.convert("tsh", 9);
        assert_eq!(result.candidates[0].text, "箱");
        assert!(result.candidates[0].is_prefix, "箱 是补全候选");
        assert!(!result.candidates[0].is_short_code);
        assert_eq!(result.candidates[1].text, "㣔");
        assert!(!result.candidates[1].is_prefix);
        assert!(
            !result.candidates[1].is_short_code,
            "生僻字三码全码不是简码"
        );
    }

    #[test]
    fn short_code_hit_still_beats_a_heavier_completion() {
        // ADR-304/393：官方简码（码是全码真前缀）保留硬优先，哪怕权重更低。
        let mut table = Table::new();
        table.insert("bn", "也", 307);
        table.insert("bnh", "也", 307);
        table.insert("bnh", "了", 8836);
        table.insert("bnhn", "了", 8836);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        let result = engine.convert("bn", 9);
        assert_eq!(result.candidates[0].text, "也", "二级简码必须首选");
        assert!(result.candidates[0].is_short_code);
        assert_eq!(result.candidates[1].text, "了");
        assert!(!result.candidates[1].is_short_code);
    }

    #[test]
    fn three_key_short_code_does_not_outrank_a_hotter_completion() {
        // ADR-394：三级简码表是机械筛选（不是官方高频集合），3 键回归权重。
        // `gcf` 既是「至」的三级简码，也是「到」(gcfj) 的前三码；到 更热 → 到 首选。
        let mut table = Table::new();
        table.insert("gcf", "至", 43_708);
        table.insert("gcff", "至", 43_708);
        table.insert("gcfj", "到", 205_341);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        let result = engine.convert("gcf", 9);
        assert_eq!(result.candidates[0].text, "到");
        assert!(!result.candidates[0].is_short_code);
        assert_eq!(result.candidates[1].text, "至");
        assert!(!result.candidates[1].is_short_code, "3 键不再标记简码命中");
    }

    #[test]
    fn three_key_common_exact_single_beats_phrase_completion_with_floor() {
        // ADR-408：3 键精确单字 weight>=500 时，多字词组补全折减 8 倍；
        // 低频精确字（<500）不触发，仍由词组补全胜出。
        let mut table = Table::new();
        table.insert("ynf", "讯", 4_086);
        table.insert("ynft", "记者", 24_649);
        table.insert("gik", "否", 1_000);
        table.insert("gikt", "不吃", 1_059);
        table.insert("aat", "荛", 1);
        table.insert("aatk", "工程", 16_869);
        table.insert("adg", "葳", 5);
        table.insert("adgc", "甚至", 15_239);
        table.insert("gcf", "至", 43_708);
        table.insert("gcfj", "到", 205_341);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        for input in ["ynf", "gik"] {
            let result = engine.convert(input, 9);
            let expected = if input == "ynf" { "讯" } else { "否" };
            assert_eq!(result.candidates[0].text, expected, "{input}");
            assert!(!result.candidates[0].is_prefix);
        }
        // 低权重精确单字不触发门槛：生僻字不能抢回首位（ADR-394 不回归）。
        assert_eq!(engine.convert("aat", 9).candidates[0].text, "工程");
        assert_eq!(engine.convert("adg", 9).candidates[0].text, "甚至");
        // 单字补全仍按原始权重竞争（ADR-393 不回归）。
        assert_eq!(engine.convert("gcf", 9).candidates[0].text, "到");
    }

    #[test]
    fn three_key_phrase_discount_floor_is_exactly_500() {
        let mut below = Table::new();
        below.insert("abc", "甲", 499);
        below.insert("abcd", "词组", 3_000);
        below.finalize();
        assert_eq!(
            CodeTableEngine::new(below, 4).convert("abc", 9).candidates[0].text,
            "词组"
        );
        let mut at = Table::new();
        at.insert("abc", "甲", 500);
        at.insert("abcd", "词组", 3_999);
        at.finalize();
        assert_eq!(
            CodeTableEngine::new(at, 4).convert("abc", 9).candidates[0].text,
            "甲"
        );
    }

    #[test]
    fn four_key_exact_single_and_phrase_keep_pure_weight() {
        // ADR-408：4 键两边都是精确匹配，维持纯权重，不套用 3 键词组折减。
        let mut table = Table::new();
        table.insert("wwwu", "众", 11_353);
        table.insert("wwwu", "人们", 24_841);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        assert_eq!(engine.convert("wwwu", 9).candidates[0].text, "人们");
    }

    #[test]
    fn two_key_short_code_keeps_its_privilege() {
        // 二级简码是官方高频表（598 条），仍是「命中即首选」。
        let mut table = Table::new();
        table.insert("ad", "基", 3_644);
        table.insert("adwf", "基", 3_644);
        table.insert("adw", "其", 71_322);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        let result = engine.convert("ad", 9);
        assert_eq!(result.candidates[0].text, "基");
        assert!(result.candidates[0].is_short_code);
        assert_eq!(result.candidates[1].text, "其");
    }

    #[test]
    fn single_key_exact_hit_is_first_even_without_a_longer_code() {
        // ADR-304：一级简码有 7 个字不是全码前缀（有 `e` / 我 `q`…），1 键输入仍必须精确命中首选。
        let mut table = Table::new();
        table.insert("q", "我", 328);
        table.insert("trnt", "我", 328);
        table.insert("qkf", "哆", 9000);
        table.finalize();
        let engine = CodeTableEngine::new(table, 4);
        let result = engine.convert("q", 9);
        assert_eq!(result.candidates[0].text, "我");
        assert!(result.candidates[0].is_short_code);
        assert!(!result.candidates[0].is_prefix);
    }

    #[test]
    fn distinct_top_k_replaces_a_weaker_code_without_losing_another_text() {
        let mut table = Table::new();
        for (code, text, weight) in [
            ("abca", "甲", 2),
            ("abcb", "乙", 3),
            ("abcc", "甲", 5),
            ("abcd", "甲", 5),
            ("abce", "丙", 4),
            ("abcf", "丁", 1),
        ] {
            table.insert(code, text, weight);
        }
        table.finalize();
        let mut engine = CodeTableEngine::new(table, 4);
        engine.configure(&ime_core::EngineOptions {
            auto_commit: false,
            z_wildcard: true,
            fuzzy: false,
            double_pinyin: false,
        });
        for input in ["abc", "azc"] {
            assert!(engine.convert(input, 0).candidates.is_empty());
            let result = engine.convert(input, 2);
            let got: Vec<_> = result
                .candidates
                .iter()
                .map(|c| (c.text.as_str(), c.code.as_str(), c.weight))
                .collect();
            assert_eq!(got, [("甲", "abcc", 5), ("丙", "abce", 4)]);
        }
    }

    #[test]
    fn bounded_top_k_preserves_best_candidates_for_prefix_and_wildcard() {
        let mut table = Table::new();
        for i in 0..1000 {
            table.insert("abcd", &format!("词{i:04}"), i);
        }
        table.finalize();
        let mut engine = CodeTableEngine::new(table, 4);
        let expected = ["词0999", "词0998", "词0997"];
        assert_eq!(
            engine
                .convert("ab", 3)
                .candidates
                .iter()
                .map(|c| c.text.as_str())
                .collect::<Vec<_>>(),
            expected
        );
        engine.configure(&ime_core::EngineOptions {
            auto_commit: false,
            z_wildcard: true,
            fuzzy: false,
            double_pinyin: false,
        });
        assert_eq!(
            engine
                .convert("zz", 3)
                .candidates
                .iter()
                .map(|c| c.text.as_str())
                .collect::<Vec<_>>(),
            expected
        );
    }

    #[test]
    fn configured_wildcard_and_auto_commit_change_behavior() {
        let mut t = Table::new();
        t.insert("abcd", "甲", 10);
        t.insert("abce", "乙", 9);
        t.finalize();
        let mut e = CodeTableEngine::new(t, 4);
        e.configure(&ime_core::EngineOptions {
            auto_commit: false,
            z_wildcard: true,
            fuzzy: false,
            double_pinyin: false,
        });
        assert_eq!(e.convert("abcd", 9).should_commit, None);
        let r = e.convert("abcz", 9);
        assert_eq!(r.candidates.len(), 2);
        assert_eq!(r.should_commit, None);
        e.configure(&ime_core::EngineOptions {
            auto_commit: true,
            z_wildcard: false,
            fuzzy: false,
            double_pinyin: false,
        });
        assert_eq!(e.convert("abcd", 9).should_commit, Some("甲".into()));
        assert!(e.convert("abcz", 9).candidates.is_empty());
    }

    #[test]
    fn convert_matches_full_scan_reference() {
        // 暴力参考实现（全表扫描语义 + 独立的简码判定），用于逐条对照区间扫描与有界去重。
        fn reference(table: &Table, input: &str, max: usize, wildcard: bool) -> Vec<Candidate> {
            use std::cmp::Reverse;
            type Item<'a> = (bool, i64, i32, bool, Reverse<&'a str>, Reverse<&'a str>);
            let rows = table.rows();
            let discount_phrase_completions = !(wildcard && input.contains('z'))
                && input.len() == 3
                && rows.iter().any(|(code, list)| {
                    code == input
                        && list.iter().any(|entry| {
                            entry.text.chars().nth(1).is_none()
                                && entry.weight >= COMMON_EXACT_SINGLE_MIN_WEIGHT
                        })
                });
            // 一级/二级简码 = 同一文字还有以该码为前缀的更长的码（ADR-393/394）。
            let is_short = |code: &str, text: &str| {
                code.len() <= PRIVILEGED_SHORT_CODE_MAX_LEN
                    && rows.iter().any(|(other, list)| {
                        other.len() > code.len()
                            && other.starts_with(code)
                            && list.iter().any(|e| e.text == text)
                    })
            };
            let mut items: Vec<Item<'_>> = Vec::new();
            for (code, entries) in &rows {
                let matches = if wildcard && input.contains('z') {
                    code.len() >= input.len()
                        && input
                            .bytes()
                            .zip(code.bytes())
                            .all(|(a, b)| a == b'z' || a == b)
                } else {
                    code.starts_with(input)
                };
                if !matches {
                    continue;
                }
                let exact = code == input;
                for e in entries {
                    // 1 键一律算命中；2 键看是否官方二级简码；3 键不再享有硬优先（ADR-394）。
                    let short_hit = exact
                        && (input.len() == 1 || (input.len() == 2 && is_short(code, &e.text)));
                    let phrase_completion = !exact && e.text.chars().nth(1).is_some();
                    let score = if discount_phrase_completions && !phrase_completion {
                        i64::from(e.weight) * PHRASE_COMPLETION_DISCOUNT
                    } else {
                        i64::from(e.weight)
                    };
                    items.push((
                        short_hit,
                        score,
                        e.weight,
                        exact,
                        Reverse(e.text.as_str()),
                        Reverse(code.as_str()),
                    ));
                }
            }
            items.sort_unstable_by(|a, b| b.cmp(a));
            let mut seen = std::collections::HashSet::new();
            items
                .into_iter()
                .filter(|item| seen.insert(item.4))
                .take(max)
                .map(
                    |(short_hit, score, weight, exact, Reverse(text), Reverse(code))| {
                        let mut candidate =
                            Candidate::new(text, code, weight, CandidateSource::CodeTable);
                        candidate.rank_weight = score;
                        candidate.is_prefix = !exact;
                        candidate.is_short_code = short_hit;
                        candidate
                    },
                )
                .collect()
        }

        let mut table = Table::new();
        let alphabet = ["a", "b", "z"];
        let mut n = 0;
        for c0 in alphabet {
            for c1 in alphabet {
                for c2 in alphabet {
                    for _ in 0..3 {
                        table.insert(
                            &format!("{c0}{c1}{c2}"),
                            &format!("词{:03}", n % 13),
                            (n * 7) % 50,
                        );
                        n += 1;
                    }
                }
            }
        }
        table.insert("a", "甲", 4);
        table.insert("ab", "甲", 6);
        table.insert("1b", "异", 6);
        table.insert("aaa", "甲", 500);
        table.insert("aaab", "甲乙", 600);
        table.finalize();
        let mut engine = CodeTableEngine::new(table, 3);
        for wildcard in [false, true] {
            engine.configure(&ime_core::EngineOptions {
                auto_commit: false,
                z_wildcard: wildcard,
                fuzzy: false,
                double_pinyin: false,
            });
            for input in [
                "a", "ab", "az", "za", "zz", "azb", "zbz", "aaa", "bbb", "zzz", "z", "zzzz",
                "zbbb", "zzb", "zh",
            ] {
                for max in [0usize, 1, 3, 9, 256, 256, 1] {
                    let got = engine.convert(input, max).candidates;
                    let want = reference(&engine.table, input, max, wildcard);
                    assert_eq!(got, want, "input={input} max={max} wildcard={wildcard}");
                }
            }
        }
    }

    #[test]
    fn from_tsv_parses_normal_lines_and_skips_comments_and_blanks() {
        let t = Table::from_tsv("# comment\n\nwqiy\t你\t234587\n\n").unwrap();
        assert_eq!(t.len(), 1);
        let entries = t.exact("wqiy").unwrap();
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].text, "你");
        assert_eq!(entries[0].weight, 234587);
    }

    #[test]
    fn from_tsv_preserves_group_order_ties_duplicates_and_negative_weights() {
        let mut table = Table::from_tsv(
            "\u{feff}# mixed ordering\n\
             b\t乙\t-2\n\
             a\t乙\t4\n\
             b\t甲\t5\n\
             a\t甲\t4\n\
             a\t乙\t4\n\
             a\t丙\t-1\n",
        )
        .unwrap();
        let expected = vec![
            (
                "a".to_string(),
                Entry {
                    text: "乙".into(),
                    weight: 4,
                },
            ),
            (
                "a".to_string(),
                Entry {
                    text: "乙".into(),
                    weight: 4,
                },
            ),
            (
                "a".to_string(),
                Entry {
                    text: "甲".into(),
                    weight: 4,
                },
            ),
            (
                "a".to_string(),
                Entry {
                    text: "丙".into(),
                    weight: -1,
                },
            ),
            (
                "b".to_string(),
                Entry {
                    text: "甲".into(),
                    weight: 5,
                },
            ),
            (
                "b".to_string(),
                Entry {
                    text: "乙".into(),
                    weight: -2,
                },
            ),
        ];
        assert_eq!(table.prefix("", 100), expected);
        assert_eq!(
            table.exact("a").unwrap(),
            expected[..4]
                .iter()
                .map(|(_, e)| e.clone())
                .collect::<Vec<_>>()
        );
        table.finalize();
        assert_eq!(table.prefix("", 100), expected);
    }

    #[test]
    fn from_tsv_rejects_missing_column() {
        let err = Table::from_tsv("wqiy\t你\n").unwrap_err();
        assert_eq!(err, TsvError::MissingColumn { line: 1 });
    }

    #[test]
    fn from_tsv_rejects_invalid_weight() {
        let err = Table::from_tsv("wqiy\t你\t很多\n").unwrap_err();
        assert_eq!(
            err,
            TsvError::InvalidWeight {
                line: 1,
                value: "很多".into()
            }
        );
    }

    #[test]
    fn from_tsv_rejects_empty_code_or_text() {
        assert_eq!(
            Table::from_tsv("\t你\t1\n").unwrap_err(),
            TsvError::MissingColumn { line: 1 }
        );
        assert_eq!(
            Table::from_tsv("wqiy\t\t1\n").unwrap_err(),
            TsvError::MissingColumn { line: 1 }
        );
    }

    #[test]
    fn exact_returns_weight_sorted_entries() {
        let t = core_table();
        // kwwl 下两条：中华人民共和国(9989) 在前，中集集团(5) 在后。
        let entries = t.exact("kwwl").unwrap();
        assert_eq!(
            entries.iter().map(|e| e.text.as_str()).collect::<Vec<_>>(),
            vec!["中华人民共和国", "中集集团"]
        );
        // gggg 下 王(19704) 在前，龶(1) 在后。
        let entries = t.exact("gggg").unwrap();
        assert_eq!(
            entries.iter().map(|e| e.text.as_str()).collect::<Vec<_>>(),
            vec!["王", "龶"]
        );
        assert!(t.exact("zzzz").is_none());
    }

    #[test]
    fn prefix_returns_matches_in_code_order_with_limit() {
        let t = core_table();
        let all = t.prefix("wq", 100);
        assert_eq!(
            all.iter().map(|(c, _)| c.as_str()).collect::<Vec<_>>(),
            vec!["wqay", "wqiy", "wqje"]
        );
        assert_eq!(t.prefix("wq", 2).len(), 2);
        assert!(t.prefix("zz", 10).is_empty());
    }
}
