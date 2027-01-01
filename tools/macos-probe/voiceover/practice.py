"""Observe product announcements without installing an input source."""
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time

import numpy as np

from check import LEVEL, blocks, RATE, capture, check, check_environment, close_window


def wait_ready(pipe, ui):
    ready = False
    quiet = 0
    for frame in blocks(pipe, 45):
        if select.select([ui.stdout], [], [], 0)[0]:
            state = ui.stdout.readline().strip()
            if state != b"READY" or ready:
                raise RuntimeError("BLOCKED READY 窗口退出或焦点变化")
            ready = True
            print("ready stable", time.monotonic())
        if ready:
            quiet = quiet + 1 if np.max(np.abs(frame)) < LEVEL else 0
            if quiet >= 125:
                break
    else:
        raise RuntimeError("BLOCKED READY 焦点或开窗播报未稳定")
    check_environment()
    ui.stdin.write(b"warmup\n")
    ui.stdin.flush()
    if not select.select([ui.stdout], [], [], 3)[0] or ui.stdout.readline().strip() != b"WARMUP":
        raise RuntimeError("BLOCKED READY 准备提示未获确认")
    capture(pipe, "ready-tone", readiness=True)
    if select.select([ui.stdout], [], [], 0)[0]:
        raise RuntimeError("BLOCKED READY 预热期间失焦")
    print("ready confirmed", time.monotonic())


def event(pipe, ui, action):
    print("action", action, time.monotonic())
    check_environment()
    ui.stdin.write((action + "\n").encode())
    ui.stdin.flush()
    deadline = time.monotonic() + 15
    while not select.select([ui.stdout], [], [], 0.1)[0]:
        check_environment()
        if time.monotonic() >= deadline:
            raise RuntimeError("UI_TIMEOUT 未收到探针应答")
    state = ui.stdout.readline().decode().strip()
    check_environment()
    validate_state(action, state)
    print("ui", action, state)
    return capture(pipe, action, practice=True)


def validate_state(action, state):
    if state == "INACTIVE":
        raise RuntimeError(f"BLOCKED FOREGROUND {action} 练习窗失焦")
    if state == "FAIL":
        raise RuntimeError(f"PRODUCT_UI {action} 界面断言失败")
    if not state.startswith("OK "):
        raise RuntimeError(f"PROBE_EXIT {action} 练习窗未正常应答")
    if state != "OK 1":
        raise RuntimeError(f"PRODUCT_POST {action} 同步通知次数异常 {state}")


def observe(pipe, failure):
    check_environment()
    capture(pipe)
    with tempfile.TemporaryDirectory(dir=Path.cwd()) as folder:
        root = Path(folder)
        env = dict(os.environ, LAMPYRIS_SUPPORT_DIR=folder)
        with subprocess.Popen(["./practice"], env=env, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, bufsize=0) as ui:
            try:
                wait_ready(pipe, ui)
                actions = ["demo", "guided", "copy", "month", "key", "quiz"]
                actions += ["fail", "save"] if failure else ["wrong", "retry", "trial"]
                for action in actions:
                    if action == "fail":
                        root.chmod(0o555)
                    try:
                        sample = event(pipe, ui, action)
                    finally:
                        root.chmod(0o700)
                    record = root / "practice-review.tsv"
                    if action == "save" and not (record.is_file() and record.stat().st_size):
                        raise RuntimeError("PRODUCT_SAVE 重试未写入")
                    yield action, sample
            finally:
                close_window(ui)


def run(pipe, diagnostic=False):
    if not diagnostic:
        count = 0
        for failure in (False, True):
            print("保存异常" if failure else "正常")
            for name, sample in observe(pipe, failure):
                print(name, round(len(sample)/RATE, 3))
                count += 1
        if count != 17:
            raise RuntimeError("INCOMPLETE 未执行全部 17 项")
        print("17/17 界面、同步通知、起声与回静默通过；未核听语义")
        return True

    from segments import compare
    matches = segmented = 0
    for failure in (False, True):
        ref = {}
        for number in (1, 2):
            print("保存异常" if failure else "正常", number)
            for name, sample in observe(pipe, failure):
                if number == 1:
                    print(name, round(len(sample)/RATE, 3))
                    ref[name] = sample
                elif name in ref:
                    matches += check(name, ref[name], sample)
                    segmented += compare(name, ref[name], sample)

    print(f"整段 {matches}/17 分段 {segmented}/17")
    if segmented != 17:
        print("REVIEW 波形差异，未确认产品异常")
    return segmented == 17


if __name__ == "__main__":
    with subprocess.Popen(["./tap", sys.argv[1]], stdout=subprocess.PIPE) as tap:
        try:
            success = run(tap.stdout, diagnostic="--compare" in sys.argv)
        finally:
            tap.terminate()
            tap.stdout.close()
    sys.exit(0 if success else 1)
