"""Feedback policy for the benchmark's own empty input client."""
import json
from pathlib import Path
import re
import sys
import time

from suite import DATA, command, rows, write

TARGETS = ("早饭","打车","周报","月报","签到","死锁","重试","线程",
           "公共卫生","环境保护","义务教育","远程办公")


def plans(samples):
    words = {t:k for _,k,t in samples}
    codes = {}
    for c,full,*extra in rows(DATA/"B0-runtime.tsv"):
        short = [v for v in extra[-1].split("/") if v not in ("","-")]
        codes[c] = min([full]+short,key=len)
    return [("warm","g f d ","一地在")] + [
        (f"task{i}",words[t]+":"+",".join(codes[c] for c in t),t)
        for i,t in enumerate(TARGETS)] + [("second","ytfy2","义务教育")]


def play(send, spec, target, direct):
    word,letters = spec.split(":")
    if not direct:
        state = send(word,"word")
        pending = state["marked"]
        if pending:
            state = send("space","confirm")
        if state==dict(text=target,marked=False):
            return
        if state["marked"]:
            state = send("esc","cancel")
        if state["marked"] or len(state["text"])>10:
            return
        if state["text"]:
            state = send(";".join(["delete"]*len(state["text"])),"erase")
        if state["text"] or state["marked"]:
            return
    for code in letters.split(","):
        state = send(code,"letter")
        if state["marked"]:
            state = send("space","choose")
        if state["marked"]:
            return


def main(pid, folder, source, out):
    probe=Path(__file__).resolve().parents[1]/"tools/macos-probe/bin"
    plan=json.loads((folder/"plan.json").read_text())
    log=[]
    count=0
    def send(keys, stage):
        nonlocal count
        if (not re.fullmatch(r"[a-z]{1,4}|space|esc|delete(;delete)*",keys)
                or not pid.isdecimal() or out.exists()
                or f"current {source}" not in command(probe/"tissrc","list").splitlines()):
            raise ValueError("回放前置条件变化")
        count+=sum(1 if k in ("space","delete","esc") else len(k) for k in keys.split(";"))
        command(probe/"keytopid",pid,keys,"45","95","--hid")
        deadline=time.monotonic()+1
        while time.monotonic()<deadline:
            f=folder/"state.json"
            if f.exists():
                state=json.loads(f.read_text())
                if state["seen"]==count:
                    log.append(dict(keys=keys,stage=stage,**state))
                    return dict(text=state["text"],marked=state["marked"])
            time.sleep(.02)
        raise RuntimeError("反馈不完整，停止投键")
    play(send,plan["spec"],plan["target"],plan["direct"])
    write(folder/"steps.json",log)


if __name__=="__main__":
    main(sys.argv[1],Path(sys.argv[2]),sys.argv[3],Path(sys.argv[4]))
