"""Compare evidence directories without treating a changed question set as a regression."""
import argparse
import json
from pathlib import Path
from suite import sha


def compare(a, b):
    left, right = [json.loads((p/"summary.json").read_text()) for p in (a, b)]
    if (left["schema"] != right["schema"] or left["tasks_sha256"] != right["tasks_sha256"]
            or any(sha(p/"tasks.tsv") != left["tasks_sha256"] for p in (a, b))):
        raise ValueError("评测协议或题集不一致")
    tasks = (a/"tasks.tsv").read_text().splitlines()
    old, new = [(p/"round-0.tsv").read_text().splitlines()[1:] for p in (a, b)]
    if len(tasks) != len(old) or len(tasks) != len(new):
        raise ValueError("回放不完整")
    changes = []
    for task, before, after in zip(tasks, old, new):
        if before.split("\t")[:2] != after.split("\t")[:2]:
            changes.append([task, before.split("\t")[:2], after.split("\t")[:2]])
    result = dict(changed=len(changes), changes=changes)
    if all(left[k] == right[k] for k in ("arch", "model", "build", "rust")):
        result["timing_delta"] = {k: round(v-left["engine"]["median"][k], 4)
                                  for k, v in right["engine"]["median"].items() if k != "keys"}
    else:
        result["timing_delta"] = "环境不同，不比较"
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    args = parser.parse_args()
    print(json.dumps(compare(args.before, args.after), ensure_ascii=False, indent=2))
