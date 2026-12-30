"""Transfer evaluation v1: pure aggregation for identity-free paired records.

Only synthetic fixtures are used in T-LOOP-01. This module never reads the
application directory, user dictionaries, or any free text.
"""
from collections import Counter, defaultdict
from fractions import Fraction
import json
import math
import sys

PROTOCOL = "transfer-v1"
STRATA = ("novice", "experienced")
ARMS = ("A", "B")
TIMES = ("T0", "T1", "T2", "T3")
BUCKETS = ("anchor", "word", "new", "context")
STATUSES = ("ok", "exit", "lost", "invalid")

# Fixed allocation orders from M2 design section 6: (training arm, first-test arm).
ALLOCATION_ORDERS = {
    ("A", "A"): "train-A-first-A",
    ("B", "B"): "train-B-first-B",
    ("A", "B"): "train-A-first-B",
    ("B", "A"): "train-B-first-A",
}

# Fixed protocol limits used by the assessor and validators.
ITEM_LIMITS_SECONDS = {"char": 30, "word": 45, "phrase": 90}
SESSION_LIMIT_SECONDS = 480
REST_SECONDS = 300
T2_WINDOW_SECONDS = (24 * 3600, 48 * 3600)
T3_WINDOW_SECONDS = (6 * 86400, 8 * 86400)
MAX_ITEM_SECONDS = max(ITEM_LIMITS_SECONDS.values())

RECORD_FIELDS = (
    "pair", "stratum", "arm", "train", "first", "time", "bucket",
    "allocated", "success", "timeouts", "duration_s", "status",
)


def _integer(value, name):
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValueError(f"{name} 必须是整数")
    return value


def _record(raw):
    if not isinstance(raw, dict):
        raise ValueError("记录必须是对象")
    missing = [key for key in RECORD_FIELDS if key not in raw]
    if missing:
        raise ValueError("记录缺少字段：" + ",".join(missing))
    extra = sorted(set(raw) - set(RECORD_FIELDS))
    if extra:
        raise ValueError("记录包含未登记字段：" + ",".join(extra))

    pair = _integer(raw["pair"], "pair")
    if pair < 1:
        raise ValueError("pair 必须为正整数")
    stratum = raw["stratum"]
    if stratum not in STRATA:
        raise ValueError(f"未知分层：{stratum!r}")
    arm = raw["arm"]
    train = raw["train"]
    first = raw["first"]
    if arm not in ARMS or train not in ARMS or first not in ARMS:
        raise ValueError("arm/train/first 必须是 A 或 B")
    if (train, first) not in ALLOCATION_ORDERS:
        raise ValueError("未知分配次序")
    if arm != train:
        raise ValueError("arm 必须等于训练组")
    time = raw["time"]
    if time not in TIMES:
        raise ValueError(f"未知时点：{time!r}")
    bucket = raw["bucket"]
    if bucket not in BUCKETS:
        raise ValueError(f"未知题桶：{bucket!r}")

    allocated = _integer(raw["allocated"], "allocated")
    success = _integer(raw["success"], "success")
    timeouts = _integer(raw["timeouts"], "timeouts")
    if allocated < 0 or success < 0 or timeouts < 0:
        raise ValueError("计数不能为负")
    if success > allocated:
        raise ValueError("成功数超过分配题数")
    if timeouts > allocated - success:
        raise ValueError("超时数超过未成功题数")
    duration = raw["duration_s"]
    if isinstance(duration, bool) or not isinstance(duration, (int, float)):
        raise ValueError("duration_s 必须是数字")
    duration = float(duration)
    if not math.isfinite(duration) or duration < 0:
        raise ValueError("duration_s 必须是非负有限数")
    if duration > allocated * MAX_ITEM_SECONDS:
        raise ValueError("duration_s 超过封顶时限")
    status = raw["status"]
    if status not in STATUSES:
        raise ValueError(f"未知状态：{status!r}")
    if status != "ok" and success:
        raise ValueError("退出/失访/无效记录不能计成功")

    return {
        "pair": pair, "stratum": stratum, "arm": arm, "train": train,
        "first": first, "time": time, "bucket": bucket,
        "allocated": allocated, "success": success, "timeouts": timeouts,
        "duration_s": duration, "status": status,
    }


def validate(records):
    """Validate records and reject duplicates or inconsistent assignments."""
    if not isinstance(records, list):
        raise ValueError("输入必须是记录列表")
    seen = set()
    assignments = {}
    checked = []
    for raw in records:
        row = _record(raw)
        key = (row["pair"], row["arm"], row["time"], row["bucket"])
        if key in seen:
            raise ValueError("主键重复")
        seen.add(key)
        pair = row["pair"]
        assignment = (row["stratum"], row["arm"], row["train"], row["first"])
        if pair in assignments and assignments[pair] != assignment:
            raise ValueError(f"同一 pair 分配不一致：{pair}")
        assignments[pair] = assignment
        checked.append(row)
    return checked


def _percentage_points(value):
    if value is None:
        return None
    return round(float(value * 100), 2)


def _distribution(values):
    if not values:
        return {"median": None, "min": None, "max": None}
    ordered = sorted(values)
    mid = len(ordered) // 2
    if len(ordered) % 2:
        median = ordered[mid]
    else:
        median = (ordered[mid - 1] + ordered[mid]) / 2
    return {
        "median": _percentage_points(median),
        "min": _percentage_points(ordered[0]),
        "max": _percentage_points(ordered[-1]),
    }


def _bucket_change(rows):
    """Return (exclusion_reason, Fraction or None) for one participant."""
    t0 = rows.get("T0")
    t2 = rows.get("T2")
    for name, row in (("T0", t0), ("T2", t2)):
        if row is not None and row["status"] != "ok":
            return row["status"], None
    if t0 is None and t2 is None:
        return "missing_T0_T2", None
    if t0 is None:
        return "missing_T0", None
    if t2 is None:
        return "missing_T2", None
    if t0["allocated"] == 0:
        return "empty_denominator_T0", None
    if t2["allocated"] == 0:
        return "empty_denominator_T2", None
    before = Fraction(t0["success"], t0["allocated"])
    after = Fraction(t2["success"], t2["allocated"])
    return None, after - before


def evaluate(records):
    """Summarize context-bucket pre/post changes by stratum and arm.

    Per-participant changes stay as exact fractions until summary conversion.
    The returned object never includes pair IDs or raw records.
    """
    checked = validate(records)
    by_pair = defaultdict(dict)
    for row in checked:
        if row["bucket"] != "context":
            continue
        by_pair[row["pair"]][row["time"]] = row

    participants = defaultdict(list)
    for row in checked:
        pair = row["pair"]
        if not any(p["pair"] == pair for p in participants[row["stratum"]]):
            participants[row["stratum"]].append({
                "pair": pair, "stratum": row["stratum"], "arm": row["arm"],
                "train": row["train"], "first": row["first"],
            })

    result = {}
    for stratum in STRATA:
        people = participants[stratum]
        exclusions = Counter()
        arm_values = {arm: [] for arm in ARMS}
        totals = {
            arm: {
                "participants": 0,
                "T0_success": 0, "T0_allocated": 0,
                "T2_success": 0, "T2_allocated": 0,
            }
            for arm in ARMS
        }
        for person in people:
            rows = by_pair.get(person["pair"], {})
            reason, change = _bucket_change(rows)
            if reason is not None:
                exclusions[reason] += 1
                continue
            arm = person["train"]
            arm_values[arm].append(change)
            totals[arm]["participants"] += 1
            for time in ("T0", "T2"):
                totals[arm][f"{time}_success"] += rows[time]["success"]
                totals[arm][f"{time}_allocated"] += rows[time]["allocated"]

        arm_changes = {}
        for arm in ARMS:
            values = arm_values[arm]
            if values:
                mean = sum(values, Fraction(0)) / len(values)
            else:
                mean = None
            arm_changes[arm] = mean

        trained = None
        if len(arm_values["A"]) and len(arm_values["B"]):
            trained = arm_changes["A"] - arm_changes["B"]
        elif not arm_values["A"] and not arm_values["B"]:
            net_reason = "no_data"
        elif not arm_values["A"]:
            net_reason = "no_trained_arm"
        else:
            net_reason = "no_control_arm"

        result[stratum] = {
            "sample_count": len(people),
            "pairable": {arm: len(arm_values[arm]) for arm in ARMS},
            "excluded": dict(sorted(exclusions.items())),
            "change": {arm: _distribution(arm_values[arm]) for arm in ARMS},
            "net_change_pp": _percentage_points(trained),
            "net_reason": None if trained is not None else net_reason,
            "totals": totals,
        }
    return {"protocol": PROTOCOL, "strata": result}


def synthetic_fixture():
    """Two participants: trained +50 pp, control +50 pp -> net zero."""
    rows = []
    for pair, arm, first, before, after in (
        (1, "A", "A", 1, 2),
        (2, "B", "B", 0, 1),
    ):
        for time, success in (("T0", before), ("T2", after)):
            rows.append({
                "pair": pair, "stratum": "novice", "arm": arm,
                "train": arm, "first": first, "time": time,
                "bucket": "context", "allocated": 2, "success": success,
                "timeouts": 0, "duration_s": 30.0, "status": "ok",
            })
    return rows


if __name__ == "__main__":
    if sys.argv[1:] != ["--synthetic"]:
        raise SystemExit("用法：python3 benchmark/transfer.py --synthetic")
    print(json.dumps(evaluate(synthetic_fixture()), ensure_ascii=False, sort_keys=True))
