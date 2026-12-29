"""Paired two-pace trials. Retain incorrect text separately from missing callbacks."""
import json
import sys
from pathlib import Path

from audit import stats
from batch import PACES, SOURCES, speed_tasks
from panel_report import latency
from suite import quantile


def distribution(values):
    return dict(stats(values), p99=quantile(values,.99))


def compare(rows):
    result = {}
    for label in ("steady","fast"):
        trials = [r for r in rows if r["label"] == label]
        if len(trials) != 2:
            raise ValueError("缺少配对窗口")
        first, commit, correct, incomplete = [], [], [], []
        for item in trials:
            record = item["record"]
            correct.append(record["text"] == item["expected"] and not record["marked_at_end"])
            try:
                groups = latency(record,item["keys"])
            except ValueError as error:
                incomplete.append(str(error))
                continue
            first.extend(e["ms"] for e in record["events"])
            commit.extend(groups["space"])
        data = dict(correct=correct, incomplete=incomplete)
        if all(correct) and not incomplete:
            data.update(first=distribution(first), space=distribution(commit),
                        first_key=[r["record"]["events"][0]["ms"] for r in trials])
        result[label] = data
    return result


def report(folder):
    study = json.loads((folder/"study.json").read_text())
    if (study["schema"] != 7 or study["status"] != "COMPLETE" or not study["restored"]
            or not study["baseline"]["boot"] or study["sources"] != SOURCES
            or study["orders"] != [list(SOURCES),list(SOURCES)[::-1]]
            or study["tasks"] != [list(t) for t in speed_tasks(0)]
            or study["paces"] != {k:list(v) for k,v in PACES.items()}):
        raise ValueError("批次不完整或协议不符")
    rows = {p:[] for p in SOURCES}
    excluded = {}
    last = study["started"]
    for n, order in enumerate(study["orders"]):
        for p in order:
            for label,keys,target in speed_tasks(n):
                row = json.loads((folder/f"{n}-{p}-{label}.json").read_text())
                record = row["record"]
                end = row["start"] + row["elapsed"]
                if (not last <= row["start"] < end <= study["finished"]
                        or (row["product"],row["round"],row["label"],row["keys"],row["expected"])
                        != (p,n,label,keys,target) or row["source"] != SOURCES[p]
                        or (row["hold"],row["gap"]) != PACES[label]
                        or row["host"]["pid"] != study["hosts"][p]["pid"]
                        or record["current_source"] != SOURCES[p] or record["keys_seen"] != len(keys)
                        or record["thermal_state"] != 0):
                    raise ValueError("窗口身份、键数、温控或时序异常")
                last = end
                if label != "warm":
                    rows[p].append(row)
                elif record["text"] != target or record["marked_at_end"]:
                    if any((folder/f"{n}-{p}-{k}.json").exists() for k in ("steady","fast")):
                        raise ValueError("预热失败仍有测试数据")
                    excluded.setdefault(p,[]).append(n)
                    break
    return dict(excluded=excluded, results={p:compare(r) for p,r in rows.items() if p not in excluded})


if __name__ == "__main__":
    print(json.dumps(report(Path(sys.argv[1])),ensure_ascii=False,indent=2))
