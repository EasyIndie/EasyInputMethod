"""Score only complete same-session panels. No pooling across directories."""
import argparse
import json
import math
from collections import Counter, defaultdict
from pathlib import Path

from audit import stats
from batch import SOURCES, tasks
from live import validate


def latency(record, keys):
    validate(record,record["current_source"],keys)
    buckets = defaultdict(list)
    for e in record["callbacks"]:
        i = e["index"]
        if not 1 <= i <= len(keys) or e["ms"] < 0 or not math.isfinite(e["ms"]):
            raise ValueError("回调时间或序号无效")
        buckets[i].append(e)
    groups = defaultdict(list)
    for i, key in enumerate(keys,1):
        callbacks = buckets[i]
        if not callbacks or callbacks[0]["ms"] != record["events"][i-1]["ms"]:
            raise ValueError("回调未对齐")
        kind = "space" if key==" " else "marked"
        wanted = "commit" if key==" " else "marked"
        times = [e["ms"] for e in callbacks if e["kind"]==wanted]
        if not times:
            raise ValueError("缺少相应阶段回调")
        groups["first" if i==1 else kind].append(times[0])
        if key==" ":
            groups["space_first"].append(callbacks[0]["ms"])
    return groups


def score(folder):
    study = json.loads((folder/"study.json").read_text())
    if (study["status"]!="COMPLETE" or not study["restored"] or study["schema"]!=2
            or not study["baseline"]["boot"] or study["orders"]!=[list(SOURCES),list(SOURCES)[::-1]]
            or study["tasks"]!=[list(x) for x in tasks()] or study["sources"]!=SOURCES):
        raise ValueError("批次不完整或协议不一致")
    if (study["hold"], study["gap"]) != (45,95):
        raise ValueError("按键节奏不一致")
    previous = study["started"]
    for n,order in enumerate(study["orders"]):
        for product in order:
            for label,_,_ in tasks():
                item = json.loads((folder/f"{n}-{product}-{label}.json").read_text())
                end = item["start"] + item["elapsed"]
                if not previous <= item["start"] < end <= study["finished"]:
                    raise ValueError("窗口不在批次时段或次序不符")
                previous = end
    result = {}
    for product,source in SOURCES.items():
        metrics = defaultdict(list)
        failures = []
        loads, memory, rounds, missed = [], [], [], []
        passed = Counter()
        pids = set()
        for n in (0,1):
            local = defaultdict(list)
            for label, keys, expected in tasks():
                row = json.loads((folder/f"{n}-{product}-{label}.json").read_text())
                record = row["record"]
                count = sum(1 if k in ("delete","esc") else len(k) for k in keys.split(";"))
                if ((row["round"],row["product"],row["label"],row["expected"],row["source"]) !=
                        (n,product,label,expected,source) or record["current_source"]!=source
                        or record["keys_seen"]!=count or record["thermal_state"]!=0):
                    raise ValueError("批次身份或环境不符")
                good = record["text"]==expected and record["marked_at_end"] is False
                if label=="warm":
                    if not good:
                        raise ValueError("预热失败")
                    continue
                loads.append(row["load"][0])
                if row["host"]:
                    pids.add(row["host"]["pid"])
                    memory.append(row["host"]["mib"])
                passed[label]+=int(good)
                if not good:
                    failures.append([n,label,record["text"],record["marked_at_end"]])
                if label.startswith("simple"):
                    if not good:
                        raise ValueError("简码正文不匹配，停止延迟比较")
                    for k,v in latency(record,keys).items():
                        local[k].extend(v)
                missed.append(max(0,count-len(record.get("events") or [])))
            for k,v in local.items():
                metrics[k].extend(v)
            rounds.append({k:stats(v) for k,v in local.items()})
        if len(pids)>1:
            raise ValueError("宿主发生变化")
        result[product] = dict(passed=dict(passed), failures=failures,
                               timing={k:stats(v) for k,v in metrics.items()},rounds=rounds,
                               load=stats(loads), missing_first=sum(missed),
                               footprint=stats(memory) if memory else None)
    return result


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("directory",type=Path)
    args=parser.parse_args()
    print(json.dumps(score(args.directory),ensure_ascii=False,indent=2))
