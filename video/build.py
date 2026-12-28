"""Prepare pinned assets and package the selected compositions."""
import hashlib
import json
from pathlib import Path
import platform
import subprocess
import sys


def output(*args):
    return subprocess.check_output(args).decode().strip()


def git(*args):
    return output("git", *args)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


release = json.loads(Path("release.json").read_text())
story = json.loads(Path("src/story.json").read_text())
tag = release["tag"]
require(git("rev-parse", tag + "^{commit}") == release["product"], "产品标签与提交不符")
require(git("describe", "--tags", "--match", "v[0-9]*", "--abbrev=0") == tag,
        "发布标签已更新，请复核分镜与素材后更新 release.json")
build = git("show", tag + ":packaging/build-number")
assets = {}
Path("public").mkdir(exist_ok=True)
Path("out").mkdir(exist_ok=True)
for name in ("lampyris-icon.png",):
    source = Path("../site/assets") / name
    data = subprocess.check_output(["git", "show", release["site"] + ":site/assets/" + name])
    require(data == source.read_bytes(), f"官网素材已变化，请复核 {name}")
    (Path("public") / name).write_bytes(data)
    assets[name] = digest(source)

for scene, paths in {
    "混输与拆字": ["../crates", "../data", "../modules"],
    "候选窗与练习": ["../platforms/macos", ":(exclude,top)platforms/macos/tests"],
    "隐私": ["../docs/隐私与安全.md"],
}.items():
    if git("diff", "--name-only", tag, "--", *paths):
        print(f"请复核{scene}，当前源码与目标发布版有差异")

inputs = ["../crates", "../Cargo.toml", "../Cargo.lock", "../modules", "../platforms/macos/Sources",
          "../data/generated", "../data/sources/wubi86-level3-codes.tsv"]
require(not git("diff", "--name-only", tag, "--", *inputs), "采集源码与目标版本不一致，请在目标版本环境制作")
music = Path(".cache/theme.wav")
if music.exists():
    require(digest(music) == release["music"], "配乐校验失败")
else:
    print("未提供 .cache/theme.wav，将输出静音版")

sources = [Path(p) for p in git("ls-files", "--cached", "--others", "--exclude-standard", ".").splitlines()]
for path in sources:
    require(path.suffix in {".json", ".tsx", ".ts", ".py", ".sh", ".md", ".svg", ".swift"}
            or path.name in {"Makefile", ".gitignore"}, f"禁止入库的文件 {path}")
    require(path.stat().st_size <= 500000, f"文件过大 {path}")
require(sum(p.stat().st_size for p in sources) <= 2000000, "工程超过 2 MB")
subprocess.run(["bash", "capture.sh"], check=True)
for name in ("text-start", "text-n", "text-ni", "text-done", "text-sentence", "input-n", "input-ni", "learning", "question", "feedback"):
    assets[name] = digest(Path("public") / (name + ".png"))
print(f"{tag} build {build} · {len(assets)} 项素材通过校验", flush=True)


def stamp(seconds):
    return f"00:{seconds // 60:02}:{seconds % 60:02},000"


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *args], check=True)


def package(name):
    rows = story[name]
    raw = Path(f"out/{name}.mp4")
    base = f"out/lampyris-{tag}-{name}"
    movie = Path(base + ".mp4")
    seconds = 0
    subtitles = []
    for i, (length, kind, title, *detail) in enumerate(rows, 1):
        extra = {"mixed": "输入 ni，按 6 选「你」，无需切换输入法。",
                 "learn": "悄的完整码是 NIEG。", "practice": "「禾」对应 T 键。",
                 "privacy": "无需账号，无广告，零遥测。",
                 "end": "五笔优先，拼音兜底。下载 macOS 版 input.jokerhub.cn"}
        subtitles.append(f"{i}\n{stamp(seconds)} --> {stamp(seconds + length)}\n{title}\n{detail[0] if detail else extra.get(kind, '')}".rstrip())
        seconds += length
    Path(base + ".srt").write_text("\n\n".join(subtitles) + "\n")
    audio = []
    if music.exists() and name != "Demo":
        mix = f"[1:a]atrim=end={seconds},afade=t=in:d=0.5,afade=t=out:st={seconds-2.5}:d=2.5,loudnorm=I=-19:TP=-2:LRA=8[m]"
        audio = ["-i", str(music), "-filter_complex", mix, "-map", "[m]",
                 "-c:a", "aac", "-ar", "48000", "-b:a", "192k"]
    ffmpeg("-i", raw, *audio[:2], "-map", "0:v", *audio[2:], "-c:v", "copy",
           "-movflags", "+faststart", movie)
    probe = json.loads(output("ffprobe", "-v", "error", "-show_streams", "-of", "json", movie))
    video = probe["streams"][0]
    size = (1080, 1920) if name == "Short" else (1920, 1080)
    require((video["width"], video["height"]) == size and video["codec_name"] == "h264"
            and video["pix_fmt"] == "yuv420p" and video["avg_frame_rate"] == "30/1"
            and int(video["nb_frames"]) == seconds * 30, "视频规格异常")
    if audio:
        track = probe["streams"][1]
        require(track["codec_name"] == "aac" and track["sample_rate"] == "48000"
                and abs(float(track["duration"]) - seconds) < .1, "音轨异常")
    ffmpeg("-xerror", "-i", movie, "-f", "null", "-")
    ffmpeg("-ss", "8.5" if name == "Promo" else "4.5", "-i", movie,
           "-frames:v", "1", base + "-cover.png")
    grid = "5x5" if name == "Promo" else "5x2"
    ffmpeg("-i", movie, "-vf", f"fps=1/2,scale=360:-2,tile={grid}",
           "-frames:v", "1", base + "-frames.jpg")
    manifest = {**release, "build": build, "sources": {str(p): digest(p) for p in sources},
                "assets": assets, "sound": bool(audio), "composition": name,
                "sha256": digest(movie), "os": platform.platform(), "head": git("rev-parse", "HEAD"),
                "ffmpeg": output("ffmpeg", "-version").splitlines()[0], "seconds": seconds}
    Path(base + ".json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(movie, manifest["sha256"])


if __name__ == "__main__":
    for composition in sys.argv[1:]:
        require(composition in story, "未知影片")
        subprocess.run(["sh", "render.sh", composition, f"out/{composition}.mp4", "--overwrite"], check=True)
        package(composition)
