"""Static word presence and best-case segmentation, never candidate accuracy."""
import json
from collections import Counter, defaultdict
from pathlib import Path

from audit import dictionary
from suite import DATA, SAMPLES, rows, sha


def minimum(text, cost):
    # Fixed one selection per segment; do not assume unique-code auto-commit.
    best = {0:(0,0)}
    for end in range(1,len(text)+1):
        candidates = [(keys+cost[text[start:end]]+1,parts+1)
                      for start,(keys,parts) in best.items() if text[start:end] in cost]
        if candidates:
            best[end] = min(candidates)
    return best.get(len(text))


def evaluate():
    samples = DATA.parent/"input-quality.tsv"
    tables = {"lampyris": DATA/"wubi86-core.tsv",
              "squirrel": Path.home()/"Library/Rime/wubi86.dict.yaml"}
    known = {t for group,_,t in rows(SAMPLES) if group in ("word2","word2v","word34")}
    costs = {}
    result = {}
    for name,path in tables.items():
        cost = {}
        for code,targets in dictionary(path,name=="squirrel").items():
            for text in targets:
                cost[text] = min(len(code),cost.get(text,len(code)))
        costs[name] = cost
        result[name] = dict(sha256=sha(path), groups=defaultdict(Counter))
    pairs = defaultdict(Counter)
    for domain,split,text in rows(samples):
        groups = [split]
        if split=="holdout":
            groups.append(domain)
            groups.append("replayed" if text in known else "unreplayed")
        for group in groups:
            a,b = [text in cost for cost in costs.values()]
            pairs[group]["both" if a and b else "lampyris" if a else "squirrel" if b else "neither"]+=1
            for name,cost in costs.items():
                stats = result[name]["groups"][group]
                stats["total"]+=1
                stats["whole"]+=int(text in cost)
                path = minimum(text,cost)
                if path is not None:
                    stats["reachable"]+=1
                    stats["chars"]+=len(text)
                    stats["keys"]+=path[0]
                    stats["segments"]+=path[1]
    return dict(samples=sha(samples), pairs=pairs, results=result)


if __name__=="__main__":
    print(json.dumps(evaluate(),ensure_ascii=False,indent=2))
