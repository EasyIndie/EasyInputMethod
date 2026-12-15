//! 内存表拼音后端（内置轻量兜底，零外部依赖）。

use std::collections::{HashMap, HashSet};
use std::error::Error;
use std::fmt;
use std::sync::Arc;

use crate::backend::{PinyinBackend, PinyinCandidate};
use crate::syllable::segment;

/// 解析拼音 TSV（`data/generated/pinyin-chars.tsv` / `pinyin-words.tsv`）时的错误。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TsvError {
    /// 行缺列（chars 表应 3 列、words 表应 3 列，且音节/文本非空）。
    MissingColumn { line: usize },
    /// weight 不是合法整数。
    InvalidWeight { line: usize, value: String },
    /// 音节/拼音字段含非 ASCII 小写字母。
    InvalidSyllable { line: usize, value: String },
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
            TsvError::InvalidSyllable { line, value } => {
                write!(f, "第 {line} 行拼音/音节非法：{value}")
            }
        }
    }
}

impl Error for TsvError {}

/// 基于内存表的轻量拼音兜底。
///
/// 数据来源：`data/generated/pinyin-chars.tsv`（`音节\t字\tweight`）与
/// `data/generated/pinyin-words.tsv`（`拼音(空格分隔)\t词\tweight`）。
#[derive(Debug, Default)]
pub struct TablePinyinBackend {
    name: &'static str,
    /// 音节 → [(字, weight)]，组内按权重降序。
    chars: HashMap<String, Vec<(char, i32)>>,
    /// 归一化拼音（空格分隔）→ [(词, weight)]。
    words: HashMap<String, Vec<(Arc<str>, i32)>>,
    /// Compact full spelling to canonical word key; sorted for binary lookup.
    full_spellings: Vec<(String, String)>,
    /// 首字母串（简拼键）→ [(词, weight)]。
    initials: HashMap<String, Vec<(Arc<str>, i32)>>,
    /// 去掉空格的整词拼音 → [(词, weight)]：多词分段拼接用（ADR-299）。
    composed_words: HashMap<String, Vec<(Arc<str>, i32)>>,
    /// 合法音节集合（字与词音节并集）。
    syllables: HashSet<String>,
    /// 反查：字 → 首选读音（TSV 每字首选读音行在前，见 generate.rs）。
    char_pinyin: HashMap<char, Arc<str>>,
    /// 反查：词 → 拼音（空格分隔）。
    word_pinyin: HashMap<Arc<str>, String>,
}

impl TablePinyinBackend {
    /// Whether packaged character/word data contains usable entries.
    pub fn has_character_data(&self) -> bool {
        !self.chars.is_empty()
    }
    pub fn has_word_data(&self) -> bool {
        !self.words.is_empty()
    }

    /// 用两份 TSV 构建后端；`name` 供诊断。
    pub fn from_tsv(
        chars_tsv: &str,
        words_tsv: &str,
        name: &'static str,
    ) -> Result<Self, TsvError> {
        let mut backend = TablePinyinBackend {
            name,
            ..TablePinyinBackend::default()
        };

        let mut readings: HashMap<&str, Arc<str>> = HashMap::new();
        for (idx, raw) in chars_tsv.lines().enumerate() {
            let line_no = idx + 1;
            let line = raw.trim_start_matches('\u{feff}').trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let mut fields = line.split('\t');
            let (Some(syllable), Some(ch_field), Some(weight_str), None) =
                (fields.next(), fields.next(), fields.next(), fields.next())
            else {
                return Err(TsvError::MissingColumn { line: line_no });
            };
            let syllable = syllable.trim();
            let ch_field = ch_field.trim();
            let weight_str = weight_str.trim();
            if syllable.is_empty() || ch_field.is_empty() || weight_str.is_empty() {
                return Err(TsvError::MissingColumn { line: line_no });
            }
            if !syllable.bytes().all(|b| b.is_ascii_lowercase()) {
                return Err(TsvError::InvalidSyllable {
                    line: line_no,
                    value: syllable.to_string(),
                });
            }
            let mut chs = ch_field.chars();
            let ch = match (chs.next(), chs.next()) {
                (Some(c), None) => c,
                _ => {
                    return Err(TsvError::InvalidSyllable {
                        line: line_no,
                        value: ch_field.to_string(),
                    })
                }
            };
            let weight = weight_str
                .parse::<i32>()
                .map_err(|_| TsvError::InvalidWeight {
                    line: line_no,
                    value: weight_str.to_string(),
                })?;

            // 先查后插：命中的音节不分配临时 String（ADR-255）。
            match backend.chars.get_mut(syllable) {
                Some(list) => list.push((ch, weight)),
                None => {
                    backend
                        .chars
                        .insert(syllable.to_string(), vec![(ch, weight)]);
                }
            }
            if !backend.syllables.contains(syllable) {
                backend.syllables.insert(syllable.to_string());
            }
            backend.char_pinyin.entry(ch).or_insert_with(|| {
                readings
                    .entry(syllable)
                    .or_insert_with(|| Arc::from(syllable))
                    .clone()
            });
        }

        for (idx, raw) in words_tsv.lines().enumerate() {
            let line_no = idx + 1;
            let line = raw.trim_start_matches('\u{feff}').trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let mut fields = line.split('\t');
            let (Some(pinyin), Some(word), Some(weight_str), None) =
                (fields.next(), fields.next(), fields.next(), fields.next())
            else {
                return Err(TsvError::MissingColumn { line: line_no });
            };
            let pinyin = pinyin.trim();
            let word = word.trim();
            let weight_str = weight_str.trim();
            if pinyin.is_empty() || word.is_empty() || weight_str.is_empty() {
                return Err(TsvError::MissingColumn { line: line_no });
            }
            // 一次扫描同时得到归一化拼音与简拼键，不建每行音节 Vec（ADR-255）。
            let mut pinyin_joined = String::new();
            let mut initials = String::new();
            let mut syllable_count = 0usize;
            for syllable in pinyin.split(' ') {
                if syllable.is_empty() {
                    continue;
                }
                if !syllable.bytes().all(|b| b.is_ascii_lowercase()) {
                    return Err(TsvError::InvalidSyllable {
                        line: line_no,
                        value: pinyin.to_string(),
                    });
                }
                if syllable_count > 0 {
                    pinyin_joined.push(' ');
                }
                pinyin_joined.push_str(syllable);
                if let Some(first) = syllable.chars().next() {
                    initials.push(first);
                }
                syllable_count += 1;
            }
            if syllable_count == 0 {
                return Err(TsvError::InvalidSyllable {
                    line: line_no,
                    value: pinyin.to_string(),
                });
            }
            let weight = weight_str
                .parse::<i32>()
                .map_err(|_| TsvError::InvalidWeight {
                    line: line_no,
                    value: weight_str.to_string(),
                })?;

            let word: Arc<str> = Arc::from(word);
            match backend.words.get_mut(&pinyin_joined) {
                Some(list) => list.push((word.clone(), weight)),
                None => {
                    backend
                        .words
                        .insert(pinyin_joined.clone(), vec![(word.clone(), weight)]);
                }
            }
            match backend.initials.get_mut(&initials) {
                Some(list) => list.push((word.clone(), weight)),
                None => {
                    backend
                        .initials
                        .insert(initials, vec![(word.clone(), weight)]);
                }
            }
            for syllable in pinyin_joined.split(' ') {
                if !backend.syllables.contains(syllable) {
                    backend.syllables.insert(syllable.to_string());
                }
            }
            backend.word_pinyin.entry(word).or_insert(pinyin_joined);
        }

        backend.finalize();
        Ok(backend)
    }

    fn finalize(&mut self) {
        // 拼接索引：同一拼接串可能对应多种音节切分（如 xian = xi+an / xian），逐条合并。
        for (key, list) in &self.words {
            let spelling = key.replace(' ', "");
            let entry = self.composed_words.entry(spelling).or_default();
            for (word, weight) in list {
                match entry.iter_mut().find(|(text, _)| text == word) {
                    Some(slot) => slot.1 = slot.1.max(*weight),
                    None => entry.push((Arc::clone(word), *weight)),
                }
            }
        }
        for list in self.composed_words.values_mut() {
            list.shrink_to_fit();
            list.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
        }
        self.full_spellings = self
            .words
            .keys()
            .map(|key| (key.replace(' ', ""), key.clone()))
            .collect();
        self.full_spellings.sort();
        for list in self.chars.values_mut() {
            list.shrink_to_fit();
            list.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
        }
        for list in self.words.values_mut() {
            list.shrink_to_fit();
            list.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
        }
        for list in self.initials.values_mut() {
            list.shrink_to_fit();
            list.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
        }
    }

    /// 合法音节数（诊断用）。
    /// 单次拼接允许的最大段数：段数越多越可能是猜的，宁可不出候选。
    const COMPOSE_SEGMENTS_LIMIT: usize = 8;

    /// 多词分段拼接：把输入切成「词表条目」或「单音节字」，拼成整串候选。
    ///
    /// 排序规则（依次比较）：**段数少** → 各段长度从左到右更长 → 权重和大。
    /// 单字权重（几十万）远高于整词权重，只按权重和会切出「中|过|人」；
    /// 「先长后短」等价于从左到右最长匹配，能把 `nihaoma` 切成「你好|吗」而不是「你|号码」。
    /// 不做语法/整句模型，也不引入任何外部数据（ADR-299）。
    fn compose(&self, input: &str) -> Option<(String, i32)> {
        struct Path {
            score: i32,
            lengths: Vec<u8>,
            texts: Vec<String>,
        }
        fn better(candidate: &Path, current: &Path) -> bool {
            if candidate.lengths.len() != current.lengths.len() {
                return candidate.lengths.len() < current.lengths.len();
            }
            for (left, right) in candidate.lengths.iter().zip(current.lengths.iter()) {
                if left != right {
                    return left > right;
                }
            }
            candidate.score > current.score
        }

        let n = input.len();
        if n == 0 || n > 64 {
            return None;
        }
        let mut best: Vec<Option<Path>> = (0..=n).map(|_| None).collect();
        best[0] = Some(Path {
            score: 0,
            lengths: Vec::new(),
            texts: Vec::new(),
        });
        for end in 1..=n {
            for start in 0..end {
                let (current_score, mut lengths, mut texts) = match best[start].as_ref() {
                    Some(current) if current.lengths.len() < Self::COMPOSE_SEGMENTS_LIMIT => (
                        current.score,
                        current.lengths.clone(),
                        current.texts.clone(),
                    ),
                    _ => continue,
                };
                let piece = &input[start..end];
                let word = self
                    .composed_words
                    .get(piece)
                    .and_then(|list| list.first())
                    .map(|(text, weight)| (text.to_string(), *weight));
                let single = if self.syllables.contains(piece) {
                    self.chars
                        .get(piece)
                        .and_then(|list| list.first())
                        .map(|(ch, weight)| (ch.to_string(), *weight))
                } else {
                    None
                };
                for (text, weight) in [word, single].into_iter().flatten() {
                    let candidate = Path {
                        score: current_score.saturating_add(weight),
                        lengths: {
                            lengths.push((end - start).min(u8::MAX as usize) as u8);
                            lengths.clone()
                        },
                        texts: {
                            texts.push(text);
                            texts.clone()
                        },
                    };
                    lengths.pop();
                    texts.pop();
                    let replace = match best[end].as_ref() {
                        None => true,
                        Some(existing) => better(&candidate, existing),
                    };
                    if replace {
                        best[end] = Some(candidate);
                    }
                }
            }
        }
        let path = best.into_iter().nth(n).flatten()?;
        Some((path.texts.concat(), path.score))
    }

    /// 分段候选数上限。
    const PARTIAL_LIMIT: usize = 24;

    /// 分段候选：`nihaoshijie` → 你好（覆盖 `nihao`）、你（覆盖 `ni`）…
    ///
    /// 先取能切分成音节的最长前缀（整串能切就用整串），再从长到短给出前 k 个音节对应的词，
    /// 最后给第一个音节的单字。长的在前——用户多半想一次选走尽量多的字。
    fn partials(&self, input: &str, out: &mut Vec<PinyinCandidate>) {
        if input.len() < 3 || input.contains('\'') {
            return;
        }
        let syllables = (1..=input.len())
            .rev()
            .map(|end| self.segment(&input[..end]))
            .find(|parts| !parts.is_empty())
            .unwrap_or_default();
        let covered: usize = syllables.iter().map(String::len).sum();
        // 只有一个音节且已是整串：没有「前半段」可言。
        if syllables.is_empty() || (syllables.len() == 1 && covered == input.len()) {
            return;
        }
        let mut found: Vec<PinyinCandidate> = Vec::new();
        for count in (1..=syllables.len()).rev() {
            let consumed: usize = syllables[..count].iter().map(String::len).sum();
            if consumed >= input.len() {
                continue; // 覆盖整串的是普通候选，前面已经给过。
            }
            let key = syllables[..count].join(" ");
            if let Some(words) = self.words.get(&key) {
                for (word, weight) in words.iter().take(4) {
                    found.push(
                        PinyinCandidate::new(word.to_string(), key.clone(), *weight, false)
                            .partial(consumed),
                    );
                }
            }
            if count == 1 {
                if let Some(chars) = self.chars.get(&syllables[0]) {
                    for (ch, weight) in chars.iter().take(9) {
                        found.push(
                            PinyinCandidate::new(ch.to_string(), key.clone(), *weight, false)
                                .partial(consumed),
                        );
                    }
                }
            }
        }
        found.truncate(Self::PARTIAL_LIMIT);
        // 与补全同理：把「长的在前」的次序写成递减的小权重，上层按权重重排时次序不变。
        let count = found.len();
        for (index, candidate) in found.iter_mut().enumerate() {
            candidate.weight = (count - index) as i32;
        }
        out.extend(found);
    }

    /// 补全候选数上限：补全是「猜下文」，只取权重最高的一小批。
    const COMPLETION_LIMIT: usize = 32;
    /// 单次补全最多扫描的词条数（`full_spellings` 有序，前缀区间连续）。
    const COMPLETION_SCAN_LIMIT: usize = 4096;

    /// 拼写前缀补全：`nih` → 你好、`zhongg` → 中国、`zhon` → 中。
    ///
    /// 只查词表与字表里已有的条目，不做拼接；一个字母太宽泛（简拼已覆盖），不补全。
    fn complete(&self, input: &str, max: usize, out: &mut Vec<PinyinCandidate>) {
        if input.len() < 2 || input.contains('\'') {
            return;
        }
        let limit = max.min(Self::COMPLETION_LIMIT);
        let mut found: Vec<PinyinCandidate> = Vec::new();
        let start = self
            .full_spellings
            .partition_point(|(spelling, _)| spelling.as_str() < input);
        for (spelling, canonical) in self.full_spellings[start..]
            .iter()
            .take(Self::COMPLETION_SCAN_LIMIT)
            .take_while(|(spelling, _)| spelling.starts_with(input))
        {
            if spelling.len() == input.len() {
                continue;
            }
            if let Some(words) = self.words.get(canonical) {
                // 每个拼写只取最常用的两个词，避免同音词刷屏。
                for (word, weight) in words.iter().take(2) {
                    found.push(
                        PinyinCandidate::new(word.to_string(), canonical.clone(), *weight, false)
                            .completion(),
                    );
                }
            }
        }
        // 单音节没打完（`zhon`）：补出以它开头的音节的首选字。整串已能切分时不补，避免 `ni` 混进 `nian` 的字。
        if self.segment(input).is_empty() {
            for syllable in self.syllables.iter().filter(|s| s.starts_with(input)) {
                if let Some((ch, weight)) = self.chars.get(syllable).and_then(|list| list.first()) {
                    found.push(
                        PinyinCandidate::new(ch.to_string(), syllable.clone(), *weight, false)
                            .completion(),
                    );
                }
            }
        }
        // 词在前、字在后：没打完时用户多半在打词；组内按权重。单字权重远高于词，混排会把词全挤掉。
        found.sort_by(|a, b| {
            (a.text.chars().count() == 1)
                .cmp(&(b.text.chars().count() == 1))
                .then(b.weight.cmp(&a.weight))
                .then(a.text.cmp(&b.text))
        });
        found.truncate(limit);
        // 上层（引擎、会话）都会按权重重排；把这里定好的次序写成递减的小权重，次序才保得住。
        // 补全恒排在已打完的候选之后，所以权重的绝对值不与它们比较。
        let count = found.len();
        for (index, candidate) in found.iter_mut().enumerate() {
            candidate.weight = (count - index) as i32;
        }
        out.extend(found);
    }

    pub fn syllable_count(&self) -> usize {
        self.syllables.len()
    }

    /// 字条目数（诊断用）。
    pub fn char_count(&self) -> usize {
        self.chars.values().map(Vec::len).sum()
    }

    /// 词条目数（诊断用）。
    pub fn word_count(&self) -> usize {
        self.words.values().map(Vec::len).sum()
    }
}

impl PinyinBackend for TablePinyinBackend {
    fn name(&self) -> &'static str {
        self.name
    }

    fn segment(&self, input: &str) -> Vec<String> {
        segment(input, &self.syllables)
    }

    fn convert(&self, input: &str, max: usize) -> Vec<PinyinCandidate> {
        if input.is_empty() || !input.bytes().all(|b| b.is_ascii_lowercase() || b == b'\'') {
            return Vec::new();
        }
        let mut out: Vec<PinyinCandidate> = Vec::new();

        // 1) 全拼：先整词，再单音节字。
        let syllables = self.segment(input);
        if !syllables.is_empty() {
            let key = syllables.join(" ");
            if let Some(words) = self.words.get(&key) {
                for (word, weight) in words {
                    out.push(PinyinCandidate::new(
                        word.to_string(),
                        key.clone(),
                        *weight,
                        false,
                    ));
                }
            }
            if !input.contains('\'') && syllables.len() > 1 && !self.words.contains_key(&key) {
                let start = self
                    .full_spellings
                    .partition_point(|(spelling, _)| spelling.as_str() < input);
                for (_, canonical) in self.full_spellings[start..]
                    .iter()
                    .take_while(|(spelling, _)| spelling == input)
                {
                    if let Some(words) = self.words.get(canonical) {
                        for (word, weight) in words {
                            out.push(PinyinCandidate::new(
                                word.to_string(),
                                canonical.clone(),
                                *weight,
                                false,
                            ));
                        }
                    }
                }
            }
            // 整串不是词表条目时，用词表做多词分段拼接（`wo|ai|ni` → 我爱你，ADR-299）。
            // 只在没有整词候选时介入，避免拼接结果抢掉精确词条。
            if out.is_empty() && !input.contains('\'') && syllables.len() > 1 {
                if let Some((text, weight)) = self.compose(input) {
                    out.push(PinyinCandidate::new(text, input.to_string(), weight, false));
                }
            }
            if syllables.len() == 1 {
                if let Some(chars) = self.chars.get(&syllables[0]) {
                    for (ch, weight) in chars {
                        out.push(PinyinCandidate::new(
                            ch.to_string(),
                            syllables[0].clone(),
                            *weight,
                            false,
                        ));
                    }
                }
            }
        }

        // 2) 简拼：首字母串匹配词。
        if let Some(words) = self.initials.get(input) {
            for (word, weight) in words {
                out.push(PinyinCandidate::new(
                    word.to_string(),
                    input.to_string(),
                    *weight,
                    true,
                ));
            }
        }

        // 3) 分段：长拼音给出只覆盖前几个音节的词与字，选了前半段再接着选后半段（ADR-330）。
        self.partials(input, &mut out);

        // 4) 补全：拼音没打完时，给出拼写以当前输入开头的词与字（ADR-326）。
        self.complete(input, max, &mut out);

        // 去重（同 text 保留权重高者，全拼优先于简拼），再按权重降序截断；补全永远排在已打完的候选之后。
        out.sort_by(|a, b| {
            a.class()
                .cmp(&b.class())
                .then(a.is_initial.cmp(&b.is_initial))
                .then(b.weight.cmp(&a.weight))
                .then(a.text.cmp(&b.text))
        });
        let mut seen = HashSet::new();
        out.retain(|c| seen.insert(c.text.clone()));
        out.truncate(max);
        out
    }

    fn reverse_lookup(&self, text: &str) -> Option<String> {
        let mut chars = text.chars();
        let first = chars.next()?;
        if chars.next().is_none() {
            self.char_pinyin
                .get(&first)
                .map(|pinyin| pinyin.to_string())
        } else {
            self.word_pinyin.get(text).cloned()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 迷你样本表（与 `data/generated/pinyin-*.tsv` 同构）。
    fn sample() -> TablePinyinBackend {
        let chars = "# 音节\t字\tweight\n\
                     wo\t我\t100\n\
                     ni\t你\t90\n\
                     hao\t好\t80\n\
                     zhong\t中\t70\n\
                     wen\t文\t60\n\
                     guo\t国\t50\n\
                     ren\t人\t40\n\
                     ai\t爱\t30\n\
                     ma\t吗\t20\n";
        let words = "# 拼音\t词\tweight\n\
                     ni hao\t你好\t200\n\
                     shi jie\t世界\t180\n\
                     zhong wen\t中文\t160\n\
                     ren min\t人民\t150\n\
                     wo men\t我们\t140\n\
                     zhong guo\t中国\t130\n\
                     hao ma\t号码\t900\n";
        TablePinyinBackend::from_tsv(chars, words, "test").unwrap()
    }

    #[test]
    fn from_tsv_rejects_bad_lines() {
        assert!(matches!(
            TablePinyinBackend::from_tsv("wo\t我\n", "", "t"),
            Err(TsvError::MissingColumn { line: 1 })
        ));
        assert!(matches!(
            TablePinyinBackend::from_tsv("wo\t我\t很多\n", "", "t"),
            Err(TsvError::InvalidWeight { line: 1, .. })
        ));
        assert!(matches!(
            TablePinyinBackend::from_tsv("Wǒ\t我\t1\n", "", "t"),
            Err(TsvError::InvalidSyllable { line: 1, .. })
        ));
        assert!(matches!(
            TablePinyinBackend::from_tsv("", "ni hao\t你好\t很多\n", "t"),
            Err(TsvError::InvalidWeight { line: 1, .. })
        ));
    }

    #[test]
    fn explicit_syllable_boundaries_do_not_merge_or_accept_empty_parts() {
        let b = TablePinyinBackend::from_tsv(
            "xi\t西\t10\nan\t安\t10\nxian\t先\t20\n",
            "xi an\t西安\t30\n",
            "boundary",
        )
        .unwrap();
        assert_eq!(b.segment("xi'an"), vec!["xi", "an"]);
        assert_eq!(b.convert("xi'an", 9)[0].text, "西安");
        assert_eq!(b.convert("xian", 9)[0].text, "先");
        assert_eq!(b.convert("xi'an", 9)[0].pinyin, "xi an");
        for invalid in ["'xian", "xi'", "xi''an", "xi'aq", "xi’an", "xi an", "XI'an"] {
            assert!(b.convert(invalid, 9).is_empty(), "{invalid}");
        }
    }

    #[test]
    fn full_word_lookup_recovers_from_a_different_greedy_segmentation() {
        let b = TablePinyinBackend::from_tsv(
            "reng\t扔\t1\nong\t翁\t1\nren\t人\t2\ngong\t工\t2\nzhi\t智\t2\nneng\t能\t2\n",
            "ren gong zhi neng\t人工智能\t10\n",
            "whole-word",
        )
        .unwrap();
        assert_eq!(b.segment("rengongzhineng"), ["reng", "ong", "zhi", "neng"]);
        for input in ["rengongzhineng", "ren'gong'zhi'neng"] {
            let candidates = b.convert(input, 9);
            assert_eq!(candidates[0].text, "人工智能");
            assert_eq!(candidates[0].pinyin, "ren gong zhi neng");
        }
        assert!(b.convert("reng'ong'zhi'neng", 9).is_empty());
        // 没打完的整词现在给出补全（ADR-326），但必须带补全标记、不冒充精确命中。
        let unfinished = b.convert("rengongzhinen", 9);
        assert!(unfinished[0].is_completion && unfinished[0].text == "人工智能");
        assert!(unfinished.iter().all(|c| c.is_completion || c.consumed > 0));
    }

    #[test]
    fn segment_uses_collected_syllable_set() {
        let b = sample();
        assert_eq!(b.segment("nihao"), vec!["ni", "hao"]);
        assert!(b.segment("xyz").is_empty());
    }

    #[test]
    fn convert_full_pinyin_single_and_word() {
        let b = sample();
        // wo → 我
        let c = b.convert("wo", 9);
        assert_eq!(c.first().unwrap().text, "我");
        assert!(!c.first().unwrap().is_initial);
        // nihao → 你好（整词优先）
        let c = b.convert("nihao", 9);
        assert_eq!(c.first().unwrap().text, "你好");
    }

    #[test]
    fn convert_initial_letters() {
        let b = sample();
        let c = b.convert("nh", 9);
        assert_eq!(c.first().unwrap().text, "你好");
        assert!(c.first().unwrap().is_initial);
    }

    #[test]
    fn full_spelling_exact_precedes_initial_abbreviation() {
        // ADR-409：`ce` 是完整音节（侧），也是「从而」的简拼；完整拼音在前，哪怕权重更低。
        let b =
            TablePinyinBackend::from_tsv("ce\t侧\t30\n", "cong er\t从而\t90\n", "initial-vs-full")
                .unwrap();
        let candidates = b.convert("ce", 9);
        assert_eq!(candidates[0].text, "侧");
        assert!(!candidates[0].is_initial);
        assert!(candidates.iter().any(|c| c.text == "从而" && c.is_initial));
    }

    #[test]
    fn unfinished_spelling_completes_words_then_characters_after_exact_matches() {
        let backend = TablePinyinBackend::from_tsv(
            "ni\t你\t900\nnian\t年\t800\nhao\t好\t700\nzhong\t中\t950\nguo\t国\t600\n",
            "ni hao\t你好\t50\nni men\t你们\t40\nzhong guo\t中国\t60\nnian qing\t年轻\t30\n",
            "completion",
        )
        .unwrap();
        // 分段候选（ADR-330）另有测试，这里只看覆盖整串的候选。
        let texts = |input: &str| -> Vec<(String, bool)> {
            backend
                .convert(input, 9)
                .into_iter()
                .filter(|c| c.consumed == 0)
                .map(|c| (c.text, c.is_completion))
                .collect()
        };
        // 音节没打完：以前是空的。
        assert_eq!(texts("nih"), [("你好".to_string(), true)]);
        assert_eq!(texts("zhongg"), [("中国".to_string(), true)]);
        // 单音节没打完：词在前、字在后。
        assert_eq!(
            texts("zhon"),
            [("中国".to_string(), true), ("中".to_string(), true)]
        );
        // 已打完的候选恒在补全之前；能切分时不补别的音节的单字（年）。
        assert_eq!(
            texts("ni"),
            [
                ("你".to_string(), false),
                ("你好".to_string(), true),
                ("你们".to_string(), true),
                ("年轻".to_string(), true),
            ]
        );
        // 补全排在分段候选之前：`nih` 的首选是「你好」而不是只覆盖 `ni` 的「你」。
        assert_eq!(backend.convert("nih", 9)[0].text, "你好");
        // 一个字母、带分隔符、无匹配：都不补全。
        assert!(backend.convert("n", 9).iter().all(|c| !c.is_completion));
        assert!(backend.convert("ni'h", 9).is_empty());
        assert!(texts("nix").is_empty());
        // 补全的 pinyin 字段是完整读音，学习与反查用得上。
        assert_eq!(backend.convert("nih", 9)[0].pinyin, "ni hao");
    }

    #[test]
    fn long_input_offers_partial_candidates_longest_first() {
        let backend = TablePinyinBackend::from_tsv(
            "ni\t你\t900\nni\t呢\t800\nhao\t好\t700\nshi\t是\t950\njie\t界\t600\n",
            "ni hao\t你好\t50\nshi jie\t世界\t60\n",
            "partial",
        )
        .unwrap();
        let view = |input: &str| -> Vec<(String, usize)> {
            backend
                .convert(input, 9)
                .into_iter()
                .map(|c| (c.text, c.consumed))
                .collect()
        };
        // 整句拼接在前；然后是覆盖 `nihao` 的词、覆盖 `ni` 的字。
        assert_eq!(
            view("nihaoshijie"),
            [
                ("你好世界".to_string(), 0),
                ("你好".to_string(), 5),
                ("你".to_string(), 2),
                ("呢".to_string(), 2),
            ]
        );
        // 末尾半个音节：整句拼不出来，仍能先选走前半段。
        assert_eq!(view("nihaosh")[0], ("你好".to_string(), 5));
        // 单音节、带分隔符：没有分段候选。
        assert!(view("ni").iter().all(|(_, consumed)| *consumed == 0));
        assert!(view("ni'hao").iter().all(|(_, consumed)| *consumed == 0));
    }

    #[test]
    fn convert_non_ascii_yields_empty() {
        let b = sample();
        assert!(b.convert("你", 9).is_empty());
        assert!(b.convert("", 9).is_empty());
        assert!(b.convert("NI", 9).is_empty());
    }

    #[test]
    fn convert_composes_multiple_words() {
        // 整串不在词表时按词/字拼接（ADR-299）：wo|ai|ni → 我爱你
        let b = sample();
        let c = b.convert("woaini", 9);
        assert_eq!(c.first().unwrap().text, "我爱你");
        // 中国|人 比 中|国|人 段数少，优先
        let c = b.convert("zhongguoren", 9);
        assert_eq!(c.first().unwrap().text, "中国人");
    }

    #[test]
    fn convert_prefers_left_longest_segment_on_ties() {
        // 你好|吗 与 你|号码 同为两段；「号码」权重更高也不能胜出（先长后短）
        let b = sample();
        let c = b.convert("nihaoma", 9);
        assert_eq!(c.first().unwrap().text, "你好吗");
    }

    #[test]
    fn convert_keeps_exact_word_over_composition() {
        let b = sample();
        let c = b.convert("nihao", 9);
        assert_eq!(c.first().unwrap().text, "你好");
    }

    #[test]
    fn convert_does_not_compose_gibberish() {
        let b = sample();
        assert!(b.convert("asdfghjk", 9).is_empty());
    }

    #[test]
    fn convert_composition_respects_segment_limit() {
        // 9 个单音节段超过上限（8），宁可不出候选
        let b = sample();
        // 整句不出；但仍可分段选（ADR-330），所以只断言没有覆盖整串的候选。
        assert!(b.convert(&"ni".repeat(9), 9).iter().all(|c| c.consumed > 0));
    }

    #[test]
    fn convert_overlong_and_zero_max() {
        let b = sample();
        // 超长非法输入 → 空，不 panic。
        assert!(b.convert(&"z".repeat(100), 9).is_empty());
        // max=0 → 截断为空。
        assert!(b.convert("wo", 0).is_empty());
    }

    #[test]
    fn reverse_index_shares_readings_and_preserves_first_pronunciation() {
        let backend = TablePinyinBackend::from_tsv(
            "zhong\t中\t100\nzhong\t钟\t80\nchong\t中\t70\n",
            "",
            "test",
        )
        .unwrap();
        assert!(Arc::ptr_eq(
            &backend.char_pinyin[&'中'],
            &backend.char_pinyin[&'钟']
        ));
        assert_eq!(backend.reverse_lookup("中").as_deref(), Some("zhong"));
        let words = TablePinyinBackend::from_tsv("", "ni hao\t你好\t100\n", "test").unwrap();
        let full = &words.words["ni hao"][0].0;
        assert!(Arc::ptr_eq(full, &words.initials["nh"][0].0));
        assert!(Arc::ptr_eq(full, words.word_pinyin.keys().next().unwrap()));
        assert_eq!(words.convert("nh", 1)[0].text, "你好");
    }

    #[test]
    fn adversarial_corpus_is_handled_without_panicking() {
        let long_number = "9".repeat(1000);
        let cases: Vec<String> = vec![
            String::new(),
            "\n\n".into(),
            "# only comment\n".into(),
            "\u{feff}ni\t你\t1\n".into(),
            "ni\t你\t1\r\n".into(),
            "ni\t你\n".into(),
            "NI\t你\t1\n".into(),
            "ni\t你你\t1\n".into(),
            format!("ni\t你\t{long_number}\n"),
            "ni\t你\tx\n".into(),
            "ni hao\t你好\t1\n".into(),
            "ni  hao\t你好\t1\n".into(),
            "ni\thao\t1\n".into(),
            "ni\t你\t1\nni hao\t你好\t2\n".into(),
            "a".repeat(100_000),
        ];
        for case in cases {
            // 同一份输入同时充当字表与词表。
            let _ = TablePinyinBackend::from_tsv(&case, &case, "corpus");
        }
    }

    #[test]
    fn reverse_lookup_char_and_word() {
        let b = sample();
        assert_eq!(b.reverse_lookup("我").as_deref(), Some("wo"));
        assert_eq!(b.reverse_lookup("你好").as_deref(), Some("ni hao"));
        assert_eq!(b.reverse_lookup("未知"), None);
    }

    #[test]
    fn reverse_lookup_prefers_first_listed_reading() {
        // 反查约定：每个字的首选读音（D5 首条）行排在前面。
        let chars = "# 音节\t字\tweight\n\
                     xing\t行\t22128\n\
                     hang\t行\t22128\n\
                     heng\t行\t22128\n\
                     de\t的\t318825\n\
                     di\t的\t318825\n\
                     ni\t你\t234587\n";
        let b = TablePinyinBackend::from_tsv(chars, "", "t").unwrap();
        assert_eq!(b.reverse_lookup("你").as_deref(), Some("ni"));
        assert_eq!(b.reverse_lookup("的").as_deref(), Some("de"));
        assert_eq!(b.reverse_lookup("行").as_deref(), Some("xing"));
    }
}
