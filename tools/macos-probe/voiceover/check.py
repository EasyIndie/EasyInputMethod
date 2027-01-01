"""Local 48 kHz VoiceOver repeatability experiment. No audio files."""
import os
import select
import subprocess
import sys
import time

import numpy as np

LONG = "这次进度未保存，请重试保存"
SHORT = "月"
RATE = 48000
FRAME = RATE // 50
LEVEL = 0.003


def check_environment():
    if os.path.exists(os.path.join(sys.argv[2], "blocked")):
        raise RuntimeError("BLOCKED 前台切换或锁屏，本轮无效")
    try:
        os.kill(int(sys.argv[3]), 0)
    except ProcessLookupError as error:
        raise RuntimeError("BLOCKED 前台监测进程退出") from error


def close_window(ui):
    # Keep a neutral key window while the child and VoiceOver shut down.
    request = os.path.join(sys.argv[2], "return")
    try:
        check_environment()
        with open(request, "w"):
            pass
        for _ in range(60):
            check_environment()
            if not os.path.exists(request):
                return
            time.sleep(0.05)
        raise RuntimeError("BLOCKED 中性窗口未恢复")
    finally:
        ui.terminate()


def blocks(pipe, timeout):
    end = time.monotonic() + timeout
    buf = bytearray()
    while time.monotonic() < end:
        check_environment()
        deadline = time.monotonic() + 18
        while not select.select([pipe], [], [], 0.1)[0]:
            check_environment()
            if time.monotonic() >= deadline:
                raise RuntimeError("采音超时")
        check_environment()
        data = os.read(pipe.fileno(), FRAME * 4 - len(buf))
        if not data:
            raise RuntimeError("采音中止")
        buf.extend(data)
        if len(buf) == FRAME * 4:
            yield np.frombuffer(bytes(buf), dtype="<f4")
            buf.clear()


def capture(pipe, text=None):
    frames = []
    quiet = 0
    for audio in blocks(pipe, 30 if text is None else 16):
        frames.append(audio)
        quiet = quiet + 1 if np.max(np.abs(audio)) < LEVEL else 0
        if text is None:
            if quiet >= 125:
                return
        elif len(frames) > quiet and quiet >= 60:
            signal = np.concatenate(frames)
            voiced = np.flatnonzero(abs(signal) >= LEVEL)
            return signal[voiced[0]:voiced[-1] + 1].astype(float)
    if text is None:
        raise RuntimeError("预热前未检测到稳定静默")
    if len(frames) == quiet:
        raise RuntimeError("播报超时，未检测到起声")
    raise RuntimeError("播报超时，起声后未回到静默")


def score(ref, sample):
    n = 1 << (len(ref) + len(sample) - 1).bit_length()
    norm = np.sqrt(np.sum(ref**2) * np.sum(sample**2))
    if not norm:
        return 0.0
    cross = np.fft.rfft(ref, n) * np.fft.rfft(sample[::-1], n)
    return float(np.max(np.fft.irfft(cross, n)) / norm)


def check(label, ref, sample):
    corr = score(ref, sample)
    ok = corr >= 0.95 and abs(len(ref) - len(sample)) <= RATE * 0.15
    print(f"{label} duration={len(sample)/RATE:.3f} corr={corr:.5f} match={ok}")
    return ok


def run(pipe, ui):
    def say(text):
        check_environment()
        ui.stdin.write((text + "\n").encode())
        ui.stdin.flush()
        signal = capture(pipe, text)
        if ui.poll() is not None:
            raise RuntimeError("测试窗退出")
        return signal

    for _ in range(6):
        if select.select([pipe], [], [], 3)[0]:
            break
        ui.stdin.write("旁白测试准备中\n".encode())
        ui.stdin.flush()
    capture(pipe)
    print("检测到静默")
    say("测试准备")
    print("预热完成")
    ref = {t: say(t) for t in (LONG, SHORT)}
    for t, signal in ref.items():
        print(f"参考 {t} {len(signal)/RATE:.3f}s")
    if not (1 < len(ref[LONG])/RATE < 8 and 0.1 < len(ref[SHORT])/RATE < 1):
        raise RuntimeError("参考时长异常")
    passed = 0
    for i in range(1, 11):
        checks = [check(f"{i:02}.{j}", ref[t], say(t))
                  for j, t in enumerate((LONG, LONG, SHORT, LONG), 1)]
        passed += all(checks)
        print("轮次", i, sum(checks), "/4")
    x = ref[LONG]
    bad = {
        "漏字": say("这次进度保存，请重试保存"),
        "错词": say("这次进度已保存，请重试保存"),
        "截断": x[:len(x)*3//4],
        "重复": np.tile(x, 2),
        "静音": np.zeros_like(x),
    }
    rejected = sum(not check(label, x, sample) for label, sample in bad.items())
    print(f"完整轮次 {passed}/10 反例拒绝 {rejected}/5")
    return passed == 10 and rejected == 5


if __name__ == "__main__":
    with subprocess.Popen(["./tap", sys.argv[1]], stdout=subprocess.PIPE) as tap, \
            subprocess.Popen(["./notice"], stdin=subprocess.PIPE) as ui:
        try:
            success = run(tap.stdout, ui)
        finally:
            tap.terminate()
            tap.stdout.close()
            close_window(ui)
    sys.exit(0 if success else 1)
