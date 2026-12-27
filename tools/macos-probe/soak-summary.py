"""Check a single isolated soak run after host and input source restoration."""
import json
import math
from pathlib import Path
import statistics
import sys

LATENCY_LIMIT_MS = 40.0
COLD_SECONDS = 900
CHUNKS = {
    "wq nihao xuexi .": "你你好学习。",
    "nihao shijie .": "你好世界。",
    "wq xuexi nihao .": "你学习你好。",
    "zhongguo .": "中国。",
    "renmin .": "人民。",
    "shijian .": None,
}


def require(valid, reason):
    if not valid:
        raise ValueError(reason)


def percentile(values, fraction):
    return sorted(values)[int((len(values) - 1) * fraction + 0.5)]


def trend(values):
    tail = values[-max(1, len(values) // 4):]
    warm = values[len(values) // 4] if len(values) > 8 else values[0]
    return statistics.mean(tail), statistics.mean(tail) - warm


def summarize(out, source, rounds, duration, growth_limit, hard_limit):
    rows = (out / "rounds").read_text().splitlines()
    require(rounds == len(rows) == len(list(out.glob("round-*.json"))) and rounds > 0, "轮次不完整")
    p95s, first, continuing, errors = [], [], [], []
    chunks = list(CHUNKS)
    for i, row in enumerate(rows):
        keys, before, after = row.split("\t")
        require(keys == chunks[i % len(chunks)], f"第 {i} 轮样本错位")
        report = json.loads((out / f"round-{i}.json").read_text())
        require(isinstance(report, dict) and report.get("current_source") == source, f"第 {i} 轮输入源不符")
        events = report.get("events")
        require(report.get("keys_seen") == len(keys) and isinstance(events, list) and len(events) == len(keys),
                f"第 {i} 轮按键或回调不完整")
        values = []
        for key, event in zip(keys, events):
            require(isinstance(event, dict) and event.get("key") == key, f"第 {i} 轮按键错位")
            ms = event.get("ms")
            require(type(ms) in (float, int) and math.isfinite(ms) and ms >= 0, f"第 {i} 轮延迟无效")
            values.append(ms)
        first.append(values[0])
        continuing.extend(values[1:])
        p95s.append(percentile(values, .95))
        expected = CHUNKS[keys]
        allowed = [expected] if expected else [before + "。", after + "。"]
        if report.get("has_non_ascii") is not True or report.get("text") not in allowed:
            errors.append(i)

    net, rss, footprint, cold = [], [], [], []
    previous = 0
    for i, row in enumerate((out / "samples").read_text().splitlines()):
        t, age, connections, resident, fp = row.split()
        t, age, connections, resident = map(int, (t, age, connections, resident))
        require(0 <= t - previous <= 5 and age >= t and connections >= 0 and resident > 0, "资源采样无效或中断")
        previous = t
        net.append(connections)
        rss.append(resident / 1024)
        if i % 5 == 0:
            value = float(fp)
            require(math.isfinite(value) and value > 0, "内存采样无效")
            footprint.append(value)
            if age < COLD_SECONDS:
                cold.append(value)
    require(net and cold and previous >= duration - 5, "没有覆盖完整测试时段的采样")
    learned = (out / "learned.tsv").read_bytes()
    restarted = (out / "support/user-dictionary.tsv").read_bytes()
    entries = [line for line in learned.splitlines() if line and not line.startswith(b"#")]
    require(any(b"\tnihao\t" in line for line in entries), "未取得私有学习记录")
    steady, growth = trend(footprint)
    rss_avg, rss_growth = trend(rss)
    cold_steady, _ = trend(cold)
    latencies = first + continuing
    latency_median = statistics.median(p95s)
    ok = (not errors and max(net) == 0 and learned == restarted
          and growth <= growth_limit and cold_steady <= hard_limit and latency_median <= LATENCY_LIMIT_MS)
    return dict(result="PASS" if ok else "FAIL", rounds=rounds, ime_rounds=rounds - len(errors),
                mismatched_rounds=errors, truncated_rounds=0, keys=len(latencies), elapsed_s=previous,
                dict_before=0, dict_after_typing=len(learned.splitlines()), dict_after_restart=len(restarted.splitlines()),
                learned_delta=len(entries), dict_identical=learned == restarted,
                samples=len(net), max_connections=max(net), rss_first_mb=round(rss[0], 1),
                rss_peak_mb=round(max(rss), 1), rss_steady_mb=round(rss_avg, 1), rss_growth_mb=round(rss_growth, 1),
                rss_tail_avg_mb=round(rss_avg, 1), footprint_samples=len(footprint), footprint_gate="window",
                footprint_window_samples=len(cold), footprint_window_steady_mb=round(cold_steady, 2),
                footprint_first_mb=footprint[0], footprint_peak_mb=max(footprint), footprint_last_mb=footprint[-1],
                footprint_tail_delta_mb=round(footprint[-1] - footprint[len(footprint) // 2], 1),
                footprint_steady_mb=round(steady, 2), footprint_growth_mb=round(growth, 2),
                latency_rounds=len(p95s), latency_p95_median_ms=round(latency_median, 2),
                first_key_p95_ms=percentile(first, .95), first_key_max_ms=max(first),
                steady_p95_ms=percentile(continuing, .95), steady_p99_ms=percentile(continuing, .99),
                steady_max_ms=max(continuing),
                latency_p95_ms=percentile(latencies, .95), latency_p99_ms=percentile(latencies, .99),
                latency_max_ms=max(latencies), latency_slow_rounds=sum(p > 100 for p in p95s),
                thresholds=dict(growth_mb=growth_limit, footprint_hard_mb=hard_limit, latency_p95_median_ms=LATENCY_LIMIT_MS))


if __name__ == "__main__":
    _, folder, source, count, duration, growth, limit = sys.argv
    try:
        summary = summarize(Path(folder), source, int(count), int(duration), float(growth), float(limit))
    except (OSError, ValueError, OverflowError) as error:
        print(json.dumps({"result": "BLOCKED", "reason": str(error)}, ensure_ascii=False))
        sys.exit(78)
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))
    sys.exit(0 if summary["result"] == "PASS" else 1)
