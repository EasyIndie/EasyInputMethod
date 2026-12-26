//! Check packaged vocabulary through real engine merging and numeric selection.
use ime_core::{EngineOptions, InputMode, KeyOutcome, Session};
use ime_pinyin::{PinyinEngine, TablePinyinBackend};
use ime_table::{CodeTableEngine, Table};

#[test]
fn common_input_terms_are_reachable_and_submit_the_displayed_candidate() {
    let wubi = include_str!("../../../data/generated/wubi86-core.tsv");
    let pinyin = include_str!("../../../data/generated/pinyin-core.tsv");
    let backend = TablePinyinBackend::from_tsv(
        include_str!("../../../data/generated/pinyin-chars.tsv"),
        pinyin,
        "core-terms",
    )
    .unwrap();
    let mut session = Session::new(InputMode::Mixed);
    session.set_wubi_engine(Box::new(CodeTableEngine::new(
        Table::from_tsv(wubi).unwrap(),
        4,
    )));
    session.set_pinyin_engine(Box::new(PinyinEngine::new(Box::new(backend), 32)));
    session.configure_engines(&EngineOptions {
        auto_commit: false,
        fuzzy: true,
        z_wildcard: false,
        double_pinyin: false,
    });
    for mode in [InputMode::WubiOnly, InputMode::PinyinOnly, InputMode::Mixed] {
        session.set_mode(mode);
        let baseline = [
            "输入法",
            "五笔",
            "拼音",
            "词库",
            "候选",
            "开发者",
            "人工智能",
        ];
        let domain = include_str!("../../../data/domain-vocabulary.tsv")
            .lines()
            .filter(|line| !line.starts_with('#') && !line.is_empty())
            .map(|line| line.split('\t').nth(1).unwrap());
        for text in baseline.into_iter().chain(domain) {
            for (table, is_pinyin) in [(wubi, false), (pinyin, true)] {
                if (mode == InputMode::WubiOnly && is_pinyin)
                    || (mode == InputMode::PinyinOnly && !is_pinyin)
                {
                    continue;
                }
                let code = table
                    .lines()
                    .filter(|line| !line.starts_with('#'))
                    .find_map(|line| {
                        let mut columns = line.split('\t');
                        let code = columns.next()?;
                        (columns.next()? == text).then_some(code)
                    })
                    .unwrap_or_else(|| panic!("词表缺少 {text}"));
                let inputs = if is_pinyin {
                    vec![code.replace(' ', ""), code.replace(' ', "'")]
                } else {
                    vec![code.into()]
                };
                for input in inputs {
                    session.cancel();
                    for ch in input.chars() {
                        assert_eq!(session.handle_key(ch), KeyOutcome::Consumed);
                    }
                    let mut found = false;
                    for _ in 0..session.page_count() {
                        if let Some(index) = session
                            .candidates()
                            .iter()
                            .position(|candidate| candidate.text == text)
                        {
                            assert_eq!(
                                session.handle_key(char::from(b'1' + index as u8)),
                                KeyOutcome::Committed(text.into())
                            );
                            found = true;
                            break;
                        }
                        session.page(1);
                    }
                    assert!(found, "{mode:?}: {input} → {text} 不可达");
                }
            }
        }
    }
}

#[test]
fn three_key_common_singles_beat_phrase_completions_through_session() {
    let table = Table::from_tsv(include_str!("../../../data/generated/wubi86-core.tsv")).unwrap();
    let mut session = Session::new(InputMode::WubiOnly);
    session.set_wubi_engine(Box::new(CodeTableEngine::new(table, 4)));
    session.configure_engines(&EngineOptions {
        auto_commit: false,
        fuzzy: false,
        z_wildcard: false,
        double_pinyin: false,
    });
    for (input, expected) in [
        ("ynf", "讯"),
        ("gik", "否"),
        ("aat", "工程"),
        ("adg", "甚至"),
        ("gcf", "到"),
        ("www", "人"),
        ("tsh", "箱"),
    ] {
        session.cancel();
        for ch in input.chars() {
            let _ = session.handle_key(ch);
        }
        assert_eq!(
            session.candidates()[0].text,
            expected,
            "{input} should lead with {expected}"
        );
    }
    // ADR-408：4 键精确单字/词组维持纯权重。
    session.cancel();
    for ch in "wwwu".chars() {
        let _ = session.handle_key(ch);
    }
    assert_eq!(session.candidates()[0].text, "人们");
}

#[test]
fn pinyin_full_syllable_beats_initial_abbreviation_through_session() {
    let backend = TablePinyinBackend::from_tsv(
        include_str!("../../../data/generated/pinyin-chars.tsv"),
        include_str!("../../../data/generated/pinyin-core.tsv"),
        "pinyin-initial-vs-full",
    )
    .unwrap();
    let mut session = Session::new(InputMode::PinyinOnly);
    session.set_pinyin_engine(Box::new(PinyinEngine::new(Box::new(backend), 32)));
    session.configure_engines(&EngineOptions {
        auto_commit: false,
        fuzzy: false,
        z_wildcard: false,
        double_pinyin: false,
    });
    for (input, full, initial) in [
        ("ce", "侧", "从而"),
        ("ca", "擦", "长安"),
        ("ga", "夹", "公安"),
    ] {
        session.cancel();
        for ch in input.chars() {
            let _ = session.handle_key(ch);
        }
        assert_eq!(session.candidates()[0].text, full, "{input}");
        // 简拼候选仍可达，只是排在完整拼音精确候选之后（可能需要翻页）。
        let mut found = false;
        for _ in 0..session.page_count() {
            if session
                .candidates()
                .iter()
                .any(|candidate| candidate.text == initial)
            {
                found = true;
                break;
            }
            session.page(1);
        }
        assert!(found, "{input}: 简拼候选 {initial} 不可达");
    }
}

#[test]
fn wubi_keeps_exact_ties_and_fills_the_distinct_candidate_budget() {
    use ime_core::Engine;
    let engine = CodeTableEngine::new(
        Table::from_tsv(include_str!("../../../data/generated/wubi86-core.tsv")).unwrap(),
        4,
    );
    for (input, expected) in [("aej", "苚"), ("alq", "萝")] {
        for max in [1, 256] {
            let result = engine.convert(input, max);
            let first = &result.candidates[0];
            assert_eq!(first.text, expected, "{input} max={max}");
            assert_eq!(first.code, input);
            assert!(!first.is_prefix);
        }
    }
    let result = engine.convert("a", 256);
    assert_eq!(result.candidates.len(), 256);
    let texts: std::collections::HashSet<_> = result.candidates.iter().map(|c| &c.text).collect();
    assert_eq!(texts.len(), 256);
    assert_eq!(result.candidates[0].text, "工");
    let wider = engine.convert("a", 257);
    assert_eq!(wider.candidates.len(), 257);
    assert_eq!(result.candidates, wider.candidates[..256]);

    let extended = std::fs::read_to_string(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../../data/generated/wubi86-extended.tsv"
    ))
    .unwrap();
    let engine = CodeTableEngine::new(Table::from_tsv(&extended).unwrap(), 4);
    for max in [1, 256] {
        let result = engine.convert("alq", max);
        let first = &result.candidates[0];
        assert_eq!((first.text.as_str(), first.code.as_str()), ("萝", "alq"));
    }
}
