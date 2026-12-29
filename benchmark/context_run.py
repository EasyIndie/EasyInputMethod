"""Own a private AppKit process and compare source selection paths."""
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

from batch import PROBE, SOURCES, TS, check, current, environment, resource
from suite import command, write
from switching import TARGET, ABC


def routes():
    order = [TARGET, ABC, SOURCES["squirrel"]]
    return order + order[::-1]


def methods(n, control):
    if not control:
        return ["initial","external","tis","local","repeat"]
    return ["external","delayed",("tis","shortcut","local","local","shortcut","tis")[n],"repeat"]


def trial(out, binary, initial, n, study):
    def select(source):
        command(TS,"select",source)
        time.sleep(.55)
        check(environment(binary),study["baseline"],source)

    select(initial)
    proc = subprocess.Popen([binary,out])
    serial = 0
    def ask(action="read"):
        nonlocal serial
        serial += 1
        message = f"{n}.{serial} {action}"
        (out/"pending").write_text(message)
        os.replace(out/"pending",out/"request")
        for _ in range(80):
            if proc.poll() is not None:
                raise RuntimeError("探针退出")
            time.sleep(.04)
            if (out/"response").exists():
                result = json.loads((out/"response").read_text())
                if result["request"]==message:
                    if not result["active"]:
                        raise RuntimeError("焦点变化")
                    return result
        raise RuntimeError("探针超时")

    try:
        time.sleep(1.5)
        for method in methods(n,study.get("control")):
            if os.getloadavg()[0]>os.cpu_count():
                raise RuntimeError("负载过高")
            if ask("reset")["output"]!="empty":
                raise RuntimeError("清场失败")
            via = None
            if method!="initial":
                select(ABC)
                via = ask()
                if method=="shortcut":
                    command(PROBE/"bin/keytopid",str(proc.pid),"ctrl+space","30","60","--hid")
                elif method in ("external","repeat","delayed"):
                    command(TS,"select",TARGET)
                else:
                    ask(method)
                time.sleep(3 if method=="delayed" else 1)
            expected = initial if method=="initial" else TARGET
            source = current()
            check(environment(binary),study["baseline"],source)
            before = ask()
            after = None
            if source==expected:
                command(PROBE/"bin/keytopid",str(proc.pid),"ctrl;g f d ","30","60","--hid")
                time.sleep(.5)
                after = ask()
                check(environment(binary),study["baseline"],source)
                if after["keys"]!=6 or resource("lampyris")["pid"]!=study["pid"]:
                    raise RuntimeError("按键或宿主异常")
            print(n,method,source,before["context"],after and (after["output"],after["marks"]),flush=True)
            study["rows"].append([n,initial,method,via,source,before,after])
            write(out/"study.json",study)
    finally:
        proc.terminate()
        proc.wait(timeout=5)


def run(out, control=False):
    binary = out/"Context.app/Contents/MacOS/Context"
    original = current()
    study = dict(control=control,initial=original,baseline=environment(binary),status="BLOCKED",rows=[],
                 pid=resource("lampyris")["pid"])
    check(environment(binary),study["baseline"],original)
    try:
        for n,initial in enumerate([ABC]*6 if control else routes()):
            trial(out,binary,initial,n,study)
        study["status"]="COMPLETE"
    finally:
        command(TS,"select",original)
        study["restored"] = current()==original
        write(out/"study.json",study)


if __name__=="__main__":
    signal.signal(signal.SIGTERM,lambda *_:sys.exit(78))
    run(Path(sys.argv[1]),sys.argv[2:]==["--control"])
