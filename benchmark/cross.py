"""Run only via cross.sh --foreground, with the user's desktop reserved."""
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time

from batch import CONFIG, PROBE, SOURCES, TS, check, current, environment, resource
from suite import PRODUCTS, command, installed, sha, write

CHROME = Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
TEXT = Path("/System/Applications/TextEdit.app/Contents/MacOS/TextEdit")
CASES = [("warm","g f d ","一地在"), ("word","wq vb ","你好"),
         ("correct","wx;delete;q vb ","你好"), ("cancel","gf;esc;wq vb ","你好"),
         ("select","g1f1d1","一地在"), ("punct","wq vb ,ip nu .","你好，学习。")]
APPS = ["editable","textarea","text"]


def text_pids():
    return {line.split()[0] for line in command("ps","-U",str(os.getuid()),"-o","pid=,comm=").splitlines()
            if line.endswith(str(TEXT))}


def launch(kind, root, token):
    if kind == "text":
        path = root/(token+".txt")
        path.write_text("")
        before = text_pids()
        command("open","-n","-a","TextEdit",path,"--args","-ApplePersistenceIgnoreState","YES")
        time.sleep(2)
        pid, = text_pids()-before
        return pid, None
    page = root/(token+".html")
    area = ('<textarea autofocus style="width:90%;height:60vh"></textarea>' if kind=="textarea"
            else '<div contenteditable="true" role="textbox" aria-multiline="true" autofocus style="height:60vh"></div>')
    if kind == "editable":
        area += """<script>document.querySelector('div').addEventListener('keydown', e => {
          if (e.key === 'Tab') { e.preventDefault(); e.currentTarget.replaceChildren(); }
        })</script>"""
    page.write_text('<meta charset="utf-8"><title>'+token+'</title>'+area)
    proc = subprocess.Popen([str(CHROME),"--user-data-dir="+str(root/"profile"),
        "--no-first-run","--no-default-browser-check","--disable-background-networking",
        "--disable-sync","--force-renderer-accessibility","--app="+page.as_uri()],
        stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    return str(proc.pid),proc


def window(out, kind, n, study):
    token = out.name+"-"+kind+str(n)
    focus = out/"focus"
    with tempfile.TemporaryDirectory(dir=out,ignore_cleanup_errors=True) as tmp:
        pid, proc = launch(kind,Path(tmp),token)
        owned = proc is not None
        try:
            def read():
                return json.loads(command(focus,pid,token,"read"))
            for _ in range(16):
                time.sleep(.5)
                try:
                    command(focus,pid,token,"activate")
                    if read()=="":
                        owned = True
                        break
                except subprocess.CalledProcessError:
                    pass
            else:
                raise RuntimeError("未确认空白测试区 "+kind)
            for product in study["orders"][n]:
                source = SOURCES[product]
                if not study.get("fixed"):
                    command(TS,"select","com.apple.keylayout.ABC")
                    time.sleep(.4)
                    command(TS,"select",source)
                time.sleep(1)
                check(environment(focus),study["baseline"],source)
                if os.getloadavg()[0] > os.cpu_count():
                    raise RuntimeError("负载超限")
                def send(keys):
                    if current()!=source or os.stat("/dev/console").st_uid!=os.getuid():
                        raise RuntimeError("账户或输入源变化")
                    read()
                    command(PROBE/"bin/keytopid",pid,keys,"30","60","--hid")
                send("ctrl")
                time.sleep(.35)
                for label,keys,target in CASES:
                    if read()!="":
                        raise RuntimeError("测试区非空")
                    send(keys)
                    time.sleep(.35)
                    value = read()
                    time.sleep(.15)
                    if read()!=value or current()!=source:
                        raise RuntimeError("回读不稳定")
                    print(n,kind,product,label,value==target,flush=True)
                    study["rows"].append([n,kind,product,label,value])
                    send("esc;tab" if kind=="editable" else "esc;cmd+a;delete")
                    time.sleep(.15)
                    if read()!="":
                        raise RuntimeError("未清空")
                    if label=="warm" and value!=target:
                        break
                check(environment(focus),study["baseline"],source)
                if resource(product)["pid"]!=study["hosts"][product]["pid"]:
                    raise RuntimeError("宿主变化")
                write(out/"study.json",study)
        finally:
            if proc is not None:
                proc.terminate()
                proc.wait(timeout=10)
                time.sleep(2)
            elif owned and pid in text_pids():
                os.kill(int(pid),signal.SIGTERM)
                time.sleep(.6)


def run(out, fixed=False):
    original = current()
    base = environment(out/"focus")
    check(base,base,original)
    config = CONFIG.read_bytes()
    temp = config.replace(b'scheme = ""',b'scheme = "none"').replace(b'wubi = ""',b'wubi = "86"')
    if b'scheme = "none"' not in temp or b'wubi = "86"' not in temp:
        raise ValueError("微明配置不符")
    study = dict(baseline=base, initial=original, orders=[list(SOURCES),list(SOURCES)[::-1]],
                 versions={p:installed(v) for p,v in PRODUCTS.items()}, started=time.time(),
                 hosts={p:resource(p) for p in SOURCES}, clients=[sha(TEXT),sha(CHROME)],
                 status="BLOCKED", rows=[], cases=CASES)
    if not all(study["hosts"].values()):
        raise RuntimeError("缺少宿主")
    try:
        if fixed:
            if original!=SOURCES["lampyris"]:
                raise RuntimeError("需已选萤火虫")
            study.update(fixed=True,orders=[["lampyris"]])
            for kind in APPS:
                window(out,kind,0,study)
            study.update(status="COMPLETE",finished=time.time())
            return
        CONFIG.write_bytes(temp)
        time.sleep(4)
        for n in range(2):
            for kind in (APPS if n==0 else APPS[::-1]):
                if CONFIG.read_bytes()!=temp:
                    raise RuntimeError("微明配置变化")
                window(out,kind,n,study)
        study.update(status="COMPLETE",finished=time.time())
    finally:
        if not fixed and CONFIG.read_bytes()==temp:
            CONFIG.write_bytes(config)
        if current()!=original:
            command(TS,"select",original)
        study.update(restored=current()==original and CONFIG.read_bytes()==config)
        write(out/"study.json",study)


if __name__=="__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(78))
    run(Path(sys.argv[1]),sys.argv[2:]==["--fixed"])
