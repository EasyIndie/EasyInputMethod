"""Paired source switching in an already verified, disposable editor."""
import os
import time

from batch import PROBE, SOURCES, TS, check, current, environment, resource
from suite import command, write

ABC = "com.apple.keylayout.ABC"
TARGET = SOURCES["lampyris"]
PATHS = ("direct","wait","typed","shortcut","other")


def plan():
    return ("fixed",) + PATHS + PATHS[::-1]


def classify(source, text):
    if source != TARGET:
        return "wrong_source"
    if text == "一地在":
        return "chinese"
    if text in ("g f d ","g f d\xa0"):
        return "latin"
    return "other"


def exercise(out, kind, pid, read, study):
    def send(keys, source):
        if current()!=source or os.stat("/dev/console").st_uid!=os.getuid():
            raise RuntimeError("账户或输入源变化")
        read()
        command(PROBE/"bin/keytopid",pid,keys,"30","60","--hid")

    def probe(source):
        if read()!="":
            raise RuntimeError("编辑区非空")
        send("g f d ",source)
        time.sleep(.35)
        value = read()
        time.sleep(.15)
        if read()!=value or current()!=source:
            raise RuntimeError("回读不稳定")
        send("esc;tab" if kind=="editable" else "esc;cmd+a;delete",source)
        time.sleep(.2)
        if read()!="":
            raise RuntimeError("清空失败")
        return value

    for method in plan():
        while os.getloadavg()[0] > os.cpu_count():
            if study.get("waited",0)>=75:
                raise RuntimeError("负载超限")
            time.sleep(5)
            study["waited"] = study.get("waited",0)+5
        study.setdefault("loads",[]).append(os.getloadavg()[0])
        check(environment(out/"focus"),study["baseline"],TARGET)
        if resource("lampyris")["pid"]!=study["hosts"]["lampyris"]["pid"]:
            raise RuntimeError("输入法进程变化")
        control = None
        if method!="fixed":
            via = SOURCES["qingg"] if method=="other" else ABC
            command(TS,"select",via)
            time.sleep(.4)
            if current()!=via:
                raise RuntimeError("中间输入源未切换")
            if method=="typed":
                control = probe(via)
            if method=="shortcut":
                send("ctrl+space",via)
            else:
                command(TS,"select",TARGET)
        time.sleep(3 if method=="wait" else 1)
        source = current()
        value = None
        if source==TARGET:
            send("ctrl",TARGET)
            time.sleep(.35)
            value = probe(TARGET)
        else:
            command(TS,"select",TARGET)
            time.sleep(1)
        check(environment(out/"focus"),study["baseline"],TARGET)
        result = classify(source,value)
        print(kind,method,result,flush=True)
        study["rows"].append([kind,method,source,value,control])
        write(out/"study.json",study)
