"""Check every frame of the uninterrupted 16:9 night scene before packaging."""
import subprocess
import sys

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
        if moon < 180 or delta > 6:
            bad.append(count)
        previous = plane
        count += 1
    if decoder.wait() or not count:
        raise SystemExit("视频解码失败")
if bad:
    raise SystemExit(f"夜景缺失或亮度跳变，请检查帧（从 0 开始）{bad[:20]}")
print(f"夜景连续性检查通过，共 {count} 帧")
