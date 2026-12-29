"""Same-boot macOS panel. Run only via batch.sh with foreground access."""
import hashlib
import json
import os
from pathlib import Path
import signal
import sys
import time

from live import PROBE, scenarios
from suite import PRODUCTS, SAMPLES, command, installed, rows, sha, write

SOURCES = dict(lampyris="cn.jokerhub.inputmethod.Lampyris.default",
               qingg="com.aodaren.inputmethod.Qingg", apple="com.apple.inputmethod.SCIM.WBX",
               glimmer="app.glimmer.inputmethod.Hans", squirrel="im.rime.inputmethod.Squirrel.Hans")
APP = Path("/tmp/lampyris-imetype.app/Contents/MacOS/imetype")
CONFIG = Path.home()/"Library/Application Support/Glimmer/config.toml"
TS = PROBE/"bin/tissrc"


def tasks():
    result = [("warm","g f d ","一地在")]
    simple = scenarios("wubi")
    for i in (0, 2):
        result.append(("simple"+str(i),"".join(k for k,t in simple[i:i+2]),"".join(t for k,t in simple[i:i+2])))
    result.append(("simple4",*simple[4]))
    samples = list(rows(SAMPLES))
    two = [(k,t) for g,k,t in samples if g=="jianma2"][::4]
    result.append(("double","".join(k+" " for k,t in two),"".join(t for k,t in two)))
    result += [("letters","wq vb ip nu jf uj ","你好学习时间"),
               ("number","g1f1d1s1a1","一地在要工"),
               ("correct","wx;delete;q vb jx;delete;f uj ","你好时间"),
               ("cancel","gf;esc;wq vb ","你好"),
               ("punct","wq vb ,ip nu .","你好，学习。"),
               ("words","jhqn fbqr oolg gdrn ","早饭地铁火车天气"),
               ("phrase","khlg tibp ","中国科学院")]
    return result


def resource(product):
    names = dict(lampyris="Lampyris", qingg="Qingg", glimmer="glimmer-macos",
                 apple="SCIM_Extension", squirrel="Squirrel")
    processes = command("ps","-ax","-o","pid=,comm=").splitlines()
    ids = [line.strip().split()[0] for line in processes if line.endswith("/"+names[product])
           and "/Input Methods/" in line]
    if len(ids)!=1:
        return None
    return dict(pid=ids[0], mib=float(command(PROBE/"bin/footprint",ids[0])))


def environment():
    pm = command("pmset","-g")
    return dict(boot=hashlib.sha256(command("sysctl","-n","kern.bootsessionuuid").encode()).hexdigest(),
                lamp_config=sha(Path.home()/"Library/Application Support/Lampyris/config.toml"),
                model=command("sysctl","-n","hw.model"), os=command("sw_vers","-buildVersion"),
                power=command("pmset","-g","batt").splitlines()[0],
                policy=[x.strip() for x in pm.splitlines() if "lowpowermode" in x or "powermode" in x],
                client=sha(APP), sender=sha(PROBE/"bin/keytopid"), driver=sha(PROBE/"type-session.sh"))


def current():
    return next(x.split()[1] for x in command(TS,"list").splitlines() if x.startswith("current "))


def check(base, expected, source):
    if base != expected or current()!=source:
        raise RuntimeError("设备、会话、客户端、供电或输入源发生变化")
    if '"CGSSessionScreenIsLocked"=Yes' in command("ioreg","-n","Root","-d1"):
        raise RuntimeError("屏幕已锁定")


def run(out):
    original = current()
    config = CONFIG.read_bytes()
    temp = config.replace(b'scheme = ""',b'scheme = "none"').replace(b'wubi = ""',b'wubi = "86"')
    if b'scheme = "none"' not in temp or b'wubi = "86"' not in temp:
        raise ValueError("请核对微明的五笔设置")
    base = environment()
    order = list(SOURCES)
    if not all("enabled "+v in command(TS,"list").splitlines() for v in SOURCES.values()):
        raise RuntimeError("请先启用五款输入源")
    study = dict(schema=2, baseline=base, initial=original, tasks=tasks(), hold=45, gap=95,
                 versions={k:installed(p) for k,p in PRODUCTS.items()}, sources=SOURCES,
                 orders=[order,order[::-1]], started=time.time(), status="BLOCKED",
                 modes=dict(lampyris="mixed",glimmer="86",squirrel="wubi86",qingg="default",apple="WBX"),
                 script=sha(Path(__file__)), heat=command("pmset","-g","therm"),
                 rime=sha(Path.home()/"Library/Rime/wubi86.dict.yaml"))
    study["hosts"] = {k: resource(k) for k in order}
    write(out/"study.json",study)
    try:
        for n, sequence in enumerate(study["orders"]):
            for product in sequence:
                source = SOURCES[product]
                if product=="glimmer" and CONFIG.read_bytes()==config:
                    CONFIG.write_bytes(temp)
                    time.sleep(3)
                command(TS,"select",source)
                time.sleep(2)
                for label, keys, expected in study["tasks"]:
                    check(environment(),base,source)
                    if product=="glimmer" and CONFIG.read_bytes()!=temp:
                        raise RuntimeError("微明配置变化")
                    load = os.getloadavg()
                    if load[0] > (os.cpu_count() or 1):
                        raise RuntimeError("一分钟负载超过逻辑核数")
                    item = dict(start=time.time(), load=load, expected=expected, label=label,
                                product=product, round=n, source=source)
                    print(n,product,label,flush=True)
                    data = json.loads(command(PROBE/"type-session.sh", keys,"--source",source,
                                      "--settle","2",env=dict(os.environ,KEY_HOLD="45",KEY_INTERVAL="95")))
                    check(environment(),base,source)
                    count = sum(1 if s in ("delete","esc") else len(s) for s in keys.split(";"))
                    if data.get("current_source")!=source or data.get("keys_seen")!=count:
                        raise RuntimeError("输入源或按键数量不符")
                    item.update(record=data, host=resource(product), elapsed=time.time()-item["start"])
                    write(out/f"{n}-{product}-{label}.json",item)
                    if data.get("thermal_state") != 0:
                        raise RuntimeError("温控状态不在正常范围")
                    if label=="warm" and data.get("text")!=expected:
                        raise RuntimeError("预热正文不一致，核对输入源")
                    before = study["hosts"][product]
                    if before and (not item["host"] or before["pid"]!=item["host"]["pid"]):
                        raise RuntimeError("宿主进程变化")
        study.update(status="COMPLETE",finished=time.time(),end_heat=command("pmset","-g","therm"))
    finally:
        if CONFIG.read_bytes()==temp:
            CONFIG.write_bytes(config)
        command(TS,"select",original)
        study.update(restored=current()==original and CONFIG.read_bytes()==config)
        write(out/"study.json",study)


if __name__ == "__main__":
    if len(sys.argv)!=3 or sys.argv[1]!="--foreground":
        sys.exit("请使用 batch.sh --foreground")
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(78))
    run(Path(sys.argv[2]))
