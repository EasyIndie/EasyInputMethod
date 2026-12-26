"""Summarize one isolated performance probe run, including incomplete rounds."""
import json
import math
from pathlib import Path
import re
import statistics
import sys

out, threshold, rss_limit, footprint_hard, base_kb = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), int(sys.argv[5] or 0)
spread_warn = float(sys.argv[6])
cold_uptime = float(sys.argv[7])
latencies, cold, mismatched, invalid, missing_events, unreadable = [], [], 0, 0, 0, 0
source, expected = sys.argv[8], int(sys.argv[9])
by_segment, first = {}, {}
round_files = sorted(Path(out).glob("round-*.json"))
total_rounds = len(round_files)
for path in round_files:
    segment = re.match(r"round-(.+)-[0-9]+\.json$", path.name)
    segment = segment.group(1) if segment else "unknown"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        unreadable += 1
        continue
    if not isinstance(data, dict):
        invalid += 1
        continue
    if data.get("current_source") != source:
        mismatched += 1
        continue
    # 报告229：输入上下文没接上 IME 时，测到的只是 ASCII 直通延迟，不是输入法往返；
    # 这种 round 一律丢弃，不能拿来判 PASS（曾因此报出假的 p95 7.19ms）。
    if data.get("has_non_ascii") is not True or type(data.get("keys_seen")) is not int or data["keys_seen"] <= 0:
        invalid += 1
        continue
    events = data.get("events")
    if (not isinstance(events, list) or len(events) < 2
            or any(not isinstance(e, dict) or type(e.get("ms")) not in (int, float)
                   or not math.isfinite(e["ms"]) or e["ms"] < 0 for e in events)):
        missing_events += 1
        continue
    first.setdefault(segment, []).append(events[0]["ms"])
    # 报告233：慢样本全部集中在"新窗口的第一个键"（输入上下文首次建立 + 首帧候选），
    # 与稳定态键入是两件事，必须分开算，否则 p95 由每轮 1/16 的冷样本决定。
    cold.append(events[0]["ms"])
    latencies.extend(e["ms"] for e in events[1:])
    by_segment.setdefault(segment, []).extend(e["ms"] for e in events[1:])

def distribution(values):
    ordered = sorted(values)
    def pct(fraction):
        return ordered[round(fraction * (len(ordered) - 1))] if ordered else None
    return {"p50": pct(.50), "p95": pct(.95), "p99": pct(.99), "max": pct(1), "count": len(values)}


def metrics(values):
    stats = distribution(values)
    return {k + "_ms": stats[k] for k in ("p50", "p95", "p99", "max")}


try:
    with open(out + "/net.csv", encoding="utf-8") as f:
        samples = [int(row.split(",")[1]) for row in f if row.strip()]
except (OSError, IndexError, ValueError):
    samples = []
conns = max(samples, default=None)
steady_kb = int(open(out + "/steady-rss-kb", encoding="utf-8").read().strip() or 0)
steady_mb = round(steady_kb / 1024, 1)
base_mb = round(base_kb / 1024, 1)
growth_mb = round(steady_mb - base_mb, 1)
def to_mb(raw):
    match = re.match(r"([0-9.]+)([KMG]?)", (raw or "").strip())
    if not match:
        return None
    return round(float(match.group(1)) / {"": 1048576, "K": 1024, "M": 1, "G": 1024}[match.group(2)], 1)

# ADR-385：门禁看中位数；单次采样会被页回收/首次触页带偏（报告 325 里同一二进制 35.9–57.3 MiB）。
fp_samples = [mb for mb in (to_mb(line) for line in
                            open(out + "/footprint-samples-mb", encoding="utf-8").read().split()
                            if line.strip()) if mb is not None]
if not fp_samples:
    fp_samples = [mb for mb in [to_mb(open(out + "/steady-footprint", encoding="utf-8").read())] if mb is not None]
steady_fp = round(statistics.median(fp_samples), 1) if fp_samples else 0.0
fp_spread = round(max(fp_samples) - min(fp_samples), 1) if len(fp_samples) > 1 else 0.0
try:
    host_uptime = float(open(out + "/host-uptime-s", encoding="utf-8").read().strip() or 0)
except (OSError, ValueError):
    host_uptime = 0.0
# ADR-385：绝对 footprint 只在冷启动窗口里可比；超出窗口（长时间使用、练习已物化）只作参考。
footprint_cold = host_uptime <= cold_uptime
summary = {
    **metrics(latencies),
    "keys": len(latencies) + len(cold),
    "steady_keys": len(latencies),
    "cold_first_key_ms": distribution(cold),
    "missing_events_rounds": missing_events,
    "baseline_rss_mb": base_mb, "steady_rss_mb": steady_mb, "rss_growth_mb": growth_mb,
    "max_connections": conns,
    "source_mismatch_rounds": mismatched,
    "segments": {name: {"keys": len(values), **metrics(values), "cold_first_key_ms": distribution(first[name])}
                 for name, values in sorted(by_segment.items())},
    "footprint_steady_mb": steady_fp,
    "footprint_samples_mb": fp_samples,
    "footprint_spread_mb": fp_spread,
    "footprint_unstable": fp_spread > spread_warn,
    "host_uptime_s": round(host_uptime, 1),
    "footprint_cold_baseline": footprint_cold,
    "thresholds": {"p95_ms": threshold, "rss_growth_mb": rss_limit, "footprint_hard_mb": footprint_hard,
                   "footprint_spread_warn_mb": spread_warn, "footprint_cold_uptime_s": cold_uptime},
}
# 门禁只看稳定态（ADR-307）；冷首键单独记录，不参与 PASS/FAIL，但要保证确实采到样本。
# ADR-385：footprint 判中位数；抖动只做标注，不单独判失败（heap live 仍是硬门禁，ADR-338/379）。
# 冷启动窗口内才拿绝对值判 FAIL；超窗（宿主已长时间使用）改为参考值并说明，避免「用得越久越必失败」。
footprint_ok = (steady_fp > 0 and steady_fp <= footprint_hard) if footprint_cold else True
ok = (bool(latencies) and summary["p95_ms"] <= threshold and len(cold) > 0
      and footprint_ok and conns == 0 and mismatched == 0)
summary["invalid_rounds"] = invalid
summary["unreadable_rounds"] = unreadable
if (not latencies or total_rounds != expected or unreadable or invalid or missing_events
        or mismatched or not samples or min(samples) < 0 or steady_fp <= 0 or steady_kb <= 0 or base_kb <= 0):
    summary["result"] = "BLOCKED"
    summary["reason"] = "输入源、轮次、按键事件或资源采样不完整"
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))
    raise SystemExit(78)
notes = []
if summary["footprint_unstable"]:
    notes.append(f"采样离散 {fp_spread} MiB（阈值 {spread_warn}）：本次 footprint 只可作粗粒度参考")
if not footprint_cold:
    notes.append(f"宿主已运行 {round(host_uptime)} s > {round(cold_uptime)} s："
                 f"footprint {steady_fp} MiB 只作参考，绝对值 FAIL 仅限冷启动窗口（ADR-385）")
if notes:
    summary["footprint_note"] = "；".join(notes)
summary["result"] = "PASS" if ok else "FAIL"
print(json.dumps(summary, ensure_ascii=False, sort_keys=True))
raise SystemExit(0 if ok else 1)
