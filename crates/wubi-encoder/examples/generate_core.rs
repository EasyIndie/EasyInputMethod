//! T-M1-09：生成**内置核心码表**（单字全量 + 精选高频词组）。
//!
//! 体积预算（`docs/技术方案.md` §7.2）：内置核心 ≤ 0.8 MB。
//! 裁剪规则（见文件头注释，也写入报告）：
//!   - 单字：`wubi86-single.tsv` **全量保留**（约 313 KB）；
//!   - 词组：按 jieba 真实词频（ADR-013）**全局降序**，取前
//!     [`CORE_PHRASE_LIMIT`] 条，加 D15 训练词及 D16 自编组合词；
//!     新组合由现有编码器生成，权重 1，不改变已有词频（等权按 code、text 升序）。
//!
//! 输入：
//!   - 单字码表：`data/generated/wubi86-single.tsv`（T-M1-05，`code\t字\tweight`）；
//!   - 词组码表：`data/generated/wubi86-phrases.tsv`（T-M1-06b，`code\t词组\tweight`）。
//!
//! 简码（ADR-304）：一级 25 条来自 `data/sources/wubi86-level1-codes.tsv`（D17），
//! 二级 598 条来自 `data/sources/wubi86-level2-codes.tsv`（D17-bis，报告 237/238），
//! 三级 3,362 条来自 `data/sources/wubi86-level3-codes.tsv`（D17-ter），
//! 都以"码 = 简码、字 = 字、权重 = 字在全码表里的权重"追加成码表行，使简码输入成为**精确命中**。
//! 不改 `auto_commit`（仍要求 4 码），简码必须空格或数字确认。
//!
//! 输出：
//!   - `data/generated/wubi86-core.tsv`（单字 + 精选词组，`code\ttext\tweight`）；
//!   - `data/generated/wubi86-core-report.txt`（实测体积 + 裁剪规则 + 验收样本）。
//!
//! 用法（仓库根目录）：
//!   cargo run -p wubi-encoder --example generate_core
//! 可选位置参数覆盖路径与裁剪规模：
//!   `... -- <单字> <词组> <输出> <报告> [词组上限|0=全量] [字节预算|0=不限]`。
//! 默认输出内置核心；`0` 上限用于生成可选扩展包（U2-3，`wubi86-extended.tsv`）。

use std::error::Error;
use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};

/// 内置核心码表的词组上限条数（`docs/技术方案.md` §7.2 的「20k 基础词组加训练词」）。
const CORE_PHRASE_LIMIT: usize = 20_000;

/// 内置核心体积预算（0.8 MB，按 1000 进制保守取值）。
const BUDGET_BYTES: usize = 800_000;

/// 内置核心必须包含的验收样本词组（码写死，见 T-M1-06b / 技术方案 §6.2）。
const REQUIRED_PHRASES: &[(&str, &str)] = &[
    ("输入法", "ltif"),
    ("世界", "anlw"),
    ("人民", "wwna"),
    ("中文", "khyy"),
    ("计算机", "ytsm"),
    ("经济学", "xiip"),
    ("图书馆", "lnqn"),
    ("中华人民共和国", "kwwl"),
];

/// 一级简码键位表（D17，项目自建清单）。
const LEVEL1_PATH: &str = "data/sources/wubi86-level1-codes.tsv";

/// 二级简码表（D17-bis，项目自建清单；报告 237/238）。
const LEVEL2_PATH: &str = "data/sources/wubi86-level2-codes.tsv";

/// 三级简码表（D17-ter，由 D9 三字母条目筛选；ADR-345）。
const LEVEL3_PATH: &str = "data/sources/wubi86-level3-codes.tsv";

/// GB2312-1980 一/二级汉字参考列表（公开标准，参考非数据源；ADR-401）。
const GB2312_LEVEL1_PATH: &str = "data/generated/gb2312-level1.txt";
const GB2312_LEVEL2_PATH: &str = "data/generated/gb2312-level2.txt";

/// 码表勘误表（D26，ADR-384）：`char\terroneous\tcorrected\tfamily\tstatus\tevidence`，
/// 只有 `status = active` 的行生效。勘误必须**同时**作用于本表与 B0 教学数据，
/// 否则会破坏「学 = 用」不变量（`test-learning-consistency.py`）。
const ERRATA_PATH: &str = "data/learning/wubi86-code-errata.tsv";

/// 内置核心必须包含的验收样本单字（码写死）。
const REQUIRED_SINGLES: &[(&str, &str)] = &[("你", "wqiy")];

/// 因词频过低被排除出内置核心的样本（存在于全量词组表，属可选包 1）。
const BELOW_CUTOFF_SAMPLES: &[(&str, &str)] = &[];

#[derive(Clone)]
struct Row {
    code: String,
    text: String,
    weight: u32,
}

fn main() -> Result<(), Box<dyn Error>> {
    let root = workspace_root();
    let mut args = std::env::args_os().skip(1);
    let single_path = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("data/generated/wubi86-single.tsv"));
    let phrases_path = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("data/generated/wubi86-phrases.tsv"));
    let core_path = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("data/generated/wubi86-core.tsv"));
    let report_path = args
        .next()
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join("data/generated/wubi86-core-report.txt"));
    let phrase_limit = args
        .next()
        .map(|value| value.to_string_lossy().parse::<usize>())
        .transpose()
        .map_err(|e| format!("词组上限必须是整数：{e}"))?
        .unwrap_or(CORE_PHRASE_LIMIT);
    let budget_bytes = args
        .next()
        .map(|value| value.to_string_lossy().parse::<usize>())
        .transpose()
        .map_err(|e| format!("字节预算必须是整数：{e}"))?
        .unwrap_or(BUDGET_BYTES);

    let single_text = fs::read_to_string(&single_path)
        .map_err(|e| format!("读取单字码表失败（{}）：{e}", single_path.display()))?;
    let phrases_text = fs::read_to_string(&phrases_path)
        .map_err(|e| format!("读取词组码表失败（{}）：{e}", phrases_path.display()))?;

    let mut singles = parse_rows(&single_text, "单字码表")?;
    let errata_applied = apply_errata(&mut singles, &fs::read_to_string(root.join(ERRATA_PATH))?);
    // ADR-401：单字权重 = jieba 词频；jieba 无词条（生成器给 1）的单字按 GB2312 归属定兜底权重，
    // 让“兜底”与“真实词频”在数值上可区分（jieba 的最小词频是 2）。
    let gb2312: std::collections::HashSet<char> = [
        fs::read_to_string(root.join(GB2312_LEVEL1_PATH))?,
        fs::read_to_string(root.join(GB2312_LEVEL2_PATH))?,
    ]
    .iter()
    .flat_map(|text| text.chars().filter(|c| !c.is_whitespace() && *c != '#'))
    .collect();
    let priors_applied = apply_substitute_priors(&mut singles, &gb2312);
    let mut phrases = parse_rows(&phrases_text, "词组码表")?;
    if singles.is_empty() {
        return Err("单字码表为空".into());
    }
    let level1 = parse_level1(&fs::read_to_string(root.join(LEVEL1_PATH))?, &singles)?;
    let level2 = parse_level2(&fs::read_to_string(root.join(LEVEL2_PATH))?, &singles)?;
    let level3 = parse_level3(&fs::read_to_string(root.join(LEVEL3_PATH))?, &singles)?;

    let domain = fs::read_to_string(root.join("data/domain-vocabulary.tsv"))?;
    let mut selected = supplement_phrases(&mut phrases, &singles, &domain)?;
    let coverage = fs::read_to_string(root.join("data/input-quality.tsv"))?;
    selected.extend(
        coverage
            .lines()
            .filter(|line| !line.starts_with('#'))
            .filter_map(|line| {
                let fields: Vec<_> = line.split('\t').collect();
                (fields.len() == 3 && fields[1] == "train").then(|| fields[2].to_string())
            }),
    );
    let mut reserved = std::collections::BTreeSet::new();
    if phrase_limit == CORE_PHRASE_LIMIT {
        for file in ["pinyin-chars.tsv", "pinyin-core.tsv"] {
            let input = fs::read_to_string(root.join("data/generated").join(file))?;
            reserved.extend(input.lines().filter_map(|line| {
                let (reading, _) = line.split_once('\t')?;
                let code = reading.replace(' ', "");
                (3..=4).contains(&code.len()).then_some(code)
            }));
        }
    }
    let kept_phrases = top_phrases(&phrases, phrase_limit, &selected, &singles, &reserved);
    verify_required(&singles, &kept_phrases)?;

    println!("→ 生僻字兜底权重改写：{priors_applied} 条（ADR-401）");
    let core_tsv = render_core(
        &singles,
        &kept_phrases,
        &level1,
        &level2,
        &level3,
        phrase_limit,
    );
    let core_bytes = core_tsv.len();
    if budget_bytes > 0 && core_bytes > budget_bytes {
        return Err(
            format!("内置核心超出体积预算：{core_bytes} 字节 > {budget_bytes} 字节").into(),
        );
    }
    write_file(&core_path, &core_tsv)?;

    let report = render_report(
        &root,
        &single_path,
        &phrases_path,
        &core_path,
        &singles,
        &phrases,
        &kept_phrases,
        errata_applied,
        core_bytes,
        phrase_limit,
        budget_bytes,
    );
    write_file(&report_path, &report)?;

    print!("{report}");
    let label = if phrase_limit == 0 {
        "扩展"
    } else {
        "内置核心"
    };
    println!("\n→ {label}码表已写入 {}", core_path.display());
    println!("→ 报告已写入 {}", report_path.display());
    Ok(())
}

/// ADR-401：给 jieba 无词条（`weight == 1`）的单字打兜底权重——GB2312 内 1、集外 0。
///
/// jieba `dict.txt` 的最小词频是 2，所以 0/1 不可能与真实词频混淆；`tools/check-weights.py` 会核对这条不变量。
/// 返回被改写的条数（供生成报告）。
fn apply_substitute_priors(rows: &mut [Row], gb2312: &std::collections::HashSet<char>) -> usize {
    let mut changed = 0;
    for row in rows.iter_mut() {
        if row.weight != 1 {
            continue;
        }
        let mut chars = row.text.chars();
        let (Some(ch), None) = (chars.next(), chars.next()) else {
            continue;
        };
        let prior = if gb2312.contains(&ch) { 1 } else { 0 };
        if prior != row.weight {
            row.weight = prior;
            changed += 1;
        }
    }
    changed
}

/// 解析 `code\ttext\tweight`，忽略注释与空行。
fn parse_rows(input: &str, label: &str) -> Result<Vec<Row>, Box<dyn Error>> {
    let mut rows = Vec::new();
    for (idx, raw) in input.lines().enumerate() {
        let lineno = idx + 1;
        let line = raw.trim_start_matches('\u{feff}').trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut fields = line.split('\t');
        let code = fields.next().unwrap_or_default().trim();
        let text = fields.next().unwrap_or_default().trim();
        let weight_field = fields.next().unwrap_or_default().trim();
        if code.is_empty() || text.is_empty() || weight_field.is_empty() {
            return Err(format!("{label} 第 {lineno} 行缺列：{line}").into());
        }
        let weight = weight_field
            .parse::<u32>()
            .map_err(|e| format!("{label} 第 {lineno} 行权重非法：{weight_field}（{e}）"))?;
        rows.push(Row {
            code: code.to_string(),
            text: text.to_string(),
            weight,
        });
    }
    Ok(rows)
}

/// 解析一级简码表并把每条转成码表行：`code` = 键位、`text` = 字、
/// `weight` = 该字在全码表里的最大权重（简码组内只有它自己，权重只为保持刻度一致）。
/// 应用 D26 码表勘误（ADR-384）：把 `erroneous` 改成 `corrected`，返回生效条数。
///
/// 只认 `status = active` 的行；`pending` 表示证据成立但下游未同步，这里**不**应用，
/// 由人工在两层同时切换（本函数负责引擎侧，`build_b0.py --code-errata` 负责教学侧）。
fn apply_errata(rows: &mut [Row], input: &str) -> usize {
    let mut applied = 0;
    for raw in input.lines() {
        let line = raw.trim_start_matches('\u{feff}').trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let fields: Vec<&str> = line.split('\t').collect();
        if fields.len() < 5 || fields[4] != "active" {
            continue;
        }
        let (char, wrong, right) = (fields[0], fields[1], fields[2]);
        for row in rows.iter_mut() {
            if row.text == char && row.code == wrong {
                row.code = right.to_string();
                applied += 1;
            }
        }
    }
    applied
}

fn parse_level1(input: &str, singles: &[Row]) -> Result<Vec<Row>, Box<dyn Error>> {
    let mut weights: std::collections::HashMap<&str, u32> = std::collections::HashMap::new();
    for row in singles {
        let entry = weights.entry(row.text.as_str()).or_insert(0);
        *entry = (*entry).max(row.weight);
    }
    let mut rows: Vec<Row> = Vec::new();
    let mut seen_key = std::collections::BTreeSet::new();
    for (idx, raw) in input.lines().enumerate() {
        let line = raw.trim_start_matches('\u{feff}').trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut fields = line.split('\t');
        let key = fields.next().unwrap_or_default().trim();
        let text = fields.next().unwrap_or_default().trim();
        if key.is_empty() || text.is_empty() || fields.next().is_some() {
            return Err(format!("一级简码表第 {} 行格式非法：{line}", idx + 1).into());
        }
        if key.chars().count() != 1 || text.chars().count() != 1 {
            return Err(format!("一级简码必须是单键单字：{line}").into());
        }
        if !seen_key.insert(key.to_string()) {
            return Err(format!("一级简码键位重复：{key}").into());
        }
        let weight = *weights
            .get(text)
            .ok_or_else(|| format!("一级简码的字不在全码表里：{text}"))?;
        rows.push(Row {
            code: key.to_string(),
            text: text.to_string(),
            weight,
        });
    }
    if rows.len() != 25 {
        return Err(format!("一级简码必须是 25 条，实际 {} 条", rows.len()).into());
    }
    Ok(rows)
}

/// 解析二级简码表（D17-bis）并转成码表行：`code` = 两码、`text` = 字、
/// `weight` = 该字在全码表里的最大权重（与一级简码同一口径）。
fn parse_level2(input: &str, singles: &[Row]) -> Result<Vec<Row>, Box<dyn Error>> {
    let mut weights: std::collections::HashMap<&str, u32> = std::collections::HashMap::new();
    for row in singles {
        let entry = weights.entry(row.text.as_str()).or_insert(0);
        *entry = (*entry).max(row.weight);
    }
    let mut rows: Vec<Row> = Vec::new();
    let mut seen_code = std::collections::BTreeSet::new();
    let mut seen_text = std::collections::BTreeSet::new();
    for (idx, raw) in input.lines().enumerate() {
        let line = raw.trim_start_matches('\u{feff}').trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut fields = line.split('\t');
        let code = fields.next().unwrap_or_default().trim();
        let text = fields.next().unwrap_or_default().trim();
        if code.is_empty() || text.is_empty() || fields.next().is_some() {
            return Err(format!("二级简码表第 {} 行格式非法：{line}", idx + 1).into());
        }
        if code.chars().count() != 2 || text.chars().count() != 1 {
            return Err(format!("二级简码必须是两码单字：{line}").into());
        }
        if !seen_code.insert(code.to_string()) {
            return Err(format!("二级简码码位重复：{code}").into());
        }
        if !seen_text.insert(text.to_string()) {
            return Err(format!("二级简码的字重复：{text}").into());
        }
        let weight = *weights
            .get(text)
            .ok_or_else(|| format!("二级简码的字不在全码表里：{text}"))?;
        rows.push(Row {
            code: code.to_string(),
            text: text.to_string(),
            weight,
        });
    }
    if rows.len() != 598 {
        return Err(format!("二级简码必须是 598 条，实际 {} 条", rows.len()).into());
    }
    Ok(rows)
}

/// 解析三级简码表（D17-ter）：`code` = 三码、`text` = 字、`weight` = 该字在全码表里的最大权重。
fn parse_level3(input: &str, singles: &[Row]) -> Result<Vec<Row>, Box<dyn Error>> {
    let mut weights: std::collections::HashMap<&str, u32> = std::collections::HashMap::new();
    for row in singles {
        let entry = weights.entry(row.text.as_str()).or_insert(0);
        *entry = (*entry).max(row.weight);
    }
    let mut rows: Vec<Row> = Vec::new();
    let mut seen_code = std::collections::BTreeSet::new();
    let mut seen_text = std::collections::BTreeSet::new();
    for (idx, raw) in input.lines().enumerate() {
        let line = raw.trim_start_matches('\u{feff}').trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let mut fields = line.split('\t');
        let code = fields.next().unwrap_or_default().trim();
        let text = fields.next().unwrap_or_default().trim();
        if code.is_empty() || text.is_empty() || fields.next().is_some() {
            return Err(format!("三级简码表第 {} 行格式非法：{line}", idx + 1).into());
        }
        if code.chars().count() != 3 || text.chars().count() != 1 {
            return Err(format!("三级简码必须是三码单字：{line}").into());
        }
        if !seen_code.insert(code.to_string()) {
            return Err(format!("三级简码码位重复：{code}").into());
        }
        if !seen_text.insert(text.to_string()) {
            return Err(format!("三级简码的字重复：{text}").into());
        }
        let weight = *weights
            .get(text)
            .ok_or_else(|| format!("三级简码的字不在全码表里：{text}"))?;
        rows.push(Row {
            code: code.to_string(),
            text: text.to_string(),
            weight,
        });
    }
    if rows.len() != 3_362 {
        return Err(format!("三级简码必须是 3,362 条，实际 {} 条", rows.len()).into());
    }
    Ok(rows)
}

/// 全局按词频降序取前 `limit` 条（等权按 code、text 升序，可复现）。
fn top_phrases(
    phrases: &[Row],
    limit: usize,
    selected: &std::collections::BTreeSet<String>,
    singles: &[Row],
    reserved: &std::collections::BTreeSet<String>,
) -> Vec<Row> {
    let mut sorted: Vec<&Row> = phrases.iter().collect();
    sorted.sort_by(|a, b| {
        b.weight
            .cmp(&a.weight)
            .then(a.code.cmp(&b.code))
            .then(a.text.cmp(&b.text))
    });
    let mut left = std::collections::BTreeSet::new();
    let mut right = std::collections::BTreeSet::new();
    for word in selected {
        for (a, b) in word.chars().zip(word.chars().skip(1)) {
            left.insert(a);
            right.insert(b);
        }
    }
    let occupied: std::collections::BTreeSet<_> = singles
        .iter()
        .map(|r| r.code.as_str())
        .chain(reserved.iter().map(String::as_str))
        .chain(
            sorted
                .iter()
                .enumerate()
                .filter(|(i, row)| *i < limit || selected.contains(&row.text))
                .map(|(_, row)| row.code.as_str()),
        )
        .collect();
    let mut remaining = 4800;
    sorted
        .into_iter()
        .enumerate()
        .filter(|(index, row)| {
            if limit == 0 || *index < limit || selected.contains(row.text.as_str()) {
                return true;
            }
            let mut chars = row.text.chars();
            if remaining > 0
                && limit == CORE_PHRASE_LIMIT
                && !occupied.contains(row.code.as_str())
                && row
                    .code
                    .get(..3)
                    .is_some_and(|prefix| !occupied.contains(prefix))
                && matches!((chars.next(), chars.next(), chars.next()),
                    (Some(a),Some(b),None) if left.contains(&a) && right.contains(&b))
            {
                remaining -= 1;
                return true;
            }
            false
        })
        .map(|(_, r)| Row {
            code: r.code.clone(),
            text: r.text.clone(),
            weight: r.weight,
        })
        .collect()
}

/// Add explicitly registered combinations without changing existing frequencies.
fn supplement_phrases(
    phrases: &mut Vec<Row>,
    singles: &[Row],
    source: &str,
) -> Result<std::collections::BTreeSet<String>, Box<dyn Error>> {
    let codes: std::collections::BTreeMap<&str, &str> = singles
        .iter()
        .map(|row| (row.text.as_str(), row.code.as_str()))
        .collect();
    let existing: std::collections::BTreeSet<String> =
        phrases.iter().map(|row| row.text.clone()).collect();
    let mut selected = std::collections::BTreeSet::new();
    for (index, line) in source
        .lines()
        .enumerate()
        .filter(|(_, line)| !line.starts_with('#') && !line.is_empty())
    {
        let fields: Vec<_> = line.split('\t').collect();
        if fields.len() != 3
            || fields[1].chars().count() < 2
            || fields[1].chars().count() != fields[2].split_whitespace().count()
            || !selected.insert(fields[1].to_string())
        {
            return Err(format!("D16第{}行格式、字音对齐或重复词错误", index + 1).into());
        }
        let character_codes = fields[1]
            .chars()
            .map(|ch| {
                codes
                    .get(ch.to_string().as_str())
                    .copied()
                    .ok_or_else(|| format!("D16词{}的字{ch}缺少单字全码", fields[1]))
            })
            .collect::<Result<Vec<_>, _>>()?;
        let code = wubi_encoder::encode_phrase(&character_codes)?;
        if !existing.contains(fields[1]) {
            phrases.push(Row {
                code,
                text: fields[1].to_string(),
                weight: 1,
            });
        }
    }
    Ok(selected)
}

/// 断言验收样本在核心表中；码不一致或缺失则报错。
fn verify_required(singles: &[Row], phrases: &[Row]) -> Result<(), Box<dyn Error>> {
    for (text, expected) in REQUIRED_SINGLES {
        match find(singles, text) {
            Some((code, _)) if code == *expected => {}
            Some((code, _)) => {
                return Err(format!("单字 {text} 码应为 {expected}，实际 {code}").into());
            }
            None => return Err(format!("单字样本缺失：{text}").into()),
        }
    }
    for (text, expected) in REQUIRED_PHRASES {
        match find(phrases, text) {
            Some((code, _)) if code == *expected => {}
            Some((code, _)) => {
                return Err(format!("词组 {text} 码应为 {expected}，实际 {code}").into());
            }
            None => return Err(format!("词组样本缺失：{text}（可能被裁剪）").into()),
        }
    }
    Ok(())
}

fn find<'a>(rows: &'a [Row], text: &str) -> Option<(&'a str, u32)> {
    rows.iter()
        .find(|r| r.text == text)
        .map(|r| (r.code.as_str(), r.weight))
}

fn supplement_label(limit: usize) -> &'static str {
    if limit == CORE_PHRASE_LIMIT {
        "+最多4800个训练字位双字词"
    } else {
        ""
    }
}

/// 渲染核心码表：单字 + 精选词组，`code` 升序、同码内 `weight` 降序。
fn render_core(
    singles: &[Row],
    phrases: &[Row],
    level1: &[Row],
    level2: &[Row],
    level3: &[Row],
    phrase_limit: usize,
) -> String {
    let extra = supplement_label(phrase_limit);
    let mut rows: Vec<&Row> = singles
        .iter()
        .chain(phrases.iter())
        .chain(level1.iter())
        .chain(level2.iter())
        .chain(level3.iter())
        .collect();
    rows.sort_by(|a, b| {
        a.code
            .cmp(&b.code)
            .then(b.weight.cmp(&a.weight))
            .then(a.text.cmp(&b.text))
    });

    let mut out = String::new();
    let _ = writeln!(
        out,
        "# 萤火虫输入法 五笔86 内置核心码表（自建，CC-BY-SA-4.0，ADR-014）"
    );
    let _ = writeln!(
        out,
        "# 由 crates/wubi-encoder/examples/generate_core.rs 生成（T-M1-09）。"
    );
    let _ = writeln!(
        out,
        "# 裁剪规则：单字全量保留；前 {CORE_PHRASE_LIMIT} 基础词组+D15训练词+D16组合词{extra}；已有频次不变，新组合权重1。"
    );
    let _ = writeln!(
        out,
        "# 单字词频：jieba dict.txt（MIT，D10）；字根序列与码验证：WindInput（MIT，D3，仅构建期 oracle，不发布）。"
    );
    let _ = writeln!(
        out,
        "# 权重口径（ADR-400/401）：≥2 = jieba 词频；1 = GB2312 内单字兜底 / 非 jieba 来源的组合词；0 = GB2312 集外单字兜底。"
    );
    let _ = writeln!(
        out,
        "# 生僻字兜底按 GB2312 归属分档（ADR-401）：GB2312 内 1、集外 0；同档内按码点升序（已无更好许可信号）。"
    );
    let _ = writeln!(
        out,
        "# 简码：一级 {} 条（D17，自建清单 CC-BY-SA-4.0，ADR-304），权重取该字在全码表里的权重。",
        level1.len()
    );
    let _ = writeln!(out, "# code\ttext\tweight");
    for row in rows {
        let _ = writeln!(out, "{}\t{}\t{}", row.code, row.text, row.weight);
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn render_report(
    root: &Path,
    single_path: &Path,
    phrases_path: &Path,
    core_path: &Path,
    singles: &[Row],
    phrases: &[Row],
    kept_phrases: &[Row],
    errata_applied: usize,
    core_bytes: usize,
    phrase_limit: usize,
    budget_bytes: usize,
) -> String {
    let extended = phrase_limit == 0;
    let extra = supplement_label(phrase_limit);
    let mut out = String::new();
    if extended {
        let _ = writeln!(out, "# 五笔86 可选扩展码表报告（U2-3）");
    } else {
        let _ = writeln!(out, "# 五笔86 内置核心码表报告（T-M1-09）");
    }
    let _ = writeln!(out, "#");
    let _ = writeln!(
        out,
        "# 单字码表：{}（全量）",
        display_path(root, single_path)
    );
    let _ = writeln!(
        out,
        "# 词组码表：{}（{}，并补充data/domain-vocabulary.tsv）",
        display_path(root, phrases_path),
        if extended { "全量" } else { "裁剪" }
    );
    let _ = writeln!(out, "# 输出：{}", display_path(root, core_path));
    let _ = writeln!(out);

    let _ = writeln!(out, "[trim_rule]");
    let _ = writeln!(out, "single_rows = {}（全量保留）", singles.len());
    let _ = writeln!(
        out,
        "errata_applied = {errata_applied}（D26 码表勘误，ADR-384；与教学数据同一份表）"
    );
    let _ = writeln!(out, "phrase_rows_full = {}（含D16新组合）", phrases.len());
    let _ = writeln!(
        out,
        "phrase_limit = {phrase_limit}（0 = 全量；否则前 N 基础词+D15训练词+D16组合词{extra}；新词权重1，等权按 code/text 升序）"
    );
    let _ = writeln!(out, "phrase_rows_kept = {}", kept_phrases.len());
    let _ = writeln!(out);

    let _ = writeln!(out, "[size]");
    let _ = writeln!(out, "core_rows = {}", singles.len() + kept_phrases.len());
    let _ = writeln!(out, "core_bytes = {core_bytes}");
    let _ = writeln!(out, "budget_bytes = {budget_bytes}（0 = 不限）");
    let _ = writeln!(
        out,
        "within_budget = {}",
        if budget_bytes == 0 || core_bytes <= budget_bytes {
            "yes"
        } else {
            "no"
        }
    );
    let _ = writeln!(out);

    let _ = writeln!(out, "[required_samples]");
    let _ = writeln!(out, "# text\tcode\tweight");
    for (text, _) in REQUIRED_SINGLES {
        let (code, weight) = find(singles, text).expect("verify_required 已检查");
        let _ = writeln!(out, "{text}\t{code}\t{weight}");
    }
    for (text, _) in REQUIRED_PHRASES {
        let (code, weight) = find(kept_phrases, text).expect("verify_required 已检查");
        let _ = writeln!(out, "{text}\t{code}\t{weight}");
    }
    let _ = writeln!(out);

    let _ = writeln!(out, "[below_cutoff]");
    let _ = writeln!(
        out,
        "# 以下样本因词频过低被排除出内置核心（存于全量词组表 / 可选包 1）："
    );
    let _ = writeln!(out, "# text\tcode\tweight");
    for (text, _) in BELOW_CUTOFF_SAMPLES {
        match find(phrases, text) {
            Some((code, weight)) => {
                let _ = writeln!(out, "{text}\t{code}\t{weight}");
            }
            None => {
                let _ = writeln!(out, "{text}\tMISSING\t0");
            }
        }
    }
    out
}

fn workspace_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../..")
        .canonicalize()
        .unwrap_or_else(|_| PathBuf::from(env!("CARGO_MANIFEST_DIR")))
}

fn display_path(root: &Path, path: &Path) -> String {
    path.strip_prefix(root)
        .unwrap_or(path)
        .display()
        .to_string()
}

fn write_file(path: &Path, content: &str) -> Result<(), Box<dyn Error>> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)
            .map_err(|e| format!("创建目录失败（{}）：{e}", parent.display()))?;
    }
    fs::write(path, content).map_err(|e| format!("写入失败（{}）：{e}", path.display()))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn supplemental_pairs_preserve_occupied_codes_and_readings() {
        let mut phrases = vec![
            Row {
                code: "aaaa".into(),
                text: "基础".into(),
                weight: 100
            };
            CORE_PHRASE_LIMIT
        ];
        for code in ["aaaa", "abcd", "bada", "wxyz", "efgh"] {
            phrases.push(Row {
                code: code.into(),
                text: "工作".into(),
                weight: 2,
            });
        }
        let singles = parse_rows("abc\t甲\t3\n", "fixture").unwrap();
        let selected = ["工人".into(), "协作".into()].into_iter().collect();
        let reserved = ["bada".into(), "wxy".into()].into_iter().collect();
        let result = top_phrases(&phrases, CORE_PHRASE_LIMIT, &selected, &singles, &reserved);
        assert_eq!(result.len(), CORE_PHRASE_LIMIT + 1);
        assert_eq!(result.last().unwrap().code, "efgh");
    }

    #[test]
    fn domain_generation_preserves_existing_weights_and_rejects_unencodable_data() {
        let singles = parse_rows("wqiy\t你\t10\nvbg\t好\t9\n", "fixture").unwrap();
        let mut phrases = parse_rows("wqvb\t你好\t123\n", "fixture").unwrap();
        let selected = supplement_phrases(&mut phrases, &singles, "聊天\t你好\tni hao\n").unwrap();
        assert!(selected.contains("你好"));
        assert_eq!(phrases.len(), 1);
        assert_eq!(phrases[0].weight, 123);
        let mut empty = Vec::new();
        supplement_phrases(&mut empty, &singles, "聊天\t你好\tni hao\n").unwrap();
        assert_eq!((empty[0].code.as_str(), empty[0].weight), ("wqvb", 1));
        assert!(supplement_phrases(&mut Vec::new(), &singles, "聊天\t你们\tni men\n").is_err());
        assert!(supplement_phrases(&mut Vec::new(), &singles, "聊天\t你好\tni\n").is_err());
        assert!(supplement_phrases(
            &mut Vec::new(),
            &singles,
            "聊天\t你好\tni hao\n聊天\t你好\tni hao\n"
        )
        .is_err());
    }
}
