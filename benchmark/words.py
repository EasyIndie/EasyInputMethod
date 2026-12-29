"""Review two paired passes of four-code Wubi words within one boot session."""
import argparse
from collections import Counter
import json
from pathlib import Path

from batch import SOURCES, adapted, word_tasks, word_samples


def split_words(keys, record):
    text = record["text"]
    if record["keys_seen"] != len(keys) or record["marked_at_end"] is not False:
        raise ValueError("按键数或合成状态异常")
    cursor = 0
    spans = []
    while cursor < len(keys):
        end = cursor+4
        if end>len(keys) or not keys[cursor:end].isalpha():
            raise ValueError("不是四码")
        end += int(keys[end:end+1]==" ")
        spans.append(end)
        cursor=end
    output=[""]*len(spans)
    pos=previous=slot=0
    commits=[c["index"] for c in record["callbacks"] if c["kind"]=="commit"]
    if commits != [i for i,_ in record["commit_ends"]]:
        raise ValueError("提交回调与末尾位置不符")
    for i,end in record["commit_ends"]:
        if not (1<=i<=len(keys) and previous<=i and pos<=end<=len(text)):
            raise ValueError("提交索引无效")
        while i>spans[slot]:
            slot+=1
        output[slot]+=text[pos:end]
        pos,previous=end,i
    if pos!=len(text):
        raise ValueError("正文无法完整还原")
    return output


def summarize(folder):
    study=json.loads((folder/"study.json").read_text())
    if (study["schema"]!=3 or study["status"]!="COMPLETE" or not study["restored"]
            or not study["baseline"]["boot"] or study["tasks"]!=[list(t) for t in word_tasks()]
            or study["sources"]!=SOURCES or study["orders"]!=[list(SOURCES),list(SOURCES)[::-1]]
            or (study["hold"],study["gap"])!=(45,95)):
        raise ValueError("不可合算的批次")
    samples=[(g,t) for g,k,t in word_samples()]
    out={}
    last=study["started"]
    previous={}
    for n,order in enumerate(study["orders"]):
        for product in order:
            counts=Counter()
            errors=[]
            types=Counter()
            details=[]
            residual=[]
            for label,keys,target in word_tasks():
                item=json.loads((folder/f"{n}-{product}-{label}.json").read_text())
                r=item["record"]
                end=item["start"]+item["elapsed"]
                if n and label!="warm":
                    keys=adapted(keys,previous[product,label])
                if (not last<=item["start"]<end<=study["finished"] or r["thermal_state"]!=0
                        or r["current_source"]!=SOURCES[product] or r["keys_seen"]!=len(keys)
                        or (item["keys"],item["expected"],item["round"],item["label"],item["product"])!=
                           (keys,target,n,label,product)):
                    raise ValueError("任务或环境不匹配")
                last=end
                if label=="warm":
                    if r["text"]!=target:
                        raise ValueError("预热异常")
                    continue
                previous[product,label]=r
                if r["marked_at_end"] is True:
                    # Keep only the committed prefix. The unfinished tail cannot score.
                    last_key,stop=r["commit_ends"][-1] if r["commit_ends"] else (0,0)
                    if stop>=len(r["text"]) or last_key>len(keys):
                        raise ValueError("未完成预编辑边界不明")
                    residual.append([label,r["text"][stop:]])
                    parts=split_words(keys,dict(r,text=r["text"][:stop],marked_at_end=False))
                    counts["unfinished_windows"]+=1
                else:
                    parts=split_words(keys,r)
                if len(parts)!=9:
                    raise ValueError("题数不符")
                counts["keys"]+=len(keys)
                counts["target_chars"]+=len(target)
                counts["exact_windows"]+=int(r["text"]==target and not r["marked_at_end"])
                previous_empty=False
                for actual in parts:
                    group,wanted=samples[counts["tested"]]
                    details.append(dict(target=wanted,actual=actual,domain=group,
                                        previous_empty=previous_empty))
                    previous_empty=not actual
                    counts["empty"]+=int(not actual)
                    counts["after_empty"]+=int(details[-1]["previous_empty"])
                    counts["tested"]+=1
                    finished=not (r["marked_at_end"] and counts["tested"]%9==0)
                    match=finished and actual==wanted
                    content=finished and actual.rstrip(" ")==wanted
                    counts["exact"]+=int(match)
                    counts["spaces_only"]+=int(content and not match)
                    counts["content"]+=int(content)
                    types[group]+=int(content)
                    if not match:
                        errors.append([wanted,actual])
            out.setdefault(product,[]).append(dict(counts=counts,groups=types,errors=errors,items=details,residual=residual))
    return out


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("folder",type=Path)
    print(json.dumps(summarize(parser.parse_args().folder),ensure_ascii=False,indent=2))
