"""Measure isolated selection effects without opening a GUI or personal dictionary."""
import json
from pathlib import Path
import tempfile

from suite import DATA, HERE, command, sha

ENGINE = HERE / "out/engine"
ITEMS = {"ytfy": ["高等教育", "义务教育"], "khkh": ["跟踪", "中路", "踌躇", "蹊跷"]}


def query(config, pairs, train=False):
    payload = "".join(f"mixed\t{k}\t{t}\n" for k, t in pairs)
    args = [ENGINE, config, DATA]
    if train:
        args.append("--train")
    lines = command(*args, input=payload).splitlines()[1:]
    if len(lines) != len(pairs):
        raise ValueError("回放被截断")
    ranks = []
    for line in lines:
        rank, auto, _ = line.split("\t")
        if int(rank) < 1 or int(auto):
            raise ValueError("目标不可手动选择")
        ranks.append(int(rank))
    return ranks


def trial(code, target):
    pairs = [(k, t) for k, words in ITEMS.items() for t in words]
    with tempfile.TemporaryDirectory(prefix="ime-learning-") as tmp:
        config = Path(tmp) / "config.toml"
        def snapshot():
            return dict(zip((t for _, t in pairs), query(config, pairs)))
        before = snapshot()
        ranks = query(config, [(code, target)] * 5, True)
        after = snapshot()
        if before[target] != ranks[0] or after != snapshot():
            raise ValueError("初始排名或重启回读不一致")
        return dict(before=before, selections=ranks, after=after)


def run():
    results = {}
    for code, words in ITEMS.items():
        for target in words[1:]:
            result = trial(code, target)
            if result != trial(code, target):
                raise ValueError("独立重复结果不一致")
            results[target] = result
    return dict(engine=sha(ENGINE), table=sha(DATA/"wubi86-core.tsv"), results=results)


if __name__ == "__main__":
    print(json.dumps(run(), ensure_ascii=False))
