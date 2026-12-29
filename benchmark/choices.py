"""Validate a single completed fixed-key study before comparing outputs."""
import argparse
import json
from pathlib import Path

from batch import SOURCES, choice_tasks


def summarize(folder):
    study = json.loads((folder / "study.json").read_text())
    order = list(SOURCES)
    tasks = choice_tasks()
    if (study["schema"] != 5 or study["status"] != "COMPLETE" or not study["restored"]
            or not study["baseline"]["boot"] or study["sources"] != SOURCES
            or study["orders"] != [order, order[::-1]] or (study["hold"], study["gap"]) != (45, 95)
            or study["tasks"] != [list(t) for t in tasks]):
        raise ValueError("批次未完整还原或方案不符")
    results = {p: {} for p in order}
    last = study["started"]
    total = waited = peak = 0
    for n, sequence in enumerate(study["orders"]):
        for product in sequence:
            source = SOURCES[product]
            for label, keys, target in tasks:
                row = json.loads((folder / f"{n}-{product}-{label}.json").read_text())
                record = row["record"]
                end = row["start"] + row["elapsed"]
                if (not last <= row["start"] < end <= study["finished"]
                        or (row["round"], row["product"], row["label"], row["keys"], row["expected"])
                        != (n, product, label, keys, target)
                        or row["source"] != source or record["current_source"] != source
                        or record["thermal_state"] != 0 or record["keys_seen"] != len(keys)):
                    raise ValueError("回放身份、时序、温控或按键数量异常")
                last = end
                total += len(keys)
                waited += row["waited"]
                peak = max(peak, row["load"][0])
                text, marked = record["text"], record["marked_at_end"]
                if label == "warm":
                    if text != target or marked:
                        raise ValueError("预热异常")
                    continue
                results[product].setdefault(label, []).append([text, marked])
    changed = {p: [label for label, (a, b) in pairs.items() if a != b]
               for p, pairs in results.items()}
    return dict(outputs=results, changed=changed, keys=total, peak=peak, waited=waited)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    print(json.dumps(summarize(parser.parse_args().folder), ensure_ascii=False, indent=2))
