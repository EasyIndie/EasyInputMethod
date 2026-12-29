"""Read-only evidence analysis. Never enumerate personal input histories."""
import argparse
import csv
import json
import statistics as st
from collections import Counter, defaultdict
from pathlib import Path

from live import scenarios, validate
from suite import DATA, PRODUCTS, SAMPLES, quantile, rows, sha


def stats(values):
    return dict(n=len(values), median=round(st.median(values), 3),
                p95=quantile(values, .95), maximum=max(values))


def replay(folder):
    info = json.loads((folder/'summary.json').read_text())
    groups = defaultdict(list)
    kinds = Counter()
    errors = []
    first = []
    tasks = scenarios("wubi")
    if info["tasks"][:5] != [list(t) for t in tasks]:
        raise ValueError("非一级简码题集")
    for i, (keys, target) in enumerate(tasks):
        record = json.loads((folder/f"round-{i}.json").read_text())
        times = validate(record, info["source"], keys)
        if record["text"] != target:
            errors.append(i)
        first.append(times[0])
        for j, event in enumerate(record["events"]):
            group = "first" if j == 0 else "space" if keys[j] == " " else "letter"
            groups[group].append(times[j])
            kinds[group + "/" + event["kind"]] += 1
    return dict(product=info["product"], version=info["version"], os=info["os"],
                source=info["source"], client=info["client"], mode=info["mode"],
                pace=[info["hold_ms"], info["interval_ms"]], first=first,
                callbacks=kinds, mismatches=errors,
                timing={key: stats(v) for key, v in groups.items()} if not errors else {})


def host(folder):
    info = json.loads((folder/'summary.json').read_text())
    with (folder/'samples.csv').open() as f:
        samples = list(csv.DictReader(f))
    times = [float(x["elapsed_s"]) for x in samples]
    if (len(samples) != info["samples"] or not times or times[-1] < info["duration"]
            or any(abs(t-i*info["interval"]) > max(1, info["interval"]/2) for i,t in enumerate(times))):
        raise ValueError("采样不完整")
    return dict(name=info['executable'], sha256=info["sha256"], start=info["started"],
                duration=info["duration"], delta=info["delta_quarters_mib"],
                memory=stats([float(x["footprint_mib"]) for x in samples]),
                cpu=stats([float(x["ps_cpu_percent"]) for x in samples]))


def dictionary(path, rime):
    index = defaultdict(set)
    entries = iter(rows(path))
    if rime:
        for row in entries:
            if row == ["..."]:
                break
    for row in entries:
        if len(row) < 2:
            continue
        code, word = (row[1],row[0]) if rime else row[:2]
        if code.isascii() and code.isalpha():
            index[code].add(word)
    if not index:
        raise ValueError("无有效编码")
    return index


def coverage(index, tasks):
    result = defaultdict(Counter)
    for kind, code, target in tasks:
        exact = index.get(code,set())
        result[kind]["total"] += 1
        result[kind]["present"] += int(target in exact)
        result[kind]["unique"] += int(exact == {target})
        result[kind]["crowded"] += int(target in exact and len(exact)>7)
    return result


def tables():
    chars = {c for c, in rows(DATA/"gb2312-level1.txt")}
    tasks = [("level1",code,c) for c,code,*_ in rows(DATA/"B0-runtime.tsv") if c in chars]
    if len(tasks) != 3755:
        raise ValueError("一级字表变化")
    tasks += [(g,k,t) for g,k,t in rows(SAMPLES) if g in ("jianma1","jianma2","word2","word2v","word34")]
    result = {}
    for key,path in [("lampyris",DATA/"wubi86-core.tsv"),("squirrel",Path.home()/"Library/Rime/wubi86.dict.yaml")]:
        if path.exists():
            index = dictionary(path,key=="squirrel")
            result[key] = dict(sha256=sha(path),codes=len(index), entries=sum(map(len,index.values())),
                               coverage=coverage(index,tasks))
    return result


def footprint():
    result = {}
    for key,profile in PRODUCTS.items():
        if profile.get("system"):
            continue
        app = Path.home()/"Library/Input Methods"/profile["app"]/"Contents"
        if not app.is_dir():
            continue
        parts = Counter()
        for f in app.rglob("*"):
            if f.is_file() and not f.is_symlink():
                part = f.relative_to(app).parts[0]
                parts[part if part in ("MacOS","Resources","SharedSupport","Frameworks") else "other"] += f.stat().st_size
        result[key] = parts
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folders", nargs="*", type=Path)
    args = parser.parse_args()
    result = dict(tables=tables(), bundles=footprint(), runs={})
    for p in args.folders:
        if not (p/"summary.json").is_file():
            raise SystemExit(f"缺少汇总 {p}")
        try:
            result["runs"][str(p)] = host(p) if (p/"samples.csv").exists() else replay(p)
        except (ValueError, KeyError, OSError) as e:
            result["runs"][str(p)] = dict(blocked=str(e))
    print(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False))
