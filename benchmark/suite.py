"""Reproduce package and headless IME measurements without changing input sources."""
import argparse
import collections
import hashlib
import json
import math
import os
import platform
import plistlib
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
DATA = ROOT / "data/generated"
PRODUCTS = json.loads((HERE / "products.json").read_text())
SAMPLES = ROOT / "tools/eval/samples.tsv"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def command(*args, **options):
    return subprocess.check_output(args, text=True, cwd=ROOT, **options).strip()


def write(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, indent=2, allow_nan=False) + "\n")


def rows(path):
    for line in path.read_text().splitlines():
        if line and not line.startswith("#"):
            yield line.split("\t")


def bundle(app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    exe = app / "Contents/MacOS" / info["CFBundleExecutable"]
    return dict(bundle=info["CFBundleIdentifier"], binary=sha(exe),
                version=info.get("CFBundleShortVersionString") or info["CFBundleVersion"],
                bytes=sum(f.stat().st_size for f in app.rglob("*")
                          if not f.is_symlink() and f.is_file()))


def installed(profile):
    roots = [Path("/System/Library")] if profile.get("system") else [
        Path.home() / "Library", Path("/Library")]
    found = []
    for root in roots:
        app = root / "Input Methods" / profile["app"]
        if app.is_dir():
            found.append(bundle(app))
    return found


def package(profile):
    if profile.get("system"):
        return {"status": "N/A"}
    def curl(url, *flags):
        return command("curl", "-fsSL", "--retry", "2", "--max-time", "30",
                       "--proto", "=https", *flags, url)
    if "url" in profile:
        headers = curl(profile["url"], "-I").split("HTTP/")[-1]
        fields = dict(line.lower().split(": ", 1) for line in headers.splitlines() if ": " in line)
        if "text/" in fields.get("content-type", "") or int(fields["content-length"]) <= 0:
            raise ValueError("安装包响应异常")
        return dict(status="HEAD", bytes=int(fields["content-length"]), url=profile["url"])
    url = f"https://api.github.com/repos/{profile['release']}/releases/tags/{profile['version']}"
    release = json.loads(curl(url))
    asset, = [a for a in release["assets"] if a["name"] == profile["file"]]
    if release["tag_name"] != profile["version"] or asset["size"] <= 0:
        raise ValueError("附件版本或体积异常")
    return dict(status="release", bytes=asset["size"], url=asset["browser_download_url"],
                digest=asset.get("digest"))


def quantile(values, p):
    return sorted(values)[math.ceil(len(values) * p) - 1]


def cases():
    chars = [c for c, in rows(DATA / "gb2312-level1.txt")]
    if len(set(chars)) != 3755 or len(chars) != 3755:
        raise ValueError("一级字表不完整")
    learning = {r[0]: r[1:3] for r in rows(DATA / "B0-runtime.tsv")}
    readings = {}
    for code, char, weight in rows(DATA / "pinyin-chars.tsv"):
        if char not in readings or int(weight) > readings[char][0]:
            readings[char] = int(weight), code
    for char in chars:
        code, quality = learning[char]
        for mode in ("wubi", "mixed"):
            yield "full", mode, code, char, quality
        for mode in ("mixed", "pinyin"):
            yield "fallback", mode, readings[char][1], char, quality
    seen = set()
    for spelling, target, _ in sorted(rows(DATA / "pinyin-core.tsv"), key=lambda r: -int(r[2])):
        if len(target) < 2 or target in seen:
            continue
        seen.add(target)
        for mode in ("mixed", "pinyin"):
            yield "frequent", mode, spelling.replace(" ", ""), target, "-"
        if len(seen) == 1000:
            break
    for group, code, target in rows(SAMPLES):
        if group in ("word2", "word2v", "word34"):
            for mode in ("wubi", "mixed"):
                yield group, mode, code, target, "-"


def quality(results):
    groups = collections.defaultdict(list)
    reference = {}
    mixed = {}
    for case, rank, auto in results:
        kind, mode, code, target, _ = case
        groups[kind + "/" + mode].append((rank, auto, code, target))
        bucket = mixed if mode == "mixed" else reference
        key = kind, code, target
        if key in bucket or rank < 0 or auto not in (0, 1):
            raise ValueError("重复样本或位次异常")
        bucket[key] = rank
    if not reference or reference.keys() != mixed.keys():
        raise ValueError("缺少混输配对")
    pairs = collections.defaultdict(collections.Counter)
    for key, original in reference.items():
        kind = key[0]
        for limit in (1, 7):
            before, after = 0 < original <= limit, 0 < mixed[key] <= limit
            pairs[kind][f"base{limit}"] += int(before)
            pairs[kind][f"lost{limit}"] += int(before and not after)
            pairs[kind][f"gained{limit}"] += int(after and not before)
    metrics = {}
    for group, items in groups.items():
        hits = [row for row in items if 1 <= row[0] <= 7]
        metrics[group] = dict(n=len(items), first=sum(r == 1 for r, *_ in items),
                              reachable=sum(r > 0 for r, *_ in items), top7=len(hits), mrr7=round(sum(1/r for r, *_ in hits)/len(items), 5),
                              estimated_kspc=round(sum(len(c)+1-a for _, a, c, _ in hits)
                                                  /sum(len(t) for *_, t in hits), 4) if hits else None)
    wubi = [row for kind, row in pairs.items() if kind not in ("fallback", "frequent")]
    return dict(groups=metrics, pairs=dict(pairs), displaced=sum(r["lost1"] for r in wubi),
                paired_first=sum(r["base1"] for r in wubi))


def replay(out, repeats):
    tasks = list(cases())
    payload = "".join(f"{m}\t{c}\t{t}\n" for _, m, c, t, _ in tasks)
    (out / "tasks.tsv").write_text("".join("\t".join(row)+"\n" for row in tasks))
    runs = []
    if len(tasks) != 17176:
        raise ValueError("题集变更，请复核基线与版本")
    for i in range(repeats):
        with tempfile.TemporaryDirectory() as tmp:
            lines = command(HERE / "out/engine", Path(tmp)/"config.toml", DATA, input=payload).splitlines()
        if len(lines) != len(tasks)+1:
            raise ValueError("回放截断")
        (out / f"round-{i}.tsv").write_text("\n".join(lines)+"\n")
        results, first, rest = [], [], []
        for task, line in zip(tasks, lines[1:]):
            rank, auto, times = line.split("\t")
            samples = [int(n)/1000 for n in times.split(",")]
            results.append((task, int(rank), int(auto)))
            first.append(samples[0])
            rest.extend(samples[1:])
        if i and results != previous:
            raise ValueError("回放不确定，检查逐条明细")
        previous = results
        runs.append(dict(init_ms=int(lines[0])/1e6, first_us_p95=quantile(first,.95),
                         rest_us_p95=quantile(rest,.95), rest_us_p99=quantile(rest,.99),
                         keys=len(first)+len(rest)))
    command(ROOT/"target/release/ime-eval", "--samples", SAMPLES, "--page-size", "7",
            "--json", out/"eval.json")
    lookup = {(t[0],t[2],t[3]): rank for t, rank, _ in results if t[1] != "mixed"}
    deltas = []
    for task, rank, auto in results:
        kind, mode, code, target, _ = task
        before = lookup[kind, code, target]
        if mode == "mixed" and rank != before:
            deltas.append(f"{kind}\t{code}\t{target}\t{before}\t{rank}\n")
    (out/"mixed-changes.tsv").write_text("group\tcode\ttarget\tbase\tmixed\n"+"".join(deltas))
    evaluation = json.loads((out/"eval.json").read_text())
    scores = evaluation["overall"]
    hits = [r for r in evaluation["cases"] if r[3] == "hit"]
    scores["kspc"] = sum(r[5] for r in hits) / sum(len(r[2]) for r in hits) if hits else None
    return dict(quality=quality(results), rounds=runs,
                median={k: statistics.median(r[k] for r in runs) for k in runs[0]},
                learning=dict(collections.Counter(t[-1] for t in tasks if t[:2]==("fallback","mixed"))),
                eval=scores)


def report(data):
    lines = ["# 一期输入法评测", "", "产品 | 固定版本 | 下载 MB | 本机应用逻辑 MiB",
             "---|---|---:|---:"]
    for key, item in data["products"].items():
        profile = PRODUCTS[key]
        size = item["package"].get("bytes")
        download = f"{size / 1e6:.2f}" if size else item["package"]["status"]
        local = ", ".join(f"{p['bytes']/2**20:.2f} ({p['version']})" for p in item["installed"])
        if profile.get("system"):
            local = "系统共享组件，不比较"
        lines.append(f"{profile['name']} | {profile.get('version',data['os'])} | {download} | {local or '未发现'}")
    e = data["engine"]
    q = e["quality"]
    lines += ["", "## 萤火虫独立引擎（不含 IMK 和绘制）", "",
              "样本 / 模式 | 样本数 | 首选 | 前七 | 全页可达 | MRR@7 | 命中估算 KSPC",
              "---|---:|---:|---:|---:|---:|---:"]
    for group, r in q["groups"].items():
        lines.append(f"{group} | {r['n']} | {r['first']} | {r['top7']} | {r['reachable']} | {r['mrr7']} | {r['estimated_kspc']}")
    for name, pair in q["pairs"].items():
        lines.append(f"{name} 进入混输后前七掉出 {pair['lost7']}，新增 {pair['gained7']}。")
    lines.append(f"独立分段回放 {e['eval']['hits']}/{e['eval']['samples']}，成功样本 KSPC {e['eval']['kspc']}。")
    m = e["median"]
    lines += ["", f"五笔首选被挤占 {q['displaced']}/{q['paired_first']}。",
              f"独立进程初始化 {m['init_ms']:.2f} ms，组合首键 P95 {m['first_us_p95']:.2f} µs，"
              f"后续 P95/P99 {m['rest_us_p95']:.2f}/{m['rest_us_p99']:.2f} µs。",
              "未采集的竞品输入质量与性能均为待测，不作排名。"]
    return "\n".join(lines)+"\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--packages", action="store_true")
    parser.add_argument("--repeat", type=int, default=5)
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("至少一轮")
    os.umask(0o077)
    out = HERE / "out" / f"run-{time.time_ns()}"
    out.mkdir(parents=True)
    print(out, flush=True)
    inputs = [DATA/name for name in ("gb2312-level1.txt", "B0-runtime.tsv", "pinyin-chars.tsv",
                                     "pinyin-core.tsv", "wubi86-core.tsv")]
    data = dict(schema=1, started=time.time(), head=command("git","rev-parse","HEAD"),
                build=command("sw_vers", "-buildVersion"), rust=command("rustc", "-V"),
                engine_tree=command("git", "rev-parse", "HEAD:crates"),
                modified=bool(command("git", "status", "--porcelain", "--", "crates", "benchmark")),
                os=platform.mac_ver()[0], arch=platform.machine(), model=command("sysctl","-n","hw.model"),
                inputs={str(p.relative_to(ROOT)):sha(p) for p in inputs+[SAMPLES,HERE/"products.json",
                       HERE/"main.swift",HERE/"suite.py",HERE/"out/engine",ROOT/"target/release/ime-eval"]},
                products={})
    for key, profile in PRODUCTS.items():
        try:
            remote = package(profile) if args.packages else {"status":"未请求"}
        except (ValueError, KeyError, subprocess.CalledProcessError) as err:
            remote = dict(status="BLOCKED", error=str(err))
        data["products"][key] = dict(package=remote, installed=installed(profile))
    data["engine"] = replay(out, args.repeat)
    data["tasks_sha256"] = sha(out/"tasks.tsv")
    data["finished"] = time.time()
    write(out/"summary.json", data)
    markdown = report(data)
    (out/"report.md").write_text(markdown)
    print(markdown)
    if any(p["package"]["status"] == "BLOCKED" for p in data["products"].values()):
        raise SystemExit(78)


if __name__ == "__main__":
    main()
