"""Score returned source identity separately from editor content."""
from collections import Counter
import json
from pathlib import Path
import sys

from cross import APPS
from switching import TARGET, classify, plan


def report(study):
    expected = [(app,path) for app in APPS for path in plan()]
    if (not study.get("switch") or not study["restored"] or study["status"]!="COMPLETE"
            or study["initial"]!=TARGET or not study["baseline"]["boot"]
            or len(study["loads"])!=len(expected)
            or [tuple(r[:2]) for r in study["rows"]]!=expected):
        raise ValueError("切换对照批次不完整或未恢复")
    counts = {k:Counter() for k in plan()}
    for kind,method,source,value,control in study["rows"]:
        if (source==TARGET)!=isinstance(value,str) or (method=="typed")!=isinstance(control,str):
            raise ValueError("输入源与投键记录不符")
        if method=="typed":
            counts[method]["abc_"+classify(TARGET,control)] += 1
        counts[method][classify(source,value)] += 1
    return counts


if __name__=="__main__":
    print(json.dumps(report(json.loads((Path(sys.argv[1])/"study.json").read_text())),indent=2))
