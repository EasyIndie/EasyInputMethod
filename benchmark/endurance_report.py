"""Summarize one complete five-product sustained-input batch."""
import json
import statistics
import sys
from pathlib import Path

from batch import SOURCES, endurance_tasks
from panel_report import latency
from suite import quantile


def distribution(values):
    ordered = sorted(values)
    if not ordered:
        raise ValueError("样本为空")
    return dict(n=len(ordered), median=round(statistics.median(ordered), 3),
                p95=round(quantile(ordered, .95), 3), p99=round(quantile(ordered, .99), 3),
                maximum=round(ordered[-1], 3))


def summarize_samples(samples):
    if len(samples) < 10:
        raise ValueError("资源采样过少")
    points = [float(s["t"]) for s in samples]
    if any(b <= a for a, b in zip(points, points[1:])):
        raise ValueError("资源采样时间不单调")
    fields = ("user_ns", "system_ns", "energy_nj", "idle_wakeups", "interrupt_wakeups",
              "disk_bytes_written", "footprint_bytes")
    for sample in samples:
        data = sample["rusage"]
        if any(not isinstance(data.get(key), int) or data[key] < 0 for key in fields):
            raise ValueError("资源计数无效")
    first, last = samples[0]["rusage"], samples[-1]["rusage"]
    deltas = {}
    for key in ("user_ns", "system_ns", "energy_nj", "idle_wakeups", "interrupt_wakeups",
                "disk_bytes_written"):
        delta = last[key] - first[key]
        if delta < 0:
            raise ValueError("资源计数回退")
        deltas[key] = delta
    footprint = [s["rusage"]["footprint_bytes"] / 1048576 for s in samples]
    return dict(
        duration_s=round(points[-1] - points[0], 2),
        samples=len(samples),
        footprint_start_mib=round(footprint[0], 2),
        footprint_end_mib=round(footprint[-1], 2),
        footprint_median_mib=round(statistics.median(footprint), 2),
        footprint_peak_mib=round(max(footprint), 2),
        footprint_growth_mib=round(footprint[-1] - footprint[0], 2),
        cpu_s=round((deltas["user_ns"] + deltas["system_ns"]) / 1e9, 3),
        energy_j=round(deltas["energy_nj"] / 1e9, 3),
        idle_wakeups=deltas["idle_wakeups"],
        interrupt_wakeups=deltas["interrupt_wakeups"],
        disk_written_bytes=deltas["disk_bytes_written"],
    )


def report(folder):
    study = json.loads((folder / "study.json").read_text())
    tasks = endurance_tasks()
    if (study.get("schema") != 8 or study.get("status") != "COMPLETE" or not study.get("restored")
            or not study["baseline"]["boot"] or study["sources"] != SOURCES
            or study["tasks"] != [list(t) for t in tasks]
            or study["orders"] != [list(SOURCES)]):
        raise ValueError("批次不完整或协议不符")
    results = {}
    for index, (product, source) in enumerate(SOURCES.items()):
        warm = json.loads((folder / f"0-{product}-warm.json").read_text())
        record = warm["record"]
        if (record.get("current_source") != source or record.get("keys_seen") != 6
                or warm.get("expected") != tasks[0][2]):
            raise ValueError("预热记录不符")
        if record.get("text") != tasks[0][2] or record.get("marked_at_end"):
            results[product] = dict(blocked=True, warm_text=record.get("text"))
            continue
        item = json.loads((folder / f"0-{product}-soak.json").read_text())
        keys = item["keys"]
        record = item["record"]
        if (item.get("product") != product or item.get("round") != 0 or item.get("label") != "soak"
                or item.get("keys") != tasks[1][1] or item.get("expected") != tasks[1][2]
                or item.get("source") != source
                or record.get("current_source") != source
                or record.get("keys_seen") != len(keys)
                or record.get("thermal_state") != 0):
            raise ValueError("持续输入记录身份或键数不符")
        if item.get("host", {}).get("pid") != study["hosts"][product]["pid"]:
            raise ValueError("宿主身份变化")
        passed = record.get("text") == item["expected"] and not record.get("marked_at_end")
        groups = latency(record, keys)
        spaces = groups["space"]
        half = len(spaces) // 2
        summary = dict(passed=passed, keys=len(keys),
                       text_ok=record.get("text") == item["expected"],
                       marked_at_end=record.get("marked_at_end"),
                       letter=distribution(groups.get("marked", [])),
                       space_commit=distribution(spaces),
                       space_first=distribution(groups["space_first"]),
                       space_first_half=round(statistics.median(spaces[:half]), 3),
                       space_second_half=round(statistics.median(spaces[half:]), 3),
                       samples=summarize_samples(item["samples"]))
        results[product] = summary
    return dict(results=results)


if __name__ == "__main__":
    print(json.dumps(report(Path(sys.argv[1])), ensure_ascii=False, indent=2))
