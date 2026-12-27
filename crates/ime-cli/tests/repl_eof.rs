//! Closed pipes must terminate the REPL without producing an unbounded prompt stream.
use std::io::{Read, Write};
use std::process::{Command, Stdio};

#[test]
fn blank_line_continues_but_eof_exits() {
    let config = std::env::temp_dir().join(format!("ime-cli-eof-{}.toml", std::process::id()));
    assert!(!config.exists());
    let mut child = Command::new(env!("CARGO_BIN_EXE_ime-cli"))
        .arg("--config")
        .arg(&config)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(b"\n").unwrap();
    let mut output = Vec::new();
    child
        .stdout
        .as_mut()
        .unwrap()
        .take(8192)
        .read_to_end(&mut output)
        .unwrap();
    if output.len() == 8192 {
        let _ = child.kill();
    }
    let status = child.wait().unwrap();
    assert!(status.success());
    let output = String::from_utf8(output).unwrap();
    assert_eq!(output.matches("mixed> ").count(), 2);
    assert!(output.ends_with("再见。\n"));
}
