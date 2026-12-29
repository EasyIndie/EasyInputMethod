"""Compare only complete, paired warm-host measurements."""
import json
import statistics
import sys
from pathlib import Path

from audit import stats
from batch import SOURCES, resource_tasks, resource_order
from live import validate
from panel_report import latency


def summarize(samples):
    if len(samples) < 10 or any(not 0 < b[0]-a[0] < 1.5 or b[2] < a[2]
                                for a,b in zip(samples, samples[1:])):
        raise ValueError("资源采样中断或累计时间回退")
    t, memory, cpu = zip(*samples)
    return dict(median=statistics.median(memory), peak=max(memory),
                seconds=round(t[-1]-t[0], 3), cpu_ms=round(1000*(cpu[-1]-cpu[0])))


def report(folder):
    study = json.loads((folder/"study.json").read_text())
    tasks = resource_tasks()
    if (study["schema"] != 6 or study["status"] != "COMPLETE" or not study["restored"]
            or not study["baseline"]["boot"] or study["sources"] != SOURCES
            or study["tasks"] != [list(t) for t in tasks]
            or study["orders"] != [resource_order(), resource_order()[::-1]]
            or (study["hold"], study["gap"]) != (45,95)):
        raise ValueError("批次未还原或协议变化")
    result = {p:dict(idle=summarize(study["idle"][p]), rounds=[]) for p in SOURCES}
    times = {p:[] for p in SOURCES}
    commits = {p:[] for p in SOURCES}
    last = study["started"]
    for n, order in enumerate(study["orders"]):
        for p in order:
            for label,keys,target in tasks:
                item = json.loads((folder/f"{n}-{p}-{label}.json").read_text())
                record = item["record"]
                end = item["start"] + item["elapsed"]
                if (not last <= item["start"] < end <= study["finished"]
                        or (item["product"], item["round"], item["label"], item["keys"], item["expected"])
                        != (p,n,label,keys,target) or item["source"] != SOURCES[p]
                        or item["host"]["pid"] != study["hosts"][p]["pid"]
                        or record["thermal_state"] != 0):
                    raise ValueError("时间、身份或温控异常")
                last = end
                if record["marked_at_end"] or record["text"] != target:
                    if label == "warm" and record["current_source"] == SOURCES[p] and record["keys_seen"] == len(keys):
                        if (folder/f"{n}-{p}-load.json").exists():
                            raise ValueError("预热未通过仍有负载记录")
                        result[p].setdefault("excluded", []).append(n)
                        break
                    raise ValueError("上屏不一致，禁止等工作量比较")
                values = validate(record, SOURCES[p], keys)
                if label == "load":
                    result[p]["rounds"].append(summarize(item["samples"]))
                    times[p].extend(values)
                    commits[p].extend(latency(record, keys)["space"])
    for p in result:
        if len(result[p]["rounds"]) == 2:
            result[p]["latency"] = stats(times[p])
            result[p]["space_commit"] = stats(commits[p])
        else:
            result[p]["rounds"] = []
    return result


if __name__ == "__main__":
    print(json.dumps(report(Path(sys.argv[1])), ensure_ascii=False, indent=2))
