"""Vary the source selected before a fresh editor is created."""
from batch import SOURCES
from switching import ABC, TARGET, classify

ENTRIES = [TARGET, SOURCES["squirrel"], ABC]


def routes():
    return ENTRIES + ENTRIES[::-1]


def summarize(study):
    from cross import APPS
    expected = [(app,source) for i,source in enumerate(routes())
                for app in (APPS if i%2==0 else APPS[::-1])]
    rows = study["rows"]
    if (not study.get("entry") or study["status"]!="COMPLETE" or not study["restored"]
            or not study["baseline"]["boot"] or [(r[0],r[1]) for r in rows]!=expected or any(len(r)!=4 for r in rows)):
        raise ValueError("窗口切换批次未完成")
    return [(app,source,before,classify(TARGET,value)) for app,source,before,value in rows]


if __name__=="__main__":
    import json
    from pathlib import Path
    import sys
    print(json.dumps(summarize(json.loads((Path(sys.argv[1])/"study.json").read_text())),indent=2))
