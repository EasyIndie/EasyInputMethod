"""Decompose commit callbacks from one complete paired speed panel."""
import json
import statistics
import sys
from pathlib import Path

import speed


def split(record, keys):
    """Return per-key first callback and commit callback times for one window."""
    by_index = {}
    for callback in record["callbacks"]:
        by_index.setdefault(callback["index"], []).append(callback)
    letters, space_first, space_commit = [], [], []
    for index, key in enumerate(keys, 1):
        callbacks = by_index.get(index, [])
        if not callbacks:
            raise ValueError("回调缺失")
        if key == " ":
            commits = [c["ms"] for c in callbacks if c["kind"] == "commit"]
            if not commits:
                raise ValueError("缺少提交回调")
            space_first.append(callbacks[0]["ms"])
            space_commit.append(commits[0])
        else:
            letters.append(callbacks[0]["ms"])
    return dict(letter_first=letters, space_first=space_first, space_commit=space_commit)


def summarize(rows):
    result = {}
    for label, trials in rows.items():
        if len(trials) != 2:
            raise ValueError("缺少配对窗口")
        parts = [split(item["record"], item["keys"]) for item in trials]
        for part in parts:
            if len(part["space_first"]) != len(part["space_commit"]):
                raise ValueError("空格回调不成对")
        for key in ("letter_first", "space_first", "space_commit"):
            values = [v for part in parts for v in part[key]]
            if not values:
                raise ValueError("样本为空")
            result.setdefault(label, {})[key] = round(statistics.median(values), 3)
        gaps = [commit - first for part in parts
                for first, commit in zip(part["space_first"], part["space_commit"])]
        result[label]["finish"] = round(statistics.median(gaps), 3)
        result[label]["spaces"] = len(gaps)
    return result


def report(folder):
    panel = speed.report(folder)
    if panel["excluded"]:
        raise ValueError("存在排除产品")
    rows = {"steady": [], "fast": []}
    for n in (0, 1):
        for label in ("steady", "fast"):
            path = folder / f"{n}-lampyris-{label}.json"
            rows[label].append(json.loads(path.read_text()))
    return summarize(rows)


if __name__ == "__main__":
    print(json.dumps(report(Path(sys.argv[1])), ensure_ascii=False, indent=2))
