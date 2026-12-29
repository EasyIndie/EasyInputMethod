"""Reject incomplete or out-of-order cross-application trials."""
from collections import Counter
import json
from pathlib import Path
import sys

from cross import APPS, CASES, SOURCES


def report(study):
    fixed = study.get("fixed",False)
    orders = [["lampyris"]] if fixed else [list(SOURCES),list(SOURCES)[::-1]]
    if (study["status"] != "COMPLETE" or not study["restored"] or not study["baseline"]["boot"]
            or study["orders"] != orders
            or study["cases"] != [list(c) for c in CASES]):
        raise ValueError("评测未完成、未还原或协议不符")
    rows = iter(study["rows"])
    results = {p:{app:Counter() for app in APPS} for p in orders[0]}
    errors = []
    for n,order in enumerate(study["orders"]):
        for app in (APPS if not n else APPS[::-1]):
            for product in order:
                counts = results[product][app]
                for label,_,target in CASES:
                    row = next(rows,None)
                    if not row or len(row)!=5 or row[:4]!=[n,app,product,label]:
                        raise ValueError("回放缺失或乱序")
                    match = row[4] == target
                    if not match:
                        errors.append(row)
                    if label=="warm":
                        if not match:
                            counts["blocked"] += 1
                            break
                    else:
                        counts["tested"] += 1
                        counts["passed"] += int(match)
    if next(rows,None) is not None:
        raise ValueError("存在多余回放")
    return dict(results=results,errors=errors)


if __name__=="__main__":
    print(json.dumps(report(json.loads((Path(sys.argv[1])/"study.json").read_text())),
                     ensure_ascii=False,indent=2))
