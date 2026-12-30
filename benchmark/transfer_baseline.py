"""Engineering baseline for the frozen transfer sample list (T-LOOP-03).

Runs the isolated release engine through two independent replay processes,
checks target reachability/auto-commit and key costs, and summarizes results.
Never touches the user's installed IME, configuration, or dictionaries.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path
import platform
import statistics
import subprocess
import sys
import tempfile

import transfer_samples
from suite import DATA, HERE, sha

ROOT = HERE.parent
SAMPLE = ROOT / transfer_samples.DEFAULT_OUT
ENGINE = HERE / "out/engine"
REPLAY = HERE / "out/transfer-replay"
BASELINE_COMMIT = "aaa1c20"

PUNCTUATION_KEYS = {
    "。": ".", "，": ",", "？": "?", "！": "!", "；": ";", "：": ":",
    "、": "\\", "（": "(", "）": ")", "“": '"', "”": '"', "‘": "'",
    "’": "'", "《": "<", "》": ">", "—": "-", "…": "^",
}


def load_sample(path=SAMPLE):
    sample = json.loads(Path(path).read_text(encoding="utf-8"))
    transfer_samples.validate_samples(sample)
    return sample


def context_tokens(text, by_char):
    tokens = []
    for char in text:
        if char in by_char:
            tokens.append(by_char[char]["code"])
        elif char in PUNCTUATION_KEYS:
            tokens.append(PUNCTUATION_KEYS[char])
        else:
            raise ValueError(f"语境含未登记字符：{char!r}")
    return tokens


def sample_items(sample, b0_rows=None):
    """Flatten frozen sample into replay items without personal identifiers."""
    if b0_rows is None:
        b0_rows = transfer_samples.parse_b0(ROOT / transfer_samples.B0)
    by_char = {row["char"]: row for row in b0_rows}
    items = []
    for arm in ("A", "B"):
        group = sample["groups"][arm]
        for anchor in group["anchors"]:
            items.append({
                "arm": arm, "bucket": "anchor", "occasion": None,
                "target": anchor["char"], "code": anchor["code"],
                "char_codes": [anchor["code"]],
            })
        for word in group["words"]:
            items.append({
                "arm": arm, "bucket": "word", "occasion": None,
                "target": word["text"], "code": word["code"],
                "char_codes": word["char_codes"],
            })
        for occasion in transfer_samples.OCCASIONS:
            entry = group["occasions"][occasion]
            for item in entry["new_chars"]:
                items.append({
                    "arm": arm, "bucket": "new", "occasion": occasion,
                    "target": item["char"], "code": item["code"],
                    "char_codes": [item["code"]],
                })
            for context in entry["contexts"]:
                text = context["text"]
                if context["source"] == "core-word":
                    code = context["code"]
                    char_codes = context["char_codes"]
                else:
                    code = None
                    char_codes = context_tokens(text, by_char)
                items.append({
                    "arm": arm, "bucket": "context", "occasion": occasion,
                    "target": text, "code": code, "char_codes": char_codes,
                })
    return items


def engine_queries(items):
    """Queries for reachability and auto-commit, one per code/target need."""
    queries = []
    seen = set()
    for item in items:
        if item["code"]:
            key = (item["code"], item["target"])
            if key not in seen:
                seen.add(key)
                queries.append(key)
        elif item["bucket"] == "context":
            # Every component must be reachable; punctuation keys are verified too.
            by_char = {row["char"]: row for row in transfer_samples.parse_b0(
                ROOT / transfer_samples.B0)}
            tokens = context_tokens(item["target"], by_char)
            for char, token in zip(item["target"], tokens):
                key = (token, char if char not in PUNCTUATION_KEYS else char)
                if key not in seen:
                    seen.add(key)
                    queries.append(key)
    return queries


def run_engine_queries(queries):
    if not queries:
        return {}
    with tempfile.TemporaryDirectory(prefix="ime-transfer-") as tmp:
        config = Path(tmp) / "config.toml"
        payload = "".join(f"mixed\t{keys}\t{target}\n" for keys, target in queries)
        result = subprocess.run(
            [str(ENGINE), str(config), str(DATA)],
            input=payload, capture_output=True, text=True, check=True,
        )
        lines = result.stdout.splitlines()[1:]
        if len(lines) != len(queries):
            raise ValueError("引擎查询被截断")
        output = {}
        for (keys, target), line in zip(queries, lines):
            fields = line.split("\t")
            if len(fields) != 3:
                raise ValueError("引擎输出格式错误")
            rank, committed, _timing = fields
            rank = int(rank)
            committed = bool(int(committed))
            output[(keys, target)] = {
                "rank": rank,
                "reachable": rank > 0,
                "auto_commit": bool(rank == 1 and committed),
            }
        return output


def ensure_replay():
    sources = [HERE / "transfer_replay.swift", ROOT / "target/release/libime_ffi.a"]
    missing = [path for path in sources if not path.is_file()]
    if missing:
        raise RuntimeError("缺少回放构建输入；先运行 make benchmark-build：" +
                           ", ".join(str(p) for p in missing))
    if REPLAY.is_file() and all(REPLAY.stat().st_mtime >= p.stat().st_mtime for p in sources):
        return
    subprocess.run([
        "swiftc", "-O", "-warnings-as-errors",
        "-I", str(ROOT / "crates/ime-ffi/include"),
        str(HERE / "transfer_replay.swift"), str(ROOT / "target/release/libime_ffi.a"),
        "-o", str(REPLAY),
    ], check=True)


def run_replay(items):
    rows = []
    for item in items:
        rows.append(f"{item['code'] or ''}\t{','.join(item['char_codes'])}\t{item['target']}\n")
    run = subprocess.run(
        [str(REPLAY), str(DATA / "wubi86-core.tsv"), str(DATA)],
        input="".join(rows), capture_output=True, text=True, check=True,
    )
    lines = run.stdout.splitlines()
    if len(lines) != len(items):
        raise ValueError("回放输出条数不符")
    output = []
    for line in lines:
        values = tuple(map(int, line.split()))
        if len(values) != 6:
            raise ValueError("回放输出格式错误")
        direct_ok, direct_keys, spell_ok, spell_keys, recovery_ok, recovery_keys = values
        output.append({
            "direct_ok": bool(direct_ok), "direct_keys": direct_keys,
            "spell_ok": bool(spell_ok), "spell_keys": spell_keys,
            "recovery_ok": bool(recovery_ok), "recovery_keys": recovery_keys,
        })
    return output


def summarize(items, engine_results, replay_results):
    per_bucket = defaultdict(lambda: {
        "items": 0, "reachable": 0, "auto_commit": 0, "direct": 0,
        "recovery_complete": 0, "spell_complete": 0,
        "recovery_keys": [], "spell_keys": [],
    })
    details = []
    for item, replay in zip(items, replay_results):
        if item["code"]:
            engine = engine_results[(item["code"], item["target"])]
            reachable = engine["reachable"]
            auto = engine["auto_commit"]
            rank = engine["rank"]
        else:
            # Context sentences: all component/tokens must be reachable.
            by_char = {row["char"]: row for row in transfer_samples.parse_b0(
                ROOT / transfer_samples.B0)}
            tokens = context_tokens(item["target"], by_char)
            checks = []
            for char, token in zip(item["target"], tokens):
                checks.append(engine_results[(token, char)])
            reachable = all(check["reachable"] for check in checks)
            auto = None
            rank = None
        strategy_cost = replay["recovery_keys"]
        recovery_ok = replay["recovery_ok"]
        spell_ok = replay["spell_ok"]
        summary = per_bucket[(item["arm"], item["bucket"])]
        summary["items"] += 1
        summary["reachable"] += int(reachable)
        summary["auto_commit"] += int(bool(auto))
        summary["direct"] += int(replay["direct_ok"])
        summary["recovery_complete"] += int(recovery_ok)
        summary["spell_complete"] += int(spell_ok)
        if strategy_cost > 0:
            summary["recovery_keys"].append(strategy_cost)
        if replay["spell_keys"] > 0:
            summary["spell_keys"].append(replay["spell_keys"])
        details.append({
            "arm": item["arm"], "bucket": item["bucket"],
            "occasion": item["occasion"], "target": item["target"],
            "code": item["code"], "rank": rank, "reachable": reachable,
            "auto_commit": auto, "direct_ok": replay["direct_ok"],
            "direct_keys": replay["direct_keys"],
            "spell_ok": replay["spell_ok"], "spell_keys": replay["spell_keys"],
            "recovery_ok": replay["recovery_ok"],
            "recovery_keys": replay["recovery_keys"],
        })
    by_arm_bucket = {}
    for key in sorted(per_bucket):
        value = per_bucket[key]
        by_arm_bucket[f"{key[0]}/{key[1]}"] = {
            **{name: value[name] for name in (
                "items", "reachable", "auto_commit", "direct",
                "recovery_complete", "spell_complete")},
            "recovery_median_keys": (statistics.median(value["recovery_keys"])
                                     if value["recovery_keys"] else None),
            "recovery_total_keys": sum(value["recovery_keys"]),
            "spell_median_keys": (statistics.median(value["spell_keys"])
                                  if value["spell_keys"] else None),
            "spell_total_keys": sum(value["spell_keys"]),
        }
    totals = {
        "items": len(details),
        "reachable": sum(1 for row in details if row["reachable"]),
        "recovery_complete": sum(1 for row in details if row["recovery_ok"]),
        "spell_complete": sum(1 for row in details if row["spell_ok"]),
    }
    return {
        "totals": totals,
        "by_arm_bucket": by_arm_bucket,
        "details": details,
    }


def git_product_diff():
    result = subprocess.run([
        "git", "diff", "--name-only", BASELINE_COMMIT, "--",
        "crates", "Cargo.toml", "Cargo.lock", "rust-toolchain.toml",
        "data/generated", "data/learning", "data/sources",
        "benchmark/main.swift", "Makefile",
    ], cwd=ROOT, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError("无法检查基线提交差异：" + result.stderr.strip())
    return [line for line in result.stdout.splitlines() if line.strip()]


def one_run(items):
    ensure_replay()
    queries = engine_queries(items)
    engine_results = run_engine_queries(queries)
    replay_results = run_replay(items)
    return summarize(items, engine_results, replay_results)


def run_baseline(sample_path=SAMPLE):
    sample = load_sample(sample_path)
    items = sample_items(sample)
    diff = git_product_diff()
    if diff:
        raise RuntimeError(
            "当前构建输入与 " + BASELINE_COMMIT + " 存在差异；请在只读归档副本中构建基线：" +
            ", ".join(diff[:10]))
    if not ENGINE.is_file():
        raise RuntimeError("缺少 benchmark/out/engine；先运行 make benchmark-build")
    first = one_run(items)
    second = one_run(items)
    identical = first["details"] == second["details"] and \
        first["by_arm_bucket"] == second["by_arm_bucket"] and \
        first["totals"] == second["totals"]
    report = {
        "schema": "transfer-baseline-v1",
        "protocol": sample["protocol"],
        "baseline_commit": BASELINE_COMMIT,
        "baseline_source_zero_diff": True,
        "sample_sha256": sha(sample_path),
        "sample_counts": sample["counts"],
        "engine_sha256": sha(ENGINE),
        "core_table_sha256": sha(DATA / "wubi86-core.tsv"),
        "b0_sha256": sha(DATA / "B0-runtime.tsv"),
        "environment": {
            "platform": platform.platform(),
            "machine": platform.machine(),
            "python": platform.python_version(),
            "engine": "benchmark/main.swift mixed/page7",
            "mode": "mixed",
            "page_size": 7,
            "private_root": "tempfile.TemporaryDirectory per query/replay",
        },
        "gaps": sample["exclusions"]["gaps"],
        "runs": 2,
        "identical": identical,
        "totals": first["totals"],
        "by_arm_bucket": first["by_arm_bucket"],
        "details": first["details"],
    }
    if not identical:
        raise RuntimeError("两次独立回放结果不一致")
    return report


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--sample", type=Path, default=SAMPLE)
    parser.add_argument("--out", type=Path, default=HERE / "out/transfer-baseline.json")
    args = parser.parse_args(argv)
    report = run_baseline(args.sample)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    print(json.dumps({
        "sample_sha256": report["sample_sha256"],
        "identical": report["identical"],
        "totals": report["totals"],
        "by_arm_bucket": report["by_arm_bucket"],
    }, ensure_ascii=False, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
