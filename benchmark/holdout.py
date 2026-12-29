"""Reproduce isolated Lampyris lookup and optimal segmented input for the holdout."""
import json
import tempfile
from collections import Counter, defaultdict
from pathlib import Path
from batch import word_samples
from lexicon import minimum
from suite import DATA, HERE, command, rows, sha


def probe():
    words=word_samples()
    chars={c for _,_,word in words for c in word}
    items={(code,c) for code,c,*_ in rows(DATA/"wubi86-core.tsv") if c in chars}
    items.update((k,t) for _,k,t in words)
    readings={}
    for k,c,w in rows(DATA/"pinyin-chars.tsv"):
        if c in chars and (c not in readings or int(w)>readings[c][0]):
            readings[c]=int(w),k
    spelling={word:"".join(readings[c][1] for c in word) for _,_,word in words}
    # Use the contextual reading for retry.
    spelling["重试"]="chongshi"
    batch=[(mode,k,t) for mode in ("wubi","mixed") for k,t in sorted(items)]
    batch += [(mode,k,t) for mode in ("pinyin","mixed") for t,k in spelling.items()]
    payload="".join("\t".join(row)+"\n" for row in batch)
    engine=HERE/"out/engine"
    with tempfile.TemporaryDirectory() as tmp:
        output=command(engine,Path(tmp)/"config.toml",DATA,input=payload).splitlines()[1:]
    if len(output)!=len(batch):
        raise ValueError("回放被截断")
    scores={}
    for case,line in zip(batch,output):
        rank,auto,_=line.split("\t")
        scores[case]=(int(rank),int(auto))
    result={}
    for mode in ("wubi","mixed"):
        costs={}
        for k,t in items:
            rank,auto=scores[mode,k,t]
            if 0<rank<=7:
                costs[t]=min(costs.get(t,100),len(k)-auto)
        groups=defaultdict(Counter)
        for domain,k,t in words:
            rank,auto=scores[mode,k,t]
            py=scores["mixed" if mode=="mixed" else "pinyin",spelling[t],t][0]
            path=minimum(t,costs)
            for name in (domain,"all"):
                g=groups[name]
                g["total"]+=1
                g["first"]+=int(rank==1)
                g["top7"]+=int(0<rank<=7)
                g["reachable"]+=int(rank>0)
                g["auto_hit"]+=int(auto and rank==1)
                g["py_top7"]+=int(0<py<=7)
                g["py_extra"]+=int(not 0<rank<=7 and 0<py<=7)
                if path:
                    g["segmented"]+=1
                    g["keys"]+=path[0]
                    g["chars"]+=len(t)
        result[mode]=groups
    return dict(binary=sha(engine),counts=result,spellings=spelling)


if __name__=="__main__":
    print(json.dumps(probe(),ensure_ascii=False,indent=2))
