"""Compare isolated M1 input paths with a previous core table."""
import argparse
from pathlib import Path
import subprocess

from suite import DATA, HERE, rows
from recover import TARGETS


def cases():
    reference = {c: (k, rest[-1]) for c, k, *rest in rows(DATA/"B0-runtime.tsv")}
    for code, char, _ in rows(DATA/"wubi86-single.tsv"):
        reference.setdefault(char, (code, "-"))
    excluded = {t for _, _, t in rows(DATA.parent/"input-quality.tsv")}
    excluded.update(t for _, t, _ in rows(DATA.parent/"domain-vocabulary.tsv"))
    samples = [(g, t) for g, t, _ in rows(DATA.parent/"m1-holdout.tsv")]
    if len(set(t for _, t in samples) - excluded) != 56:
        raise ValueError("独立样本重复、缺失或与训练集重合")
    for group, target in samples + [("恢复", t) for t in TARGETS]:
        parts = [reference[c][0] for c in target]
        if len(parts) == 2:
            code = parts[0][:2] + parts[1][:2]
        elif len(parts) == 3:
            code = parts[0][0] + parts[1][0] + parts[2][:2]
        else:
            code = "".join(k[0] for k in parts[:3] + parts[-1:])
        def shortest(c):
            full, short = reference[c]
            return min([full] + [k for k in short.split("/") if k not in ("", "-")], key=len)
        yield group, target, code, ",".join(map(shortest, target))


def replay(table, items):
    payload = "".join(f"{code}\t{letters}\t{target}\n" for _, target, code, letters in items)
    run = subprocess.run([HERE/"out/m1-replay", table, DATA], input=payload,
                         capture_output=True, text=True, check=True)
    results = [tuple(map(int, line.split())) for line in run.stdout.splitlines()]
    if len(results) != len(items) or any(len(r) != 4 for r in results):
        raise ValueError("回放截断")
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("previous", type=Path)
    args = parser.parse_args()
    items = list(cases())
    for table in [args.previous, DATA/"wubi86-core.tsv"]:
        print(table)
        scores = replay(table, items)
        for group in dict.fromkeys(row[0] for row in items):
            pairs = [(row[1], score) for row, score in zip(items, scores) if row[0] == group]
            strict, direct, recover, spell = zip(*(score for _, score in pairs))
            print(group, len(pairs), "固定", sum(strict), "直接", sum(direct),
                  "恢复", sum(r > 0 for r in recover), "逐字", sum(r > 0 for r in spell),
                  "恢复键数", sum(recover) if min(recover) > 0 else "-",
                  "未直接完成", [t for t, r in pairs if not r[1]])
