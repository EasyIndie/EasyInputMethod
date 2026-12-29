"""Run only via cross.sh --foreground, with the user's desktop reserved."""
from contextlib import contextmanager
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
XCODE_APP = Path("/Applications/Xcode.app")
XCODE = XCODE_APP / "Contents/MacOS/Xcode"
CASES = [("warm","g f d ","一地在"), ("word","wq vb ","你好"),
         ("correct","wx;delete;q vb ","你好"), ("cancel","gf;esc;wq vb ","你好"),
         ("select","g1f1d1","一地在"), ("punct","wq vb ,ip nu .","你好，学习。")]
APPS = ["editable","textarea","text"]
EXTENDED_APPS = ["code","search","table"]


def cycle(target, get_source, advance):
    trail = [get_source()]
    for _ in range(12):
        if trail[-1] == target:
            return trail
        if os.stat("/dev/console").st_uid != os.getuid():
            raise RuntimeError("前台账户变化")
        advance()
        trail.append(get_source())
        if len(trail) >= 5 and trail[-5:] == [trail[-1]] * 5:
            break
    if trail[-1]!=target:
        raise RuntimeError("系统快捷键未到达目标源 "+str(trail))
    return trail


@contextmanager
def language_check(study,n,kind,product,send,read):
    if product!="glimmer" or not study.get("language_check"):
        yield
        return

    def probe():
        if read()!="":
            raise RuntimeError("语言检查前非空")
        send("g f d ")
        time.sleep(.5)
        text = read()
        send(clear_keys(kind))
        time.sleep(.2)
        if read()!="":
            raise RuntimeError("语言检查未清空")
        return text

    initial = probe()
    row = dict(round=n,app=kind,initial=initial)
    study["languages"].append(row)
    if initial not in ("g f d ","g f d\xa0") or b'mode_switch = "shift"' not in CONFIG.read_bytes():
        yield
        return
    send("shiftc")
    try:
        time.sleep(.5)
        yield
    finally:
        send("shiftc")
        time.sleep(.5)
        row["final"] = probe()
        if row["final"]!=initial:
            raise RuntimeError("微明原始语言输出未恢复")


def text_pids():
    return {line.split()[0] for line in command("ps","-U",str(os.getuid()),"-o","pid=,comm=").splitlines()
            if line.endswith(str(TEXT))}


def xcode_pids():
    return {line.split()[0] for line in command("ps","-U",str(os.getuid()),"-o","pid=,comm=").splitlines()
            if line.endswith(str(XCODE))}


def xcode_related_pids():
    return {line.split()[0] for line in command("ps","-U",str(os.getuid()),"-o","pid=,comm=").splitlines()
            if "/Applications/Xcode.app/" in line}


def stop_xcode(before):
    for pid in xcode_related_pids() - before:
        try:
            os.kill(int(pid),signal.SIGTERM)
        except ProcessLookupError:
            pass
    time.sleep(1)
    for pid in xcode_related_pids() - before:
        try:
            os.kill(int(pid),signal.SIGKILL)
        except ProcessLookupError:
            pass


def launch(kind, root, token):
    if kind == "text":
        path = root/(token+".txt")
        path.write_text("")
        before = text_pids()
        command("open","-n","-a","TextEdit",path,"--args","-ApplePersistenceIgnoreState","YES")
        time.sleep(2)
        pid, = text_pids()-before
        return pid, None
    if kind == "code":
        path = root/(token+".swift")
        path.write_text("")
        before = xcode_pids()
        command("open","-n","-a",str(XCODE_APP),path,"--args","-ApplePersistenceIgnoreState","YES")
        for _ in range(80):
            time.sleep(.5)
            pid = xcode_pids()-before
            if pid:
                return pid.pop(), None
        raise RuntimeError("Xcode 未启动临时文稿")
    page = root/(token+".html")
    if kind == "search":
        area = '<input type="search" autofocus style="width:90%;font-size:18px">'
    elif kind == "table":
        area = ('<table border="1" style="width:90%"><tr>'
                '<td style="width:40%"><input type="text" autofocus style="width:100%;font-size:18px"></td>'
                '<td>表格对照</td></tr></table>')
    else:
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


def clear_keys(kind):
    if kind == "editable":
        return "esc;tab"
    if kind == "code":
        return "cmd+a;delete"
    return "esc;cmd+a;delete"



def code_window(out, n, study):
    focus = out/"focus"
    for product in study["orders"][n]:
        source = SOURCES[product]
        command(TS,"select",source)
        time.sleep(1)
        check(environment(focus),study["baseline"],source)
        study.setdefault("preloaded",[]).append([n,"code",product,current()])
        token = out.name+"-code"+str(n)+"-"+product
        before_xcode = xcode_related_pids()
        with tempfile.TemporaryDirectory(dir=out,ignore_cleanup_errors=True) as tmp:
            pid,proc = launch("code",Path(tmp),token)
            try:
                def read():
                    value = json.loads(command(focus,pid,token,"read"))
                    return value.strip("\n")
                for _ in range(60):
                    time.sleep(.5)
                    try:
                        command(focus,pid,token,"activate")
                        if read() == "":
                            break
                    except subprocess.CalledProcessError:
                        pass
                else:
                    raise RuntimeError("未确认空白测试区 code")
                check(environment(focus),study["baseline"],source)
                def send(keys):
                    if current()!=source or os.stat("/dev/console").st_uid!=os.getuid():
                        raise RuntimeError("账户或输入源变化")
                    read()
                    command(PROBE/"bin/keytopid",pid,keys,"30","60","--hid")
                send("ctrl")
                time.sleep(.35)
                with language_check(study,n,"code",product,send,read):
                    for label,keys,target in CASES:
                        if read()!="":
                            raise RuntimeError("测试区非空")
                        send(keys)
                        time.sleep(.35)
                        value = read()
                        time.sleep(.15)
                        if read()!=value or current()!=source:
                            raise RuntimeError("回读不稳定")
                        print(n,"code",product,label,value==target,flush=True)
                        study["rows"].append([n,"code",product,label,value])
                        send(clear_keys("code"))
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
                elif pid in xcode_pids():
                    os.kill(int(pid),signal.SIGTERM)
                    for _ in range(20):
                        time.sleep(.25)
                        if pid not in xcode_pids():
                            break
                    else:
                        os.kill(int(pid),signal.SIGKILL)
                stop_xcode(before_xcode)

def window(out, kind, n, study):
    if kind == "code":
        return code_window(out,n,study)
    token = out.name+"-"+kind+str(n)
    focus = out/"focus"
    with tempfile.TemporaryDirectory(dir=out,ignore_cleanup_errors=True) as tmp:
        pid, proc = launch(kind,Path(tmp),token)
        owned = proc is not None
        try:
            def read():
                value = json.loads(command(focus,pid,token,"read"))
                if kind == "code" and value.endswith("\n"):
                    value = value[:-1]
                return value
            for _ in range(60 if kind == "code" else 16):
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
            if study.get("entry"):
                check(environment(focus),study["baseline"],study["before"])
                while os.getloadavg()[0]>os.cpu_count():
                    if study.get("waited",0)>=180:
                        raise RuntimeError("负载超限")
                    time.sleep(5)
                    study["waited"] = study.get("waited",0)+5
                study.setdefault("loads",[]).append(os.getloadavg()[0])
                if current()!=study["before"] or read()!="":
                    raise RuntimeError("窗口或初始源变化")
                command(PROBE/"bin/keytopid",pid,"g f d ","30","60","--hid")
                time.sleep(.5)
                initial_text = read()
                if current()!=study["before"]:
                    raise RuntimeError("初始源变化")
                command(PROBE/"bin/keytopid",pid,"esc;tab" if kind=="editable" else "esc;cmd+a;delete","30","60","--hid")
                time.sleep(.2)
                if read()!="":
                    raise RuntimeError("初始回读未清空")
            if study.get("switch"):
                from switching import exercise
                return exercise(out,kind,pid,read,study)
            for product in study["orders"][0 if study.get("entry") else n]:
                source = SOURCES[product]
                if study.get("selector")=="system":
                    def advance():
                        command(focus,pid,token,"prev" if kind == "code" else "next")
                        time.sleep(.4)
                    trail = cycle(source,current,advance)
                    study["trails"].append([n,kind,product,trail])
                elif not study.get("fixed") or study.get("entry"):
                    command(TS,"select","com.apple.keylayout.ABC")
                    time.sleep(.4)
                    command(TS,"select",source)
                time.sleep(1)
                check(environment(focus),study["baseline"],source)
                while os.getloadavg()[0] > os.cpu_count():
                    if study.get("waited",0)>=180:
                        raise RuntimeError("负载超限")
                    time.sleep(5)
                    study["waited"] = study.get("waited",0)+5
                    check(environment(focus),study["baseline"],source)
                def send(keys):
                    if current()!=source or os.stat("/dev/console").st_uid!=os.getuid():
                        raise RuntimeError("账户或输入源变化")
                    read()
                    command(PROBE/"bin/keytopid",pid,keys,"30","60","--hid")
                send("ctrl")
                time.sleep(.35)
                with language_check(study,n,kind,product,send,read):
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
                        if study.get("entry"):
                            study["rows"].append([kind,study["before"],initial_text,value])
                            send(clear_keys(kind))
                            time.sleep(.2)
                            if read()!="" or resource(product)["pid"]!=study["hosts"][product]["pid"]:
                                raise RuntimeError("窗口清场或进程身份异常")
                            write(out/"study.json",study)
                            return
                        study["rows"].append([n,kind,product,label,value])
                        send(clear_keys(kind))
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
            elif owned and kind == "code" and pid in xcode_pids():
                os.kill(int(pid),signal.SIGTERM)
                for _ in range(20):
                    time.sleep(.25)
                    if pid not in xcode_pids():
                        break
                else:
                    os.kill(int(pid),signal.SIGKILL)
            elif owned and pid in text_pids():
                os.kill(int(pid),signal.SIGTERM)
                time.sleep(.6)


def run(out, fixed=False, switching=False, entry=False, glimmer=False, extended=False):
    original = current()
    base = environment(out/"focus")
    check(base,base,original)
    config = CONFIG.read_bytes()
    temp = config.replace(b'scheme = ""',b'scheme = "none"').replace(b'wubi = ""',b'wubi = "86"')
    if b'scheme = "none"' not in temp or b'wubi = "86"' not in temp:
        raise ValueError("微明配置不符")
    apps = EXTENDED_APPS if extended else APPS
    study = dict(baseline=base, initial=original, orders=[list(SOURCES),list(SOURCES)[::-1]],
                 versions={p:installed(v) for p,v in PRODUCTS.items()}, started=time.time(),
                 hosts={p:resource(p) for p in SOURCES}, clients=[sha(TEXT),sha(CHROME)],
                 apps=apps, status="BLOCKED", rows=[], cases=CASES)
    if not all(study["hosts"].values()):
        raise RuntimeError("缺少宿主")
    try:
        if fixed:
            if original!=SOURCES["lampyris"]:
                raise RuntimeError("需已选萤火虫")
            study.update(fixed=True,switch=switching,orders=[["lampyris"]])
            if entry:
                from entry import routes
                study["entry"] = True
                for i,source in enumerate(routes()):
                    for kind in (apps if i%2==0 else apps[::-1]):
                        command(TS,"select",source)
                        time.sleep(.5)
                        check(environment(out/"focus"),base,source)
                        study["before"] = source
                        window(out,kind,i,study)
            else:
                for kind in apps:
                    window(out,kind,0,study)
            study.update(status="COMPLETE",finished=time.time())
            return
        import plistlib
        hotkeys = plistlib.loads(command("defaults","export","com.apple.symbolichotkeys","-").encode())
        shortcut = hotkeys["AppleSymbolicHotKeys"]["61"]
        if not shortcut["enabled"] or shortcut["value"]["parameters"]!=[32,49,786432]:
            raise RuntimeError("需启用 Control + Option + 空格选择下一个输入源")
        study.update(selector="system",trails=[],language_check=True,languages=[])
        if extended:
            study.update(external_apps=["code"],preloaded=[])
        if glimmer:
            study.update(single_glimmer=True,orders=[["glimmer"],["glimmer"]])
        CONFIG.write_bytes(temp)
        time.sleep(4)
        for n in range(2):
            for kind in (apps if n==0 else apps[::-1]):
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
    run(Path(sys.argv[1]),sys.argv[2:] in (["--fixed"],["--switch"],["--entry"]),sys.argv[2:]==["--switch"],sys.argv[2:]==["--entry"],sys.argv[2:]==["--glimmer"],sys.argv[2:]==["--extended"])
