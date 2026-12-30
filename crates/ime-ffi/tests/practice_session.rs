use std::ffi::{CStr, CString};
use std::time::{SystemTime, UNIX_EPOCH};

use ime_ffi::{
    ime_config_init, ime_config_set, ime_session_batch_learning, ime_session_candidates,
    ime_session_commit, ime_session_configure, ime_session_dictionary_add,
    ime_session_dictionary_error, ime_session_dictionary_error_message,
    ime_session_dictionary_export, ime_session_dictionary_import, ime_session_dictionary_remove,
    ime_session_flush_learning, ime_session_focus_out, ime_session_free, ime_session_is_full_width,
    ime_session_key, ime_session_new_for_practice, ime_session_new_with_data, ime_string_free,
    ImeSession, ImeString,
};

const OK: i32 = 0;
const ERR_NULL: i32 = -1;
const ERR_DISABLED: i32 = -10;

fn c(value: &str) -> CString {
    CString::new(value).unwrap()
}

fn candidate_text(session: *mut ImeSession, index: usize) -> Option<String> {
    let list = ime_session_candidates(session);
    if list.items.is_null() || index >= list.len as usize {
        return None;
    }
    // SAFETY: the pointer is borrowed from the live session and index is in bounds.
    let item = unsafe { &*list.items.add(index) };
    if item.text.is_null() {
        return None;
    }
    // SAFETY: candidate text is a live NUL-terminated UTF-8 string.
    Some(
        unsafe { CStr::from_ptr(item.text) }
            .to_string_lossy()
            .into_owned(),
    )
}

fn commit_text(value: ImeString) -> String {
    if value.data.is_null() {
        return String::new();
    }
    // SAFETY: owned string length is supplied by the C ABI.
    let bytes = unsafe { std::slice::from_raw_parts(value.data.cast::<u8>(), value.len as usize) };
    let text = String::from_utf8_lossy(bytes).into_owned();
    ime_string_free(value);
    text
}

fn type_keys(session: *mut ImeSession, keys: &str) -> i32 {
    let mut last = 0;
    for ch in keys.chars() {
        last = ime_session_key(session, ch as u32);
    }
    last
}

#[test]
fn practice_session_isolates_personal_dictionary_and_keeps_config() {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let root =
        std::env::temp_dir().join(format!("ime-ffi-practice-{}-{stamp}", std::process::id()));
    std::fs::create_dir_all(&root).unwrap();
    let config_path = root.join("config.toml");
    let config = c(config_path.to_str().unwrap());
    assert_eq!(ime_config_init(config.as_ptr()), OK);
    let key = c("input.full_width");
    let value = c("\"full\"");
    assert_eq!(ime_config_set(key.as_ptr(), value.as_ptr()), OK);

    let wubi_path = root.join("wubi.tsv");
    let chars_path = root.join("chars.tsv");
    let words_path = root.join("words.tsv");
    let dictionary_path = root.join("user-dictionary.tsv");
    std::fs::write(&wubi_path, "ab\t历史首项\t100\nab\t常选后项\t1\n").unwrap();
    std::fs::write(&chars_path, "ni\t你\t90\n").unwrap();
    std::fs::write(&words_path, "ni hao\t你好\t200\n").unwrap();
    std::fs::write(&dictionary_path, "# seed\nwubi\tab\t常选后项\t999\n").unwrap();
    let seed_bytes = std::fs::read(&dictionary_path).unwrap();

    let wubi = c(wubi_path.to_str().unwrap());
    let chars = c(chars_path.to_str().unwrap());
    let words = c(words_path.to_str().unwrap());

    let practice = ime_session_new_for_practice(wubi.as_ptr(), chars.as_ptr(), words.as_ptr());
    assert!(!practice.is_null());
    assert_eq!(ime_session_configure(practice), OK);
    assert_eq!(ime_session_configure(practice), OK);
    assert_eq!(ime_session_is_full_width(practice), 1, "配置选项仍生效");

    // Same-code user entry with 999 picks must be invisible in a practice session.
    assert_eq!(type_keys(practice, "ab"), 0);
    assert_eq!(candidate_text(practice, 0).as_deref(), Some("历史首项"));
    assert_eq!(ime_session_key(practice, '2' as u32), 1);
    let committed = ime_session_commit(practice);
    assert_eq!(commit_text(committed), "常选后项");
    assert_eq!(ime_session_configure(practice), OK);
    assert_eq!(ime_session_batch_learning(practice), OK);
    assert_eq!(ime_session_flush_learning(practice), OK);
    ime_session_focus_out(practice);
    assert_eq!(ime_session_dictionary_error(practice), OK);
    assert_eq!(
        std::fs::read(&dictionary_path).unwrap(),
        seed_bytes,
        "练习选词/刷盘/失焦不得改写个人词库"
    );

    let scheme = c("wubi");
    let code = c("ab");
    let text = c("常选后项");
    let export_path = root.join("export.tsv");
    let export = c(export_path.to_str().unwrap());
    let import_seed = c(dictionary_path.to_str().unwrap());
    assert_eq!(
        ime_session_dictionary_add(practice, scheme.as_ptr(), code.as_ptr(), text.as_ptr()),
        ERR_DISABLED
    );
    assert_eq!(
        ime_session_dictionary_remove(practice, scheme.as_ptr(), code.as_ptr(), text.as_ptr()),
        ERR_DISABLED
    );
    assert_eq!(
        ime_session_dictionary_export(practice, export.as_ptr()),
        ERR_DISABLED
    );
    assert_eq!(
        ime_session_dictionary_import(practice, import_seed.as_ptr()),
        ERR_DISABLED
    );
    assert!(!export_path.exists(), "禁用导出不得创建文件");
    let message = ime_session_dictionary_error_message(practice);
    assert!(!message.data.is_null());
    // SAFETY: the owned message is live until freed below.
    let message_text = unsafe { CStr::from_ptr(message.data) }
        .to_string_lossy()
        .into_owned();
    ime_string_free(message);
    assert!(
        message_text.contains("练习"),
        "禁用错误应提供明确提示：{message_text}"
    );
    assert_eq!(std::fs::read(&dictionary_path).unwrap(), seed_bytes);

    assert_eq!(
        ime_session_dictionary_add(
            std::ptr::null_mut(),
            scheme.as_ptr(),
            code.as_ptr(),
            text.as_ptr()
        ),
        ERR_NULL
    );
    assert!(
        ime_session_new_for_practice(std::ptr::null(), chars.as_ptr(), words.as_ptr()).is_null()
    );
    let missing = c("/nonexistent/practice-wubi.tsv");
    assert!(
        ime_session_new_for_practice(missing.as_ptr(), chars.as_ptr(), words.as_ptr()).is_null()
    );
    ime_session_free(practice);
    assert_eq!(std::fs::read(&dictionary_path).unwrap(), seed_bytes);

    // Positive control: an ordinary session reads and writes the same personal dictionary.
    let ordinary = ime_session_new_with_data(wubi.as_ptr(), chars.as_ptr(), words.as_ptr());
    assert!(!ordinary.is_null());
    assert_eq!(ime_session_configure(ordinary), OK);
    assert_eq!(type_keys(ordinary, "ab"), 0);
    assert_eq!(
        candidate_text(ordinary, 0).as_deref(),
        Some("常选后项"),
        "普通会话应读到预置个人词库"
    );
    assert_eq!(ime_session_key(ordinary, ' ' as u32), 1);
    let committed = ime_session_commit(ordinary);
    assert_eq!(commit_text(committed), "常选后项");
    ime_session_focus_out(ordinary);
    ime_session_free(ordinary);
    assert_ne!(
        std::fs::read(&dictionary_path).unwrap(),
        seed_bytes,
        "普通会话应能学习并写回词库"
    );

    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn practice_session_selects_without_personal_dictionary_files() {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let root =
        std::env::temp_dir().join(format!("ime-ffi-practice2-{}-{stamp}", std::process::id()));
    std::fs::create_dir_all(&root).unwrap();
    let wubi_path = root.join("wubi.tsv");
    let chars_path = root.join("chars.tsv");
    std::fs::write(&wubi_path, "ab\t甲\t100\nab\t乙\t90\n").unwrap();
    std::fs::write(&chars_path, "ni\t你\t90\n").unwrap();
    let wubi = c(wubi_path.to_str().unwrap());
    let chars = c(chars_path.to_str().unwrap());
    let practice = ime_session_new_for_practice(wubi.as_ptr(), chars.as_ptr(), std::ptr::null());
    assert!(!practice.is_null());
    assert_eq!(type_keys(practice, "ab"), 0);
    assert_eq!(candidate_text(practice, 0).as_deref(), Some("甲"));
    assert_eq!(ime_session_key(practice, '2' as u32), 1);
    let committed = ime_session_commit(practice);
    assert_eq!(commit_text(committed), "乙");
    ime_session_focus_out(practice);
    ime_session_free(practice);
    assert!(
        !root.join("user-dictionary.tsv").exists(),
        "练习会话未写个人词库"
    );
    let _ = std::fs::remove_dir_all(&root);
}
