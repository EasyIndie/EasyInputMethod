//! Replay segmented Wubi samples through the keyboard API (ADR-413).
//! Usage and versioned metrics: tools/eval/README.md.

#![forbid(unsafe_code)]

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::io::Write as _;

use ime_core::{EngineOptions, InputMode, KeyOutcome, Session};
use ime_table::{CodeTableEngine, Table};

#[derive(Clone, Debug, PartialEq, Eq)]
struct Sample {
    category: String,
    /// 以 `|` 分段的按键串。
    keys: String,
    target: String,
}

#[derive(Debug, PartialEq, Eq)]
enum Miss {
    EarlyCommit,
    NoMatch,
}

#[derive(Debug, Default)]
struct Hit {
    positions: Vec<usize>,
    keystrokes: usize,
    pages: usize,
}

type ItemResult = Result<Hit, Miss>;

#[derive(Debug, Default)]
struct CategoryStats {
    samples: usize,
    hits: usize,
    first_choice: usize,
    early_commits: usize,
    segments: usize,
    position_sum: usize,
    keystrokes: usize,
    pages: usize,
}

impl CategoryStats {
    fn add(&mut self, result: &ItemResult) {
        self.samples += 1;
        let Ok(hit) = result else {
            self.early_commits += usize::from(matches!(result, Err(Miss::EarlyCommit)));
            return;
        };
        self.hits += 1;
        self.first_choice += usize::from(hit.positions.iter().all(|p| *p == 0));
        self.segments += hit.positions.len();
        self.position_sum += hit.positions.iter().sum::<usize>();
        self.keystrokes += hit.keystrokes;
        self.pages += hit.pages;
    }

    fn mean_position(&self) -> f64 {
        self.position_sum as f64 / self.segments.max(1) as f64
    }

    fn mean_keystrokes(&self) -> f64 {
        self.keystrokes as f64 / self.hits.max(1) as f64
    }
}

/// 解析样本文件；非法行直接报错（样本集是评测输入，静默跳过等于自欺）。
fn parse_samples(input: &str) -> Result<Vec<Sample>, String> {
    let mut out = Vec::new();
    for (lineno, line) in input.lines().enumerate() {
        let line = line.trim_end_matches(['\r']);
        if line.trim().is_empty() || line.starts_with('#') {
            continue;
        }
        let mut fields = line.split('\t');
        let (Some(category), Some(keys), Some(target), None) =
            (fields.next(), fields.next(), fields.next(), fields.next())
        else {
            return Err(format!("第 {} 行不是三列 TSV：{line}", lineno + 1));
        };
        if category.is_empty() || keys.is_empty() || target.is_empty() {
            return Err(format!("第 {} 行有空字段：{line}", lineno + 1));
        }
        if keys
            .split('|')
            .any(|code| code.is_empty() || !code.bytes().all(|b| b.is_ascii_lowercase()))
        {
            return Err(format!(
                "第 {} 行编码须为非空小写字母段，用 | 分隔：{keys}",
                lineno + 1
            ));
        }
        if category.chars().chain(target.chars()).any(char::is_control) {
            return Err(format!("第 {} 行含控制字符", lineno + 1));
        }
        out.push(Sample {
            category: category.to_string(),
            keys: keys.to_string(),
            target: target.to_string(),
        });
    }
    Ok(out)
}

/// A commit belongs only to the key that returned it. Session::committed persists across cancel.
fn type_code(session: &mut Session, code: &str) -> Result<Option<String>, Miss> {
    for (i, key) in code.char_indices() {
        match session.handle_key(key) {
            KeyOutcome::Committed(text) if i + 1 == code.len() => return Ok(Some(text)),
            KeyOutcome::Committed(_) => return Err(Miss::EarlyCommit),
            KeyOutcome::Consumed => {}
            KeyOutcome::PassThrough => return Err(Miss::NoMatch),
        }
    }
    Ok(None)
}

#[derive(Clone, Copy)]
struct Choice {
    bytes: usize,
    rank: usize,
    page: usize,
    key: Option<char>,
}

/// Plan backwards so that a long prefix cannot steal text needed by the next code.
/// Each map links a reachable UTF-8 offset to the longest viable choice for that segment.
fn plan(session: &mut Session, sample: &Sample) -> Result<Vec<BTreeMap<usize, Choice>>, Miss> {
    let mut steps = Vec::new();
    let mut ends = vec![sample.target.len()];
    for code in sample.keys.rsplit('|') {
        session.cancel();
        let mut choices = BTreeMap::new();
        let mut consider = |text: &str, rank, page, key| {
            for &end in &ends {
                if let Some(prefix) = sample.target[..end].strip_suffix(text) {
                    let choice = Choice {
                        bytes: text.len(),
                        rank,
                        page,
                        key,
                    };
                    let best = choices.entry(prefix.len()).or_insert(choice);
                    if choice.bytes > best.bytes {
                        *best = choice;
                    }
                }
            }
        };
        if let Some(text) = type_code(session, code)? {
            consider(&text, 0, 0, None);
        } else {
            let mut rank = 0;
            for page in 0..session.page_count() {
                if page != 0 {
                    session.page(1);
                }
                for (index, candidate) in session.candidates().iter().enumerate() {
                    let key = if index == 0 {
                        ' '
                    } else {
                        char::from(b'1' + index as u8)
                    };
                    consider(&candidate.text, rank, page, Some(key));
                    rank += 1;
                }
            }
        }
        ends = choices.keys().copied().collect();
        steps.push(choices);
    }
    Ok(steps)
}

/// Replay exactly one path through the keyboard API. Scouting pages is not user input.
fn evaluate_sample(session: &mut Session, sample: &Sample) -> ItemResult {
    let steps = plan(session, sample)?;
    session.cancel();
    let mut hit = Hit::default();
    let mut offset = 0;
    for (code, choices) in sample.keys.split('|').zip(steps.iter().rev()) {
        let choice = choices.get(&offset).ok_or(Miss::NoMatch)?;
        let text = match (type_code(session, code)?, choice.key) {
            (Some(text), None) => text,
            (None, Some(key)) => {
                for _ in 0..choice.page {
                    if session.handle_key('=') != KeyOutcome::Consumed {
                        return Err(Miss::NoMatch);
                    }
                }
                let KeyOutcome::Committed(text) = session.handle_key(key) else {
                    return Err(Miss::NoMatch);
                };
                text
            }
            _ => return Err(Miss::NoMatch),
        };
        if session.composing() || text != sample.target[offset..offset + choice.bytes] {
            return Err(Miss::NoMatch);
        }
        offset += choice.bytes;
        hit.positions.push(choice.rank);
        hit.pages += choice.page;
        hit.keystrokes += code.len() + choice.page + usize::from(choice.key.is_some());
    }
    if offset != sample.target.len() {
        return Err(Miss::NoMatch);
    }
    Ok(hit)
}

fn summarize(
    samples: &[Sample],
    results: &[ItemResult],
) -> (CategoryStats, BTreeMap<String, CategoryStats>) {
    let mut overall = CategoryStats::default();
    let mut per_category: BTreeMap<String, CategoryStats> = BTreeMap::new();
    for (sample, result) in samples.iter().zip(results) {
        overall.add(result);
        per_category
            .entry(sample.category.clone())
            .or_default()
            .add(result);
    }
    (overall, per_category)
}

/// TSV input excludes control characters. Preserve Unicode, including variation selectors.
fn quoted(value: &str) -> String {
    format!("\"{}\"", value.replace('\\', "\\\\").replace('"', "\\\""))
}

fn render_json(
    page_size: usize,
    samples: &[Sample],
    results: &[ItemResult],
    overall: &CategoryStats,
    per_category: &BTreeMap<String, CategoryStats>,
) -> String {
    let mut out = String::from("{\n  \"metricsVersion\": 2,\n");
    let _ = writeln!(out, "  \"pageSize\": {page_size},");
    let _ = writeln!(out, "  \"overall\": {},", stats_json(overall));
    let _ = writeln!(out, "  \"categories\": {{");
    for (index, (name, stats)) in per_category.iter().enumerate() {
        let comma = if index + 1 == per_category.len() {
            ""
        } else {
            ","
        };
        let _ = writeln!(out, "    {}: {}{comma}", quoted(name), stats_json(stats));
    }
    out.push_str("  },\n  \"columns\": [\"category\", \"keys\", \"target\", \"outcome\", \"positions\", \"keystrokes\", \"pages\"],\n  \"cases\": [\n");
    for (i, (sample, result)) in samples.iter().zip(results).enumerate() {
        let metrics = match result {
            Ok(hit) => format!(
                "\"hit\", {:?}, {}, {}",
                hit.positions, hit.keystrokes, hit.pages
            ),
            Err(Miss::EarlyCommit) => "\"earlyCommit\", null, null, null".into(),
            Err(Miss::NoMatch) => "\"missing\", null, null, null".into(),
        };
        let comma = if i + 1 == samples.len() { "" } else { "," };
        let _ = writeln!(
            out,
            "    [{}, {}, {}, {metrics}]{comma}",
            quoted(&sample.category),
            quoted(&sample.keys),
            quoted(&sample.target)
        );
    }
    out.push_str("  ]\n}\n");
    out
}

fn stats_json(stats: &CategoryStats) -> String {
    format!(
        "{{\"samples\": {}, \"hits\": {}, \"firstChoice\": {}, \"earlyCommits\": {}, \"meanPosition\": {:.2}, \"meanKeystrokes\": {:.2}, \"pages\": {}}}",
        stats.samples,
        stats.hits,
        stats.first_choice,
        stats.early_commits,
        stats.mean_position(),
        stats.mean_keystrokes(),
        stats.pages
    )
}

fn render_table(overall: &CategoryStats, per_category: &BTreeMap<String, CategoryStats>) -> String {
    let mut out = String::new();
    let _ = writeln!(
        out,
        "{:<12} {:>7} {:>6} {:>7} {:>9} {:>10} {:>6} {:>6}",
        "category", "samples", "hit%", "first%", "avgPos", "keys/hit", "pages", "early"
    );
    let mut rows: Vec<(&str, &CategoryStats)> =
        per_category.iter().map(|(k, v)| (k.as_str(), v)).collect();
    rows.push(("ALL", overall));
    for (name, stats) in rows {
        let hit = if stats.samples == 0 {
            0.0
        } else {
            100.0 * stats.hits as f64 / stats.samples as f64
        };
        let first = if stats.samples == 0 {
            0.0
        } else {
            100.0 * stats.first_choice as f64 / stats.samples as f64
        };
        let _ = writeln!(
            out,
            "{name:<12} {:>7} {:>6.1} {:>7.1} {:>9.2} {:>10.2} {:>6} {:>6}",
            stats.samples,
            hit,
            first,
            stats.mean_position(),
            stats.mean_keystrokes(),
            stats.pages,
            stats.early_commits
        );
    }
    out
}

fn arg_value(args: &[String], flag: &str) -> Option<String> {
    let mut i = 0;
    while i < args.len() {
        let arg = &args[i];
        if arg == flag {
            return args.get(i + 1).cloned();
        }
        if let Some(value) = arg.strip_prefix(&format!("{flag}=")) {
            return Some(value.to_string());
        }
        i += 1;
    }
    None
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let samples_path = arg_value(&args, "--samples").unwrap_or_else(|| {
        eprintln!(
            "用法：ime-eval --samples <TSV> [--table <TSV>] [--page-size 3–9] [--json <路径>]"
        );
        std::process::exit(2);
    });
    let table_path =
        arg_value(&args, "--table").unwrap_or_else(|| "data/generated/wubi86-core.tsv".to_string());

    let samples_text = match std::fs::read_to_string(&samples_path) {
        Ok(text) => text,
        Err(e) => {
            eprintln!("错误：样本集 {samples_path} 读取失败：{e}");
            std::process::exit(1);
        }
    };
    let samples = match parse_samples(&samples_text) {
        Ok(samples) if !samples.is_empty() => samples,
        Ok(_) => {
            eprintln!("错误：样本集 {samples_path} 为空");
            std::process::exit(1);
        }
        Err(e) => {
            eprintln!("错误：{e}");
            std::process::exit(1);
        }
    };
    let table_text = match std::fs::read_to_string(&table_path) {
        Ok(text) => text,
        Err(e) => {
            eprintln!("错误：码表 {table_path} 读取失败：{e}");
            std::process::exit(1);
        }
    };
    let table = Table::from_tsv(&table_text).unwrap_or_else(|e| {
        eprintln!("错误：码表 {table_path} 解析失败：{e:?}");
        std::process::exit(1);
    });
    let defaults = ime_config::Config::defaults();
    let page_size = if args
        .iter()
        .any(|arg| arg == "--page-size" || arg.starts_with("--page-size="))
    {
        arg_value(&args, "--page-size").and_then(|s| s.parse::<usize>().ok())
    } else {
        defaults
            .get("candidate.count")
            .and_then(|v| v.as_int())
            .map(|n| n as usize)
    };
    let Some(page_size @ 3..=9) = page_size else {
        eprintln!("错误：每页候选数必须是 3–9 的整数");
        std::process::exit(2);
    };
    let mut session = Session::new(InputMode::WubiOnly);
    session.set_wubi_engine(Box::new(CodeTableEngine::new(table, 4)));
    session.configure_engines(&EngineOptions {
        auto_commit: defaults.get("wubi.auto_commit").and_then(|v| v.as_bool()) == Some(true),
        z_wildcard: defaults.get("wubi.z_key").and_then(|v| v.as_str()) == Some("wildcard"),
        fuzzy: false,
        double_pinyin: false,
    });
    session.set_page_size(page_size);
    let results: Vec<_> = samples
        .iter()
        .map(|sample| evaluate_sample(&mut session, sample))
        .collect();

    let (overall, per_category) = summarize(&samples, &results);
    print!("{}", render_table(&overall, &per_category));
    if let Some(path) = arg_value(&args, "--json") {
        let json = render_json(page_size, &samples, &results, &overall, &per_category);
        match std::fs::write(&path, json) {
            Ok(()) => println!("JSON 已写入 {path}"),
            Err(e) => {
                eprintln!("错误：JSON 写入 {path} 失败：{e}");
                std::process::exit(1);
            }
        }
    }
    let _ = std::io::stdout().flush();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_three_column_samples_and_rejects_malformed_lines() {
        let text = "# 注释\n\nsingle\tabcd\t工\nphrase\tabcd|efgh\t工工\n";
        let samples = parse_samples(text).unwrap();
        assert_eq!(samples.len(), 2);
        assert_eq!(samples[1].keys, "abcd|efgh");
        assert!(parse_samples("single\tabcd\n").is_err());
        assert!(parse_samples("a\tb\tc\td\n").is_err());
    }

    #[test]
    fn empty_category_stats_do_not_divide_by_zero() {
        let stats = CategoryStats::default();
        assert_eq!(stats.mean_position(), 0.0);
        assert_eq!(stats.mean_keystrokes(), 0.0);
    }

    fn replay(table: &str, keys: &str, target: &str, page_size: usize) -> ItemResult {
        let mut session = Session::new(InputMode::WubiOnly);
        session.set_wubi_engine(Box::new(CodeTableEngine::new(
            Table::from_tsv(table).unwrap(),
            4,
        )));
        session.set_page_size(page_size);
        let sample = Sample {
            category: "probe".into(),
            keys: keys.into(),
            target: target.into(),
        };
        let result = evaluate_sample(&mut session, &sample);
        if result.is_ok() {
            assert!(!session.composing(), "hit without committing {target}");
        }
        result
    }

    #[test]
    fn auto_commit_does_not_leak_into_the_next_segment() {
        let table = "abcd\t上\t10\nef\t下\t10\n";
        let result = replay(table, "abcd|ef", "上下", 7).unwrap();
        assert_eq!(result.positions, [0, 0]);
        assert_eq!(result.keystrokes, 7);
        assert!(replay(table, "abcd|ef", "上上", 7).is_err());
    }

    #[test]
    fn matching_prefix_does_not_excuse_unconsumed_input() {
        let table = "abcd\t甲\t10\nef\t乙\t9\n";
        assert!(matches!(
            replay(table, "abcde", "甲", 7),
            Err(Miss::EarlyCommit)
        ));
        assert!(replay(table, "abcd|ef", "甲", 7).is_err());
        assert!(replay(table, "abcd", "甲乙", 7).is_err());
    }

    #[test]
    fn page_size_changes_key_cost_but_not_global_rank() {
        let table: String = (0..16)
            .map(|i| format!("ab\t词{i}\t{}\n", 100 - i))
            .collect();
        for (size, rank, pages) in [(7, 7, 1), (9, 7, 0), (7, 15, 2), (3, 15, 5), (7, 1, 0)] {
            let result = replay(&table, "ab", &format!("词{rank}"), size);
            let result = result.unwrap_or_else(|_| panic!("page size {size}, rank {rank}"));
            assert_eq!(result.positions, [rank]);
            assert_eq!(result.pages, pages);
            assert_eq!(result.keystrokes, 3 + pages);
        }
    }

    #[test]
    fn longest_prefix_must_leave_a_valid_suffix() {
        let table = "ab\t甲乙\t10\nab\t甲\t9\ncd\t乙丙\t8\n";
        let result = replay(table, "ab|cd", "甲乙丙", 7).unwrap();
        assert_eq!(result.positions, [1, 0]);
        assert_eq!(result.keystrokes, 6);
    }

    #[test]
    fn invalid_codes_are_not_scored_as_typing() {
        for keys in ["ab|", "|ab", "a||b", "a1", "A", "a b"] {
            assert!(parse_samples(&format!("x\t{keys}\t甲")).is_err(), "{keys}");
        }
    }

    #[test]
    fn prefer_longest_viable_word_even_on_a_later_page() {
        let table = "ab\t甲\t100\nab\t二\t90\nab\t三\t80\nab\t甲乙\t70\ncd\t乙丙\t90\ncd\t丙\t80\n";
        let result = replay(table, "ab|cd", "甲乙丙", 3).unwrap();
        assert_eq!(result.positions, [3, 1]);
        assert_eq!((result.pages, result.keystrokes), (1, 7));
    }

    #[test]
    fn session_limit_is_not_an_extra_page_of_available_candidates() {
        let table: String = (0..257)
            .map(|i| format!("ab\t词{i}\t{}\n", 300 - i))
            .collect();
        let last = replay(&table, "ab", "词255", 7).unwrap();
        assert_eq!((last.pages, last.keystrokes), (36, 39));
        assert!(matches!(
            replay(&table, "ab", "词256", 7),
            Err(Miss::NoMatch)
        ));
    }

    #[test]
    fn misses_count_against_rates_but_do_not_lower_the_cost_of_a_hit() {
        let samples = parse_samples("x\tabcd\t甲\nx\tabcde\t甲\nx\tabcd|e\t甲乙").unwrap();
        let results: Vec<_> = samples
            .iter()
            .map(|s| replay("abcd\t甲\t100\n", &s.keys, &s.target, 7))
            .collect();
        let (stats, groups) = summarize(&samples, &results);
        assert_eq!(
            (
                stats.samples,
                stats.hits,
                stats.first_choice,
                stats.early_commits
            ),
            (3, 1, 1, 1)
        );
        assert_eq!(stats.mean_keystrokes(), 4.0);
        assert_eq!(stats.segments, 1);
        let report = render_table(&stats, &groups);
        let row: Vec<_> = report.lines().last().unwrap().split_whitespace().collect();
        assert_eq!(&row[..4], ["ALL", "3", "33.3", "33.3"]);
        let json = render_json(7, &samples, &results, &stats, &groups);
        assert!(json.contains(r#""earlyCommit", null, null, null"#));
        assert!(json.contains(r#""missing", null, null, null"#));
    }
}
