"""Observe product announcements without installing an input source."""
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time

import numpy as np

from check import RATE, LEVEL, blocks, capture, check, check_environment, close_window
from segments import compare


def event(pipe, ui, action):
    print("action", action, time.monotonic())
    check_environment()
    ui.stdin.write((action + "\n").encode())
    ui.stdin.flush()
    if not select.select([ui.stdout], [], [], 15)[0]:
        raise RuntimeError("练习窗口无响应")
    state = ui.stdout.readline().decode().strip()
    if state != "OK":
        raise RuntimeError(f"{action} 界面检查失败 {state}")
    any_voice = False
    frames = []
    quiet = 0
    for frame in blocks(pipe, 35):
        frames.append(frame)
        quiet = quiet + 1 if np.max(np.abs(frame)) < LEVEL else 0
        if quiet == 0 and not any_voice:
            print("onset", action, time.monotonic(), len(frames))
            any_voice = True
        if quiet == len(frames) and quiet >= 250:
            return None
        if quiet >= 75 and quiet < len(frames):
            signal = np.concatenate(frames)
            indices = np.flatnonzero(abs(signal) >= LEVEL)
            return signal[indices[0]:indices[-1]+1].astype(float)
    raise RuntimeError("播报未结束")


def observe(pipe, failure):
    check_environment()
    with tempfile.TemporaryDirectory(dir=Path.cwd()) as folder:
        root = Path(folder)
        env = dict(os.environ, LAMPYRIS_SUPPORT_DIR=folder)
        with subprocess.Popen(["./practice"], env=env, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as ui:
            try:
                capture(pipe)
                actions = ["demo", "guided", "copy", "month", "key", "quiz"]
                actions += ["fail", "save"] if failure else ["wrong", "retry", "trial"]
                for action in actions:
                    if action == "fail":
                        root.chmod(0o555)
                    try:
                        sample = event(pipe, ui, action)
                    finally:
                        root.chmod(0o700)
                    if action == "save" and not (root / "practice-review.tsv").stat().st_size:
                        raise RuntimeError("重试未写入")
                    yield action, sample
            finally:
                close_window(ui)


def run(pipe):
    matches = segmented = 0
    for failure in (False, True):
        ref = {}
        for number in (1, 2):
            print("保存异常" if failure else "正常", number)
            for name, sample in observe(pipe, failure):
                if sample is None:
                    print(name, "界面通过，未检测到声音")
                elif number == 1:
                    print(name, round(len(sample)/RATE, 3))
                    ref[name] = sample
                elif name in ref:
                    matches += check(name, ref[name], sample)
                    segmented += compare(name, ref[name], sample)
                else:
                    print(name, "无参考")
    print(f"整段 {matches}/17 分段 {segmented}/17")
    return segmented == 17


if __name__ == "__main__":
    with subprocess.Popen(["./tap", sys.argv[1]], stdout=subprocess.PIPE) as tap:
        try:
            success = run(tap.stdout)
        finally:
            tap.terminate()
            tap.stdout.close()
    sys.exit(0 if success else 1)
