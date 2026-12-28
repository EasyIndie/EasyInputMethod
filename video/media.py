"""Stage only the two finished films. Publish only on explicit request."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("--publish", action="store_true", help="公开发布已人工审阅的两部成片")
args = parser.parse_args()
release = json.loads(Path("release.json").read_text())
tag = release["media"]
if not re.fullmatch(r"media-v[1-9][0-9]*", tag):
    raise SystemExit("媒体标签必须使用 media-vN")
stage = Path("out") / tag
stage.mkdir(exist_ok=True)
assets = []
for kind in ("Brand", "Guide"):
    src = Path(f"out/lampyris-{release['tag']}-{kind}.mp4")
    info = json.loads(src.with_suffix(".json").read_text())
    if (info["product"] != release["product"] or info["music"] != release["music"]
            or not info["sound"] or info["sha256"] != hashlib.sha256(src.read_bytes()).hexdigest()):
        raise SystemExit(f"{kind} 版本、配乐或成片摘要不符")
    dest = stage / f"Lampyris-{kind}.mp4"
    shutil.copyfile(src, dest)
    assets.append(dest)
    print(dest, info["sha256"])
if args.publish:
    repo = "EasyIndie/EasyInputMethod"

    def gh(*params):
        return subprocess.check_output(["gh", *params], text=True).strip()

    def latest():
        return gh("api", f"repos/{repo}/releases/latest", "--jq", ".tag_name")

    before = latest()
    if before != release["tag"]:
        raise SystemExit("最新产品版本已变化，请复核媒体版本")
    target = gh("api", f"repos/{repo}/commits/main", "--jq", ".sha")
    if gh("api", f"repos/{repo}/git/matching-refs/tags/{tag}", "--jq",
          f'.[] | select(.ref == "refs/tags/{tag}") | .ref'):
        raise SystemExit("标签已存在，请递增媒体版本")
    print(gh("release", "create", tag, *map(str, assets), "--repo", repo,
             "--latest=false", "--target", target, "--title", f"萤火虫 · 品牌片与上手指南（{tag}）",
             "--notes", f"品牌宣传片（Brand）与八章实机上手指南（Guide）。演示版本 {before}。本页仅提供视频，安装包请前往产品发布页。"))
    if latest() != before:
        raise SystemExit("产品 Latest 标记异常，请立即复核")
