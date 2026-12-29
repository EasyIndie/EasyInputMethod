"""Reconstruct each decision from the probe trace before comparing paired costs."""
import argparse
from collections import Counter
import json
from pathlib import Path

from batch import SOURCES, word_samples
from recover import plans, play
from suite import sha
import recover


def validate_steps(row):
    trace=iter(row["steps"])
    count=0
    def replay(keys,stage):
        nonlocal count
        step=next(trace,None)
        count+=sum(1 if k in ("space","esc","delete") else len(k) for k in keys.split(";"))
        if not step or (step["keys"],step["stage"],step["seen"])!=(keys,stage,count):
            raise ValueError("反馈轨迹与策略不一致")
        return dict(text=step["text"],marked=step["marked"])
    play(replay,row["keys"],row["expected"],row["round"]==1)
    r=row["record"]
    if next(trace,None) or count!=r["keys_seen"] or not row["stable"]:
        raise ValueError("按键数或反馈稳定性异常")
    last=row["steps"][-1]
    if r["text"]!=last["text"] or r["marked_at_end"]!=last["marked"]:
        raise ValueError("结尾与反馈不一致")
    prior=0
    costs=Counter()
    for step in row["steps"]:
        costs[step["stage"]]+=step["seen"]-prior
        prior=step["seen"]
    passed=r["text"]==row["expected"] and not r["marked_at_end"]
    return dict(ok=passed,completed_word=passed and not costs["letter"],keys=count,
                text=r["text"],marked=r["marked_at_end"],stages=costs)


def summarize(folder):
    study=json.loads((folder/"study.json").read_text())
    tasks=plans(word_samples())
    if (study["schema"]!=4 or study["status"]!="COMPLETE" or not study["restored"]
            or study["policy"]!=sha(Path(recover.__file__)) or not study["baseline"]["boot"]
            or study["tasks"]!=[list(t) for t in tasks] or study["sources"]!=SOURCES
            or (study["hold"],study["gap"])!=(45,95)
            or study["orders"]!=[list(SOURCES),list(SOURCES)[::-1]]):
        raise ValueError("恢复评测批次不完整或协议变化")
    second={k:[] for k in SOURCES}
    results={k:{} for k in SOURCES}
    last=study["started"]
    for n,order in enumerate(study["orders"]):
        for product in order:
            for label,keys,target in tasks:
                row=json.loads((folder/f"{n}-{product}-{label}.json").read_text())
                record=row["record"]
                end=row["start"]+row["elapsed"]
                if (not last<=row["start"]<end<=study["finished"] or record["thermal_state"]!=0
                        or record["current_source"]!=SOURCES[product]
                        or (row["round"],row["label"],row["product"],row["keys"],row["expected"])
                           !=(n,label,product,keys,target)):
                    raise ValueError("身份或回放时序异常")
                last=end
                if label=="warm":
                    if record["text"]!=target or record["keys_seen"]!=len(keys):
                        raise ValueError("预热异常")
                    continue
                if label=="second":
                    if record["keys_seen"]!=len(keys):
                        raise ValueError("选词按键不完整")
                    second[product].append([record["text"],record["marked_at_end"]])
                    continue
                results[product].setdefault(target,[]).append(validate_steps(row))
    totals={}
    for p,pairs in results.items():
        stats=Counter()
        for target,(a,b) in pairs.items():
            stats["first"]+=int(a["completed_word"])
            stats["recovered"]+=int(a["ok"] and not a["completed_word"])
            stats["direct"]+=int(b["ok"])
            stats["attempt_keys"]+=a["keys"]
            stats["direct_keys"]+=b["keys"]
            stats["cleanup"]+=a["stages"]["erase"]+a["stages"]["cancel"]
            if a["ok"] and b["ok"]:
                stats["paired"]+=1
                stats["paired_word"]+=a["keys"]
                stats["paired_direct"]+=b["keys"]
                stats["paired_chars"]+=len(target)
        totals[p]=stats
    common=[target for _,_,target in tasks[1:-1] if all(a["ok"] and b["ok"] for a,b in
            (pairs[target] for pairs in results.values()))]
    return dict(second=second,totals=totals,common=common,results=results)


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("folder",type=Path)
    print(json.dumps(summarize(parser.parse_args().folder),ensure_ascii=False,indent=2))
