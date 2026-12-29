"""Same-boot macOS panel. Run only via batch.sh with foreground access."""
import hashlib
import json
import os
from pathlib import Path
import signal
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from threading import Event

from live import PROBE, scenarios
from suite import DATA, PRODUCTS, SAMPLES, command, installed, rows, sha, write

SOURCES = dict(lampyris="cn.jokerhub.inputmethod.Lampyris.default",
               qingg="com.aodaren.inputmethod.Qingg", apple="com.apple.inputmethod.SCIM.WBX",
               glimmer="app.glimmer.inputmethod.Hans", squirrel="im.rime.inputmethod.Squirrel.Hans")
APP = Path("/tmp/lampyris-imetype.app/Contents/MacOS/imetype")
CONFIG = Path.home()/"Library/Application Support/Glimmer/config.toml"
TS = PROBE/"bin/tissrc"
RUSAGE = Path(__file__).resolve().with_name("out")/"rusage"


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
    processes = command("ps","-U",str(os.getuid()),"-o","pid=,comm=").splitlines()
    ids = [line.strip().split()[0] for line in processes if line.endswith("/"+names[product])
           and "/Input Methods/" in line]
    if len(ids)!=1:
        return None
    return dict(pid=ids[0], mib=float(command(PROBE/"bin/footprint",ids[0])))


def environment(client=APP):
    pm = command("pmset","-g")
    return dict(boot=hashlib.sha256(command("sysctl","-n","kern.bootsessionuuid").encode()).hexdigest(),
                lamp_config=sha(Path.home()/"Library/Application Support/Lampyris/config.toml"),
                model=command("sysctl","-n","hw.model"), os=command("sw_vers","-buildVersion"),
                power=command("pmset","-g","batt").splitlines()[0],
                policy=[x.strip() for x in pm.splitlines() if "lowpowermode" in x or "powermode" in x],
                client=sha(client), sender=sha(PROBE/"bin/keytopid"), driver=sha(PROBE/"type-session.sh"))


def current():
    return next(x.split()[1] for x in command(TS,"list").splitlines() if x.startswith("current "))


def check(base, expected, source):
    if os.stat("/dev/console").st_uid != os.getuid():
        raise RuntimeError("前台账户已变化")
    if base != expected or current()!=source:
        raise RuntimeError("设备、会话、客户端、供电或输入源发生变化")
    if '"CGSSessionScreenIsLocked"=Yes' in command("ioreg","-n","Root","-d1"):
        raise RuntimeError("屏幕已锁定")


def word_samples():
    codes = {c:k for c,k,*_ in rows(DATA/"B0-runtime.tsv")}
    words = []
    for domain,split,text in rows(DATA.parent/"input-quality.tsv"):
        if split!="holdout":
            continue
        parts = [codes[c] for c in text]
        if len(parts)==2:
            code = parts[0][:2]+parts[1][:2]
        elif len(parts)==3:
            code = parts[0][0]+parts[1][0]+parts[2][:2]
        else:
            code = "".join(k[0] for k in parts[:3]+parts[-1:])
        words.append((domain,code,text))
    if len(words)!=72 or len({t for _,_,t in words})!=72 or any(
            len(k)!=4 or not k.isascii() or not k.isalpha() for _,k,_ in words):
        raise ValueError("留出题集变化")
    return words


def word_tasks():
    words = word_samples()
    return [("warm","g f d ","一地在")] + [
        (f"words{i//9}", "".join(k+" " for _,k,_ in words[i:i+9]),
         "".join(t for _,_,t in words[i:i+9])) for i in range(0,len(words),9)]


def adapted(keys, record):
    if record["keys_seen"]!=len(keys) or record["marked_at_end"] is not False:
        raise ValueError("首轮不完整")
    previous = 0
    auto = set()
    for i,end in record["commit_ends"]:
        if not 1<=i<=len(keys) or end<previous or end>len(record["text"]):
            raise ValueError("提交边界不可信")
        if end>previous and i%5==4:
            auto.add(i)
        previous = end
    if previous!=len(record["text"]):
        raise ValueError("提交边界与终稿不符")
    return "".join(k for i,k in enumerate(keys) if k!=" " or i not in auto)


def choice_tasks():
    return [("warm","g f d ","一地在"),
            ("education","ytfy ","高等教育"),("second","ytfy2","义务教育"),
            ("default","khkh ","跟踪"),("two","khkh2","中路"),
            ("three","khkh3","踌躇"),("next","khkh= ","蹊跷"),
            ("back","khkh=- ","跟踪")]


def resource_order():
    return ["glimmer"] + [p for p in SOURCES if p != "glimmer"]


def resource_tasks():
    cases = scenarios("wubi")
    return [("warm", "g f d ", "一地在"),
            ("load", "".join(k for k,_ in cases), "".join(t for _,t in cases))]


def sample_host(pid, stop):
    samples = []
    start = time.monotonic()
    while True:
        mib = float(command(PROBE/"bin/footprint", pid))
        minutes, seconds = command("ps", "-p", pid, "-o", "time=").split(":")
        samples.append([time.monotonic()-start, mib, 60*int(minutes)+float(seconds)])
        if stop.wait(.5):
            return samples


def endurance_tasks():
    warm, (_, keys, text) = resource_tasks()
    return [warm, ("soak", keys * 8, text * 8)]


def sample_rusage(pid, stop):
    samples = []
    start = time.monotonic()
    while True:
        data = json.loads(command(RUSAGE, pid))
        samples.append(dict(t=round(time.monotonic() - start, 3), rusage=data))
        if stop.wait(.5):
            return samples


PACES = {"warm": (45,95), "steady": (25,50), "fast": (12,23)}


def speed_tasks(n):
    warm, (_,keys,text) = resource_tasks()
    labels = ("fast","steady") if n else ("steady","fast")
    return [warm] + [(label,keys*2,text*2) for label in labels]


def latin_warm(record):
    return (record["text"]=="g f d " and not record["marked_at_end"]
            and record["keys_seen"]==6 and record["current_source"]==SOURCES["glimmer"])


def language_probe(toggle):
    source = SOURCES["glimmer"]
    if os.stat("/dev/console").st_uid != os.getuid() or current()!=source:
        raise RuntimeError("语言探针目标变化")
    keys = ("shiftc;" if toggle else "")+"g f d "
    record = json.loads(command(PROBE/"type-session.sh",keys,"--source",source,"--settle","2",
                                env=dict(os.environ,KEY_HOLD="45",KEY_INTERVAL="95")))
    if record["keys_seen"]!=6 or record["current_source"]!=source or record["thermal_state"]!=0:
        raise RuntimeError("语言探针回读异常")
    return record


def run(out, words=False, recovery=False, choices=False, resources=False, speed=False, endurance=False):
    if os.stat("/dev/console").st_uid != os.getuid():
        raise RuntimeError("当前账户不在前台")
    original = current()
    if '"CGSSessionScreenIsLocked"=Yes' in command("ioreg","-n","Root","-d1"):
        raise RuntimeError("屏幕已锁定")
    config = CONFIG.read_bytes()
    temp = config.replace(b'scheme = ""',b'scheme = "none"').replace(b'wubi = ""',b'wubi = "86"')
    if b'scheme = "none"' not in temp or b'wubi = "86"' not in temp:
        raise ValueError("请核对微明的五笔设置")
    base = environment()
    order = resource_order() if resources else list(SOURCES)
    if not all("enabled "+v in command(TS,"list").splitlines() for v in SOURCES.values()):
        raise RuntimeError("请先启用五款输入源")
    study = dict(schema=3 if words else 2, baseline=base, initial=original, tasks=word_tasks() if words else tasks(), hold=45, gap=95,
                 versions={k:installed(p) for k,p in PRODUCTS.items()}, sources=SOURCES,
                 orders=[order,order[::-1]], started=time.time(), status="BLOCKED",
                 modes=dict(lampyris="mixed",glimmer="86",squirrel="wubi86",qingg="default",apple="WBX"),
                 script=sha(Path(__file__)), heat=command("pmset","-g","therm"),
                 rime=sha(Path.home()/"Library/Rime/wubi86.dict.yaml"))
    if resources:
        study.update(schema=6, tasks=resource_tasks())
    if speed:
        study.update(schema=7, tasks=speed_tasks(0), paces=PACES)
    if endurance:
        study.update(schema=8, tasks=endurance_tasks(), orders=[order])
    if choices:
        study.update(schema=5,tasks=choice_tasks())
    if recovery:
        import recover
        study.update(schema=4,tasks=recover.plans(word_samples()),policy=sha(Path(recover.__file__)))
    study["hosts"] = {k: resource(k) for k in order}
    if resources:
        if not all(study["hosts"].values()):
            raise RuntimeError("缺少当前账户宿主")
        stop = Event()
        with ThreadPoolExecutor(max_workers=5) as pool:
            jobs = {k:pool.submit(sample_host,h["pid"],stop) for k,h in study["hosts"].items()}
            try:
                time.sleep(15)
            finally:
                stop.set()
            study["idle"] = {k:j.result() for k,j in jobs.items()}
    write(out/"study.json",study)
    try:
        for n, sequence in enumerate(study["orders"]):
            for product in sequence:
                source = SOURCES[product]
                if product=="glimmer" and CONFIG.read_bytes()==config:
                    CONFIG.write_bytes(temp)
                    time.sleep(8 if resources or speed or endurance else 3)
                command(TS,"select",source)
                time.sleep(2)
                for label, keys, expected in (speed_tasks(n) if speed else study["tasks"]):
                    if words and n and label!="warm":
                        prior = json.loads((out/f"0-{product}-{label}.json").read_text())
                        keys = adapted(keys,prior["record"])
                    check(environment(),base,source)
                    if product=="glimmer" and CONFIG.read_bytes()!=temp:
                        raise RuntimeError("微明配置变化")
                    load = os.getloadavg()
                    waited=0
                    while (recovery or choices) and load[0] > (os.cpu_count() or 1) and waited<90:
                        print("等待负载回落",load[0],flush=True)
                        time.sleep(5)
                        waited+=5
                        check(environment(),base,source)
                        load=os.getloadavg()
                    if load[0] > (os.cpu_count() or 1):
                        raise RuntimeError("一分钟负载超过逻辑核数")
                    item = dict(keys=keys,waited=waited,start=time.time(), load=load, expected=expected, label=label,
                                product=product, round=n, source=source)
                    hold, gap = PACES[label] if speed else (45,95)
                    item.update(hold=hold, gap=gap)
                    print(n,product,label,flush=True)
                    feedback = recovery and label.startswith("task")
                    options=[]
                    if feedback:
                        directory=out/f"feedback-{n}-{product}-{label}"
                        directory.mkdir(mode=0o700)
                        write(directory/"plan.json",dict(spec=keys,target=expected,direct=bool(n)))
                        options=["--recovery",directory.resolve()]
                    def replay():
                        return json.loads(command(PROBE/"type-session.sh", "g" if feedback else keys,*options,"--source",source,
                                      "--settle","2",env=dict(os.environ,KEY_HOLD=str(hold),KEY_INTERVAL=str(gap),
                                                              KEY_WAIT_ROUNDS="300" if endurance else "60",
                                                              KEY_MAX_WAIT="120" if endurance and label=="soak" else "30")))
                    if (resources and label=="load") or (endurance and label=="soak"):
                        stop = Event()
                        sampler = sample_rusage if endurance else sample_host
                        with ThreadPoolExecutor(max_workers=1) as pool:
                            job = pool.submit(sampler,study["hosts"][product]["pid"],stop)
                            try:
                                data = replay()
                            finally:
                                stop.set()
                            item["samples"] = job.result()
                    else:
                        data = replay()
                    check(environment(),base,source)
                    count = sum(1 if s in ("delete","esc") else len(s) for s in keys.split(";"))
                    if feedback:
                        steps=json.loads((directory/"steps.json").read_text())
                        item["steps"]=steps
                        count=steps[-1]["seen"]
                        item["stable"]=(steps[-1]["text"]==data["text"] and steps[-1]["marked"]==data["marked_at_end"])
                    if data.get("current_source")!=source or data.get("keys_seen")!=count:
                        raise RuntimeError("输入源或按键数量不符")
                    if ((resources or speed or endurance) and product=="glimmer" and label=="warm"
                            and latin_warm(data) and b'mode_switch = "shift"' in config
                            and "language_initial" not in study):
                        study["language_initial"] = data
                        write(out/"study.json",study)
                        study["language_switch"] = language_probe(True)
                        data = language_probe(False)
                        check(environment(),base,source)
                    item.update(record=data, host=resource(product), elapsed=time.time()-item["start"])
                    write(out/f"{n}-{product}-{label}.json",item)
                    if data.get("thermal_state") != 0:
                        raise RuntimeError("温控状态不在正常范围")
                    if (resources or speed or endurance) and label=="warm" and (data.get("text")!=expected or data["marked_at_end"]):
                        print("预热未通过，跳过本轮负载",product,flush=True)
                        break
                    if label=="warm" and data.get("text")!=expected:
                        raise RuntimeError("预热正文不一致，核对输入源")
                    before = study["hosts"][product]
                    if before and (not item["host"] or before["pid"]!=item["host"]["pid"]):
                        raise RuntimeError("宿主进程变化")
        study.update(status="COMPLETE",finished=time.time(),end_heat=command("pmset","-g","therm"))
    finally:
        try:
            if "language_initial" in study:
                command(TS,"select",SOURCES["glimmer"])
                time.sleep(1)
                last = language_probe(False)
                study["language_end"] = last
                if not latin_warm(last):
                    study["language_return"] = language_probe(True)
                    last = language_probe(False)
                study["language_final"] = last
        finally:
            if CONFIG.read_bytes()==temp:
                CONFIG.write_bytes(config)
            command(TS,"select",original)
            verified = ("language_initial" not in study or
                        ("language_final" in study and latin_warm(study["language_final"])))
            study.update(restored=current()==original and CONFIG.read_bytes()==config and verified)
            write(out/"study.json",study)


if __name__ == "__main__":
    if len(sys.argv)!=4 or sys.argv[1]!="--foreground" or sys.argv[3] not in ("--words","--simple","--recovery","--choices","--resources","--speed","--endurance"):
        sys.exit("请使用 batch.sh --foreground")
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(78))
    run(Path(sys.argv[2]),sys.argv[3]=="--words",sys.argv[3]=="--recovery",sys.argv[3]=="--choices",sys.argv[3]=="--resources",sys.argv[3]=="--speed",sys.argv[3]=="--endurance")
