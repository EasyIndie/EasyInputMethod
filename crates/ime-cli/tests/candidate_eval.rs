//! Compare the real CLI output, including each sample, so offsetting rank shifts cannot cancel out.
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn run(dir: &Path, args: &[&str]) -> String {
    let output = dir.join("report.json");
    let run = Command::new(env!("CARGO_BIN_EXE_ime-eval"))
        .current_dir(dir)
        .args(args)
        .arg("--json")
        .arg(&output)
        .output()
        .unwrap();
    assert!(
        run.status.success(),
        "{}",
        String::from_utf8_lossy(&run.stderr)
    );
    let actual = fs::read_to_string(&output).unwrap();
    fs::remove_file(output).unwrap();
    actual
}

#[test]
fn core_wubi_replay_matches_reviewed_baseline() {
    let root = root();
    let output = std::env::temp_dir().join(format!("ime-eval-core-{}", std::process::id()));
    fs::create_dir(&output).unwrap();
    let actual = run(
        &output,
        &[
            "--samples",
            root.join("tools/eval/samples.tsv").to_str().unwrap(),
            "--table",
            root.join("data/generated/wubi86-core.tsv")
                .to_str()
                .unwrap(),
        ],
    );
    fs::remove_dir(&output).unwrap();
    let baseline =
        std::fs::read_to_string(root.join("tools/eval/baselines/metrics-v2.json")).unwrap();
    let changes: Vec<_> = baseline
        .lines()
        .zip(actual.lines())
        .filter(|(a, b)| a != b)
        .map(|(a, b)| format!("- {a}\n+ {b}"))
        .collect();
    assert_eq!(
        baseline.lines().count(),
        actual.lines().count(),
        "评测样本或格式变化"
    );
    assert!(
        changes.is_empty(),
        "候选评测变化，请逐条核对（tools/eval/README.md）\n{}",
        changes.join("\n")
    );
}

#[test]
fn extended_eighth_candidate_needs_one_extra_key_on_seven_item_pages() {
    let dir = std::env::temp_dir().join(format!("ime-eval-page-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    // The complete four-letter group has no longer completions. Keep this CLI check fast.
    let table = fs::read_to_string(root().join("data/generated/wubi86-extended.tsv")).unwrap();
    let group = table
        .lines()
        .filter(|row| row.starts_with("iujg\t"))
        .collect::<Vec<_>>()
        .join("\n");
    fs::write(dir.join("table.tsv"), group).unwrap();
    fs::write(dir.join("samples.tsv"), "word34\tiujg\t没问题\n").unwrap();
    let mut args = vec!["--table", "table.tsv", "--samples", "samples.tsv"];
    let seven = run(&dir, &args);
    args.extend(["--page-size", "9"]);
    let nine = run(&dir, &args);
    fs::remove_dir_all(&dir).unwrap();
    assert!(seven.contains(r#""没问题", "hit", [7], 6, 1]"#), "{seven}");
    assert!(nine.contains(r#""没问题", "hit", [7], 5, 0]"#), "{nine}");
}
