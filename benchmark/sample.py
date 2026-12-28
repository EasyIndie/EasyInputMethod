"""Non-suspending sampling of one explicitly identified macOS host."""
import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]


def read(*args):
    return subprocess.check_output(args, text=True).strip()


def identity(pid):
    return read("ps", "-p", pid, "-o", "lstart=,comm=")


def measure(pid, seconds, interval, folder):
    if seconds < interval or interval < 1:
        raise ValueError("采样时长不得短于间隔，间隔至少一秒")
    exe = Path(read("ps", "-p", pid, "-o", "comm="))
    key = identity(pid)
    folder.mkdir(parents=True, exist_ok=False)
    info = dict(pid=pid, executable=exe.name, sha256=hashlib.sha256(exe.read_bytes()).hexdigest(),
                os=read("sw_vers", "-buildVersion"), started=time.time(), interval=interval,
                duration=seconds, workload="uncontrolled")
    (folder / "identity.json").write_text(json.dumps(info, indent=2))
    values = []
    start = time.monotonic()
    with (folder / "samples.csv").open("w") as file:
        writer = csv.writer(file)
        writer.writerow(["elapsed_s", "footprint_mib", "ps_cpu_percent"])
        while True:
            if identity(pid) != key:
                raise SystemExit("进程身份变化，采样中止")
            value = float(read(ROOT / "tools/macos-probe/bin/footprint", pid))
            cpu = float(read("ps", "-p", pid, "-o", "%cpu="))
            t = time.monotonic() - start
            if identity(pid) != key or t > len(values) * interval + max(1, interval / 2):
                raise SystemExit("采样中断或身份变化")
            values.append(value)
            writer.writerow([round(t, 3), value, cpu])
            file.flush()
            if t >= seconds:
                break
            time.sleep(max(0, min(seconds, len(values) * interval) - t))
    k = max(1, len(values) // 4)
    info.update(samples=len(values), peak_mib=max(values), median_mib=statistics.median(values),
                tail_mib=round(statistics.mean(values[-k:]), 2),
                delta_quarters_mib=round(statistics.mean(values[-k:]) - statistics.mean(values[:k]), 2))
    (folder / "summary.json").write_text(json.dumps(info, indent=2))
    print(info)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("pid", type=int)
    parser.add_argument("--seconds", type=int, default=1800)
    parser.add_argument("--interval", type=int, default=10)
    args = parser.parse_args()
    if args.pid <= 0:
        parser.error("PID 必须为正数")
    os.umask(0o077)
    measure(str(args.pid), args.seconds, args.interval, ROOT / "benchmark/out" / f"host-{time.time_ns()}")
