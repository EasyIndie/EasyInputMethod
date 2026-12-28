"""Cut a continuous TextEdit take into an existing local film, without retiming."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def probe(path):
    return json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", path
    ]))["streams"]

release = json.loads(Path("release.json").read_text())
base = Path("out") / ("lampyris-" + release["tag"])
take = Path(str(base) + "-TextEdit.mp4")
receipt = json.loads(take.with_suffix(".json").read_text())
if receipt.get("example") != digest(Path("src/example.json")):
    sys.exit("演示文案已变更，请重新录制")
if receipt["product"] != release["product"] or receipt["take"] != digest(take):
    sys.exit("录屏来源或校验值不一致")
promo = Path(str(base) + "-Promo.mp4")
source = json.loads(promo.with_suffix(".json").read_text())
if source["sources"].get("src/example.json") != receipt["example"]:
    sys.exit("主片与实录例句不一致，请先重新生成主片")
if source["product"] != release["product"] or digest(promo) != source["sha256"]:
    sys.exit("请先按当前版本重新生成主片")
streams = probe(take)
if (len(streams) != 1 or streams[0]["codec_type"] != "video" or
        (streams[0]["width"], streams[0]["height"]) != (1920, 1080)
        or float(streams[0]["duration"]) < 9):
    sys.exit("需要至少 9 秒的 1080p 无声原片")
story = json.loads(Path("src/story.json").read_text())["Promo"]
if story[0][0] != 4 or story[1][:2] != [9, "mixed"]:
    sys.exit("混输片段有变化，请复核剪辑点")
movie = Path(str(base) + "-Live.mp4")
subprocess.run([
    "ffmpeg", "-v", "error", "-y", "-i", promo, "-i", take, "-i", "out/LiveFrame.mp4",
    "-filter_complex", "[1:v]setpts=PTS-STARTPTS,fps=30,trim=end_frame=270,scale=1536:864:flags=lanczos[doc];"
    "[2:v][doc]overlay=192:108:shortest=1,setpts=PTS+4/TB[live];"
    "[0:v][live]overlay=enable='gte(t,4)*lt(t,13)':eof_action=pass:repeatlast=0[film]",
    "-map", "[film]", "-map", "0:a?", "-c:a", "copy", "-c:v", "libx264", "-preset", "fast",
    "-crf", "16", "-pix_fmt", "yuv420p", "-colorspace", "bt709", "-movflags", "+faststart", movie
], check=True)
video = probe(movie)[0]
if int(video["nb_frames"]) != 1350 or video["avg_frame_rate"] != "30/1":
    sys.exit("主片帧数或帧率异常")
movie.with_suffix(".json").write_text(json.dumps({
    "product": release["product"], "base": source["sha256"], "take": digest(take), "host": receipt["host"],
    "start": 4, "seconds": 9, "sha256": digest(movie)
}, indent=2) + "\n")
print(movie)
