#!/usr/bin/env python3
"""用合成记录演练 T-LOOP-01 计分器（T-LOOP-19）；不读取或输出任何个人数据。"""
from __future__ import annotations
import json
from transfer import evaluate


def record(pair, stratum, arm, first, time, allocated=2, success=1, status="ok"):
    return {
        "pair": pair, "stratum": stratum, "arm": arm, "train": arm,
        "first": first, "time": time, "bucket": "context",
        "allocated": allocated, "success": success,
        "timeouts": 0, "duration_s": 10.0 if allocated else 0.0,
        "status": status,
    }


def rehearse():
    rows = [
        # novice: A 有净收益，B 对照；配对完整
        record(101, "novice", "A", "A", "T0", 2, 1),
        record(101, "novice", "A", "A", "T2", 2, 2),
        record(102, "novice", "B", "B", "T0", 2, 1),
        record(102, "novice", "B", "B", "T2", 2, 1),
        # experienced: A 缺少 T2；B 主动退出（不得补零）
        record(201, "experienced", "A", "A", "T0", 2, 1),
        record(202, "experienced", "B", "B", "T0", 0, 0, status="exit"),
    ]
    report = evaluate(rows)
    assert report["strata"]["novice"]["sample_count"] == 2
    assert report["strata"]["novice"]["pairable"] == {"A": 1, "B": 1}
    assert report["strata"]["novice"]["net_change_pp"] == 50.0
    assert report["strata"]["experienced"]["net_change_pp"] is None
    assert report["strata"]["experienced"]["excluded"].get("missing_T2") == 1
    assert report["strata"]["experienced"]["excluded"].get("exit") == 1
    text = json.dumps(report, ensure_ascii=False, sort_keys=True)
    assert '"pair"' not in text and "101" not in text
    return report


if __name__ == "__main__":
    print(json.dumps(rehearse(), ensure_ascii=False, indent=2, sort_keys=True))
