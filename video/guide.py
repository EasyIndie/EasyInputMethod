"""Package a reviewed, unretimed guide take with its measured chapter cues."""
from guide_audio import mix
import hashlib
import json
from pathlib import Path
import subprocess


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def stamp(seconds):
    total = round(seconds * 1000)
    return f"00:{total // 60000:02}:{total // 1000 % 60:02},{total % 1000:03}"


release = json.loads(Path("release.json").read_text())
base = Path("out") / ("lampyris-" + release["tag"] + "-Guide")
movie = Path(str(base) + ".mp4")
take = base.with_name(base.name + "Take.mp4")
if not take.exists():
    raise SystemExit("请先运行 make video-guide-record 并人工核对原片")
receipt = json.loads(take.with_suffix(".json").read_text())
script = Path("src/guide.json")
timing = take.with_suffix(".times.json")
if (receipt["product"] != release["product"] or receipt["take"] != digest(take)
        or receipt.get("guide") != digest(script) or receipt.get("times") != digest(timing)):
    raise SystemExit("版本、录屏、时间或教学脚本已变化，请重新录制")
rows = json.loads(script.read_text())
times = json.loads(timing.read_text())
streams = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-show_streams", "-of", "json", take
]))["streams"]
if len(streams) != 1 or (streams[0]["width"], streams[0]["height"]) != (1920, 1080):
    raise SystemExit("需要无声 1080p 原片")
seconds = float(streams[0]["duration"])
if (len(times) != len(rows) or not 0 <= times[0] < 1 or
        any(b - a < 2 for a, b in zip(times, times[1:] + [seconds]))):
    raise SystemExit("章节时间与实录不符")
times[0] = 0
props = json.dumps({"frames": round(seconds * 30), "times": times})
frame = Path("out/GuideFrame.mp4")
subprocess.run(["sh", "render.sh", "GuideFrame", frame, "--overwrite", "--props=" + props], check=True)
chapters = [";FFMETADATA1"]
captions = []
for i, (row, start, end) in enumerate(zip(rows, times, times[1:] + [seconds]), 1):
    title, key, hint, _ = row
    chapters.append(f"[CHAPTER]\nTIMEBASE=1/1000\nSTART={round(start*1000)}\nEND={round(end*1000)}\ntitle={title} · {key}")
    captions.append(f"{i}\n{stamp(start)} --> {stamp(end)}\n{title}　{key}\n{hint}")
metadata = Path("out/guide.ffmeta")
metadata.write_text("\n".join(chapters) + "\n")
subprocess.run([
    "ffmpeg", "-v", "error", "-y", "-i", frame, "-i", take, "-f", "ffmetadata", "-i", metadata,
    "-filter_complex", "[1:v]setpts=PTS-STARTPTS,fps=30,scale=1536:864:flags=lanczos[doc];"
    "[0:v][doc]overlay=192:108:shortest=1[v]", "-map", "[v]", "-map_chapters", "2",
    "-an", "-c:v", "libx264", "-preset", "fast", "-crf", "16", "-pix_fmt", "yuv420p",
    "-colorspace", "bt709", "-movflags", "+faststart", movie
], check=True)
movie.with_suffix(".srt").write_text("\n\n".join(captions) + "\n")
movie.with_suffix(".json").write_text(json.dumps({**receipt, "sound": False, "sha256": digest(movie)}, indent=2) + "\n")
mix(movie, release)
print(movie)
