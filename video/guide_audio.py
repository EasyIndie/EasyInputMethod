"""Mix the pinned theme into a chaptered guide without re-encoding its video."""
import hashlib
import json
from pathlib import Path
import subprocess


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def probe(path):
    return json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-show_chapters", "-of", "json", path
    ]))


def mix(movie, release):
    music = Path(".cache/theme.wav")
    if not music.exists():
        print("缺少本地配乐，保留原音轨")
        return
    if digest(music) != release["music"]:
        raise SystemExit("配乐校验失败")
    meta = movie.with_suffix(".json")
    receipt = json.loads(meta.read_text())
    if receipt["product"] != release["product"] or receipt["sha256"] != digest(movie):
        raise SystemExit("指南版本或校验值不一致")
    source = probe(movie)
    duration = float(source["streams"][0]["duration"])
    length = float(probe(music)["streams"][0]["duration"])
    if duration > 2 * length - 3:
        raise SystemExit("指南超过两段配乐时长，请复核衔接")
    output = movie.with_suffix(".mix.mp4")
    filters = ("[1:a]asplit=2[a][b];[a][b]acrossfade=d=3:c1=qsin:c2=qsin,"
               f"atrim=end={duration},afade=t=in:d=0.5,afade=t=out:st={duration-3}:d=3,"
               "loudnorm=I=-24:TP=-3:LRA=8[m]")
    subprocess.run([
        "ffmpeg", "-v", "error", "-y", "-i", movie, "-i", music, "-filter_complex", filters,
        "-map", "0:v:0", "-map", "[m]", "-map_chapters", "0", "-c:v", "copy",
        "-c:a", "aac", "-ar", "48000", "-b:a", "192k", "-movie_timescale", "1000", "-movflags", "+faststart", output
    ], check=True)
    result = probe(output)
    if (result["chapters"] != source["chapters"] or
            abs(float(result["streams"][1]["duration"]) - duration) > .05):
        raise SystemExit("章节或音轨时长异常")
    output.replace(movie)
    receipt.update(sound=True, music=release["music"], sha256=digest(movie))
    meta.write_text(json.dumps(receipt, indent=2) + "\n")


if __name__ == "__main__":
    release = json.loads(Path("release.json").read_text())
    mix(Path("out/lampyris-" + release["tag"] + "-Guide.mp4"), release)
