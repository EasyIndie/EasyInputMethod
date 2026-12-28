"""Check every frame of the uninterrupted 16:9 night scene before packaging."""
import subprocess
import sys
import tempfile
from pathlib import Path

# Night.tsx places the moon at (1510,145), radius 40, on a 1920x1080 canvas.
# Sample the inner disc and compare successive low-resolution luma planes.
size = 192 * 108
previous = None
bad = []
count = 0
with subprocess.Popen([
    "ffmpeg", "-v", "error", "-xerror", "-i", sys.argv[1], "-an",
    "-vf", "scale=192:108,format=gray", "-fps_mode", "passthrough", "-f", "rawvideo", "-"
], stdout=subprocess.PIPE) as decoder:
    while plane := decoder.stdout.read(size):
        if len(plane) != size:
            raise SystemExit("画面数据不完整")
        moon = sum(plane[y * 192 + x] for y in range(12, 17) for x in range(149, 154)) / 25
        delta = sum(abs(a - b) for a, b in zip(previous, plane)) / size if previous else 0
        # Unpainted Chrome tiles expose the flat #071e2d base layer.
        if moon < 180 or delta > 2 or plane.count(23) > 1200:
            bad.append(count)
        previous = plane
        count += 1
    if decoder.wait() or not count:
        raise SystemExit("视频解码失败")
if bad and len(sys.argv) > 2 and len(bad) <= 32:
    # Render the same timestamps again. No dropped, interpolated or held frames.
    movie = Path(sys.argv[1])
    spans = []
    for i in bad:
        if not spans or i > spans[-1][1] + 30:
            spans.append([max(0, i - 1), i])
        spans[-1][1] = min(count - 1, i + 1)
    with tempfile.TemporaryDirectory(dir=movie.parent) as temp:
        corrected = Path(temp) / "corrected.mp4"
        inputs, filters = [], []
        for number, (start, end) in enumerate(spans, 1):
            patch = Path(temp) / f"patch{number}.mp4"
            subprocess.run(["./node_modules/.bin/remotion", "render", "src/index.tsx",
                            sys.argv[2], patch, *sys.argv[3:], "--concurrency=1",
                            "--color-space=bt709", f"--frames={start}-{end}"], check=True)
            inputs.extend(["-i", patch])
            source = "0:v" if number == 1 else f"out{number-1}"
            filters.append(f"[{number}:v]setpts=PTS-STARTPTS+{start}/30/TB[p{number}];"
                           f"[{source}][p{number}]overlay=enable='between(n,{start},{end})':"
                           f"repeatlast=0:eof_action=pass[out{number}]")
        subprocess.run(["ffmpeg", "-v", "error", "-i", movie, *inputs, "-filter_complex",
                        ";".join(filters), "-map", f"[out{len(spans)}]", "-c:v", "libx264",
                        "-crf", "12", "-preset", "fast", "-colorspace", "bt709", corrected], check=True)
        subprocess.run([sys.executable, __file__, corrected], check=True)
        corrected.replace(movie)
    sys.exit(0)
if bad:
    raise SystemExit(f"夜景缺失或亮度跳变，请检查帧（从 0 开始）{bad[:20]}")
print(f"夜景连续性检查通过，共 {count} 帧")
