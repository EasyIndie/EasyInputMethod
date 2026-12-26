//! Replay user-visible keystrokes with shipped tables and no personal data.
use ime_core::{CandidateSource, EngineOptions, InputMode, KeyOutcome, Session};
use ime_pinyin::{PinyinEngine, TablePinyinBackend};
use ime_table::{CodeTableEngine, Table};

fn mixed(tier: &'static str) -> Session {
    let data = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../data/generated");
    let read = |name: &str| std::fs::read_to_string(data.join(format!("{name}.tsv"))).unwrap();
    let wubi = Table::from_tsv(&read(&format!("wubi86-{tier}"))).unwrap();
    let pinyin = TablePinyinBackend::from_tsv(
        &read("pinyin-chars"),
        &read(&format!("pinyin-{tier}")),
        tier,
    )
    .unwrap();
    let mut session = Session::new(InputMode::Mixed);
    session.set_wubi_engine(Box::new(CodeTableEngine::new(wubi, 4)));
    session.set_pinyin_engine(Box::new(PinyinEngine::new(Box::new(pinyin), 32)));
    session.configure_engines(&EngineOptions {
        auto_commit: true,
        z_wildcard: true,
        fuzzy: false,
        double_pinyin: false,
    });
    session.set_page_size(7);
    session.set_selection_keys(true, true);
    session
}

fn compose(session: &mut Session, keys: &str) {
    for key in keys.chars() {
        assert_eq!(
            session.handle_key(key),
            KeyOutcome::Consumed,
            "{keys} at {key}"
        );
    }
    assert!(session.composing(), "{keys}");
}

fn commit(session: &mut Session, key: char, expected: &str) {
    assert_eq!(
        session.handle_key(key),
        KeyOutcome::Committed(expected.into())
    );
    assert!(!session.composing());
    assert!(session.preedit().is_empty());
    assert!(session.candidates().is_empty());
}

#[test]
fn mixed_fallback_and_unique_commit_follow_the_active_dictionary() {
    for tier in ["core", "extended"] {
        let mut s = mixed(tier);
        compose(&mut s, "wqi");
        if tier == "core" {
            commit(&mut s, 'y', "你");
        } else {
            compose(&mut s, "y");
            assert!(s.candidates().iter().any(|c| c.text == "仰泳"));
            commit(&mut s, ' ', "你");
        }
        for (size, key) in [(3, '2'), (7, '6'), (9, '8')] {
            s.set_page_size(size);
            compose(&mut s, "ni");
            assert_eq!(s.candidates()[0].source, CandidateSource::CodeTable);
            assert_eq!(s.candidates()[size - 2].source, CandidateSource::Pinyin);
            commit(&mut s, key, "你");
        }
        compose(&mut s, "zhongguo");
        commit(&mut s, ' ', "中国");
        compose(&mut s, "xi'an");
        commit(&mut s, ' ', "西安");
    }
}

#[test]
fn partial_selection_can_finish_cancel_or_lose_focus_without_leaking_text() {
    let mut s = mixed("core");
    for key in [' ', '\r', '\x1b'] {
        compose(&mut s, "nihaoshijie2");
        assert_eq!(s.preedit(), "你好shijie");
        match key {
            ' ' => commit(&mut s, key, "你好世界"),
            '\r' => commit(&mut s, key, "你好shijie"),
            _ => {
                assert_eq!(s.handle_key(key), KeyOutcome::Consumed);
                assert!(!s.composing());
                assert!(s.preedit().is_empty());
            }
        }
    }
    compose(&mut s, "nihaoshijie2");
    s.focus_out();
    assert!(s.preedit().is_empty());
    compose(&mut s, "wq");
    commit(&mut s, ' ', "你");
}

#[test]
fn page_selection_and_highlight_use_the_displayed_word() {
    let mut s = mixed("core");
    compose(&mut s, "cg");
    assert_eq!(s.page_index(), 0);
    assert_eq!(s.candidates()[0].text, "骊");
    commit(&mut s, '1', "骊");
    compose(&mut s, "cg=");
    assert_eq!(s.page_index(), 1);
    assert_eq!(s.candidates()[0].text, "马到成功");
    commit(&mut s, '1', "马到成功");
    for (key, expected) in [('[', "背"), (']', "景")] {
        compose(&mut s, "beijing");
        assert_eq!(s.page_index(), 0);
        assert_eq!(s.candidates()[0].text, "北京");
        assert_eq!(s.candidates()[1].text, "背景");
        s.set_highlight(1);
        commit(&mut s, key, expected);
    }
}

#[test]
fn quality_samples_commit_the_entire_expected_text() {
    let mut s = mixed("core");
    for (keys, expected) in [
        ("r ", "的"),
        ("nihao nihao nihao nihao wqiy", "你好你好你好你好你"),
        ("nihao;\r", "你hao"),
        ("zhuang ", "装"),
    ] {
        let mut text = String::new();
        for key in keys.chars() {
            match s.handle_key(key) {
                KeyOutcome::Consumed => {}
                KeyOutcome::Committed(word) => text.push_str(&word),
                other => panic!("{keys} at {key:?}: {other:?}"),
            }
        }
        assert_eq!(text, expected, "{keys}");
        assert!(!s.composing(), "{keys}");
    }
}

#[test]
fn pinyin_schemes_and_fuzzy_options_do_not_leak_between_modes() {
    for tier in ["core", "extended"] {
        let mut s = mixed(tier);
        s.set_mode(InputMode::PinyinOnly);
        let mut options = EngineOptions {
            auto_commit: true,
            z_wildcard: true,
            double_pinyin: true,
            fuzzy: false,
        };
        s.configure_engines(&options);
        compose(&mut s, "nihc");
        commit(&mut s, ' ', "你好");
        options.double_pinyin = false;
        for fuzzy in [false, true, false] {
            options.fuzzy = fuzzy;
            s.configure_engines(&options);
            compose(&mut s, "zhang");
            let exact = &s.candidates()[0];
            assert!(!exact.is_fuzzy);
            let mut saw_fuzzy = false;
            for _ in 0..s.page_count() {
                saw_fuzzy |= s.candidates().iter().any(|item| item.is_fuzzy);
                s.page(1);
            }
            assert_eq!(saw_fuzzy, fuzzy, "{tier}");
            s.cancel();
        }
        s.set_mode(InputMode::Mixed);
        compose(&mut s, "nihao");
        commit(&mut s, ' ', "你好");
    }
}
