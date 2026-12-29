"""Validate the full trial sequence before summarizing IME callbacks."""
from collections import Counter, defaultdict
import json
from pathlib import Path
import sys

from context_run import ABC, TARGET, methods, routes


def report(study):
    control = study.get("control", False)
    expected = [(i,source,method) for i,source in enumerate([ABC]*6 if control else routes())
                for method in methods(i,control)]
    if (study["status"]!="COMPLETE" or not study["restored"] or not study["baseline"]["boot"]
            or [tuple(row[:3]) for row in study["rows"]]!=expected):
        raise ValueError("批次未完整恢复或顺序异常")
    result = defaultdict(Counter)
    for n,initial,method,via,source,before,after in study["rows"]:
        group = methods(n,True)[2] if control else initial
        if method!="initial" and (not via or not via["active"] or via["tis"]!=ABC or via["context"]!=ABC):
            raise ValueError("中间源未就绪")
        if not before["active"] or before["output"]!="empty":
            raise ValueError("非空窗口或焦点异常")
        counts = result[group+"/"+method]
        if source!=(initial if method=="initial" else TARGET):
            if after is not None:
                raise ValueError("选源失败仍有正文回放")
            counts["wrong_source"]+=1
            continue
        if not after or not after["active"] or after["keys"]!=6:
            raise ValueError("回读不完整")
        if any(s["tis"]!=source or s["context"]!=source for s in (before,after)):
            counts["disagree"]+=1
        counts[after["output"]]+=1
        counts["marks"]+=after["marks"]
        counts["inserts"]+=after["inserts"]
    return result


if __name__=="__main__":
    print(json.dumps(report(json.loads((Path(sys.argv[1])/"study.json").read_text())),indent=2))
