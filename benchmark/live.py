"""Validate complete macOS client callback traces before aggregating."""
import argparse
import json
import math
import os
import subprocess
from pathlib import Path
from suite import PRODUCTS, ROOT, SAMPLES, command, quantile, rows, sha, write

PROBE = ROOT / "tools/macos-probe"


def scenarios(mode):
    singles = [(k, t) for group, k, t in rows(SAMPLES) if group == "jianma1"]
    if len(singles) != 25:
        raise ValueError("一级简码基线缺失")
    tasks = []
    for pos in range(0, 25, 5):
        chunk = singles[pos:pos+5]
        tasks.append(("".join(k+" " for k, t in chunk), "".join(t for k, t in chunk)))
    if mode == "mixed":
        tasks += [("nihao shijie .", "你好世界。"), ("wq xuexi nihao .", "你学习你好。")]
    return tasks


def validate(record, source, keys):
    events = record.get("events")
    if (record.get("current_source") != source or record.get("keys_seen") != len(keys)
            or not isinstance(events, list) or len(events) != len(keys)
            or not isinstance(record.get("text"), str)):
        raise ValueError("输入源、正文或回调不完整")
    for key, event in zip(keys, events):
        ms = event.get("ms")
        if (key != event.get("key") or type(ms) not in (int, float)
                or not math.isfinite(ms) or ms < 0):
            raise ValueError("键序或时间无效")
    return [e["ms"] for e in events]


def run(args):
    tasks = scenarios(args.mode)
    first, rest, errors = [], [], []
    info = dict(product=args.product, version=args.version, source=args.source,
                mode=args.mode, repeats=args.repeats, os=command("sw_vers", "-buildVersion"),
                head=command("git", "rev-parse", "HEAD"), client=sha(PROBE/"bin/imetype"),
                tasks=tasks, status="BLOCKED", hold_ms=120, interval_ms=250)
    write(args.out/"summary.json", info)
    for i in range(args.repeats * len(tasks)):
        keys, expected = tasks[i % len(tasks)]
        if f"current {args.source}" not in command(PROBE/"bin/tissrc", "list").splitlines():
            raise ValueError("输入源变化")
        data = json.loads(command(PROBE/"type-session.sh", keys, "--source", args.source,
                                  "--settle", "2", env=dict(os.environ, KEY_HOLD="120", KEY_INTERVAL="250")))
        write(args.out/f"round-{i}.json", data)
        times = validate(data, args.source, keys)
        first.append(times[0])
        rest.extend(times[1:])
        if data["text"] != expected:
            errors.append(i)
    total = len(first) + len(rest)
    info.update(status="MISMATCH" if errors else "COMPLETE", mismatches=errors, keys=total,
                tasks_passed=len(first)-len(errors), tasks_total=len(first),
                slow_over_100ms_per_10k=10000*sum(t > 100 for t in first+rest)/total,
                first_p95_ms=quantile(first,.95), steady_p95_ms=quantile(rest,.95),
                steady_p99_ms=quantile(rest,.99), maximum_ms=max(first+rest))
    write(args.out/"summary.json", info)
    print(info)
    return int(bool(errors))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("out", type=Path)
    parser.add_argument("product", choices=PRODUCTS)
    parser.add_argument("version")
    parser.add_argument("source")
    parser.add_argument("mode", choices=("wubi", "mixed"))
    parser.add_argument("repeats", type=int)
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("至少一轮")
    try:
        raise SystemExit(run(args))
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print("BLOCKED", error)
        raise SystemExit(78)
