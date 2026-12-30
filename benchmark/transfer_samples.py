"""Deterministic generator for the frozen transfer evaluation sample list (v1).

Sources are repository-registered data only:
  data/generated/B0-runtime.tsv
  data/generated/wubi86-core.tsv
  platforms/macos/Sources/PassageBank.swift (D20)
No personal data, network, or untracked download is read.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
B0 = Path("data/generated/B0-runtime.tsv")
CORE = Path("data/generated/wubi86-core.tsv")
PASSAGES = Path("platforms/macos/Sources/PassageBank.swift")
DEFAULT_OUT = Path("data/transfer-samples-v1.json")
SCHEMA = "transfer-samples-v1"
PROTOCOL = "transfer-v1"
STRATA = ("novice", "experienced")
OCCASIONS = ("T0", "T1", "T2", "T3")
STRUCTURE_NEEDS = (("左右", 4), ("上下", 2), ("杂合", 2))
OCCASION_STRUCTURES = (("左右", 2), ("上下", 1), ("杂合", 1))
ALLOCATION_ORDERS = (
    dict(order="train-A-first-A", train="A", first="A"),
    dict(order="train-B-first-B", train="B", first="B"),
    dict(order="train-A-first-B", train="A", first="B"),
    dict(order="train-B-first-A", train="B", first="A"),
)
# Characters used as worked examples in docs/M2学练用.md §2. They are
# excluded from anchors and new-character holdouts, never from context text.
DEMO_CHARS = set(
    "明天日月在人工你好的我章立早休木林李安回汉是余字本王马方书照"
    "计算机工作计划中路踌躇学习记得起朋妈口囗大小多少"
)
DEMO_PHRASES = {"明天", "你好", "我在", "明天记得早起。"}
CONTEXT_PUNCTUATION = {
    "。": ".", "，": ",", "？": "?", "！": "!", "；": ";", "：": ":",
    "、": "\\", "（": "(", "）": ")", "“": '"', "”": '"', "‘": "'",
    "’": "'", "《": "<", "》": ">", "—": "-", "…": "^",
}


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_b0(path):
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) < 6:
            continue
        char, code, quality, roots, recognition, shorts = fields[:6]
        root_cells = []
        for cell in roots.split():
            if ":" in cell:
                glyph, key = cell.rsplit(":", 1)
                root_cells.append({"glyph": glyph, "key": key})
        slots = shorts.split("/") if shorts else ["-", "-", "-"]
        while len(slots) < 3:
            slots.append("-")
        structure = None
        if recognition:
            parts = recognition.split("|")
            if len(parts) == 3:
                structure = parts[2]
        rows.append({
            "char": char, "code": code, "quality": quality,
            "roots": root_cells, "recognition": recognition,
            "shorts": slots, "structure": structure, "b0_index": len(rows),
        })
    return rows


def parse_core(path):
    words = []
    pairs = set()
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) < 3:
            continue
        code, text, weight = fields[0], fields[1], int(fields[2])
        pairs.add((code, text))
        if len(text) == 2:
            words.append({"text": text, "code": code, "weight": weight})
    words.sort(key=lambda item: (-item["weight"], item["text"].encode("utf-8")))
    return words, pairs


def parse_d20(path):
    source = path.read_text(encoding="utf-8")
    match = re.search(r"sentences: \[String\] = \[(.*?)\n    \]", source, re.S)
    if not match:
        raise ValueError("无法解析 D20 短句")
    sentences = re.findall(r'"([^"]+)"', match.group(1))
    if len(sentences) != 100:
        raise ValueError(f"D20 应有 100 句，实际 {len(sentences)}")
    return sentences


def is_compound(row):
    glyphs = [cell["glyph"] for cell in row["roots"]]
    return bool(glyphs) and glyphs != [row["char"]]


def short_level_and_code(row):
    for index, code in enumerate(row["shorts"]):
        if code != "-":
            return index + 1, code
    return 0, "-"


def load_inputs(root=ROOT):
    root = Path(root)
    rows = parse_b0(root / B0)
    words, core_pairs = parse_core(root / CORE)
    sentences = parse_d20(root / PASSAGES)
    sources = {str(path): sha256(root / path) for path in (B0, CORE, PASSAGES)}
    return {"rows": rows, "words": words, "core_pairs": core_pairs,
            "sentences": sentences, "sources": sources}


def _anchor_record(row):
    level, short_code = short_level_and_code(row)
    return {
        "char": row["char"],
        "code": row["code"],
        "structure": row["structure"],
        "code_length": len(row["code"]),
        "short_level": level,
        "short_code": short_code,
        "segment": row.get("segment"),
        "b0_index": row["b0_index"],
        "roots": [[cell["glyph"], cell["key"]] for cell in row["roots"]],
    }


def _char_codes(by_char, char):
    return by_char[char]["code"]


def _sentence_key(sentence):
    return (len(sentence), sentence.encode("utf-8"))


def build_samples(inputs):
    rows = inputs["rows"]
    by_char = {row["char"]: row for row in rows}
    core_pairs = inputs["core_pairs"]
    sentences = inputs["sentences"]
    words = inputs["words"]

    reasons = Counter()
    eligible = []
    for row in rows:
        if row["quality"] != "full":
            reasons["not_full"] += 1
            continue
        if not is_compound(row):
            reasons["not_compound"] += 1
            continue
        if row["char"] in DEMO_CHARS:
            reasons["demo_example"] += 1
            continue
        if not row["structure"]:
            reasons["missing_structure"] += 1
            continue
        if (row["code"], row["char"]) not in core_pairs:
            reasons["missing_core_pair"] += 1
            continue
        eligible.append(row)

    # B0-order quartiles within eligible anchors define the matching segment.
    for index, row in enumerate(eligible):
        row["segment"] = min(3, index * 4 // max(len(eligible), 1))

    word_candidates = []
    for item in words:
        text = item["text"]
        if not all(char in by_char and by_char[char]["quality"] == "full" for char in text):
            continue
        if (item["code"], text) not in core_pairs:
            continue
        word_candidates.append(item)

    # Context availability check uses D20 first, then registered core words.
    d20 = [(index, sentence) for index, sentence in enumerate(sentences)
           if sentence not in DEMO_PHRASES]
    d20_sorted = sorted(d20, key=lambda pair: _sentence_key(pair[1]))
    d20_counts = Counter()
    for _, sentence in d20:
        for char in set(sentence):
            d20_counts[char] += 1
    word_counts = Counter()
    for item in word_candidates:
        for char in set(item["text"]):
            word_counts[char] += 1

    buckets = defaultdict(list)
    for row in eligible:
        if d20_counts[row["char"]] + word_counts[row["char"]] < 2:
            reasons["insufficient_context"] += 1
            continue
        level, _ = short_level_and_code(row)
        key = (row["structure"], len(row["code"]), level, row["segment"])
        buckets[key].append(row)

    pairs_by_structure = defaultdict(list)
    for key, bucket in buckets.items():
        bucket = sorted(bucket, key=lambda row: row["b0_index"])
        for index in range(0, len(bucket) - 1, 2):
            left, right = bucket[index], bucket[index + 1]
            pairs_by_structure[key[0]].append({
                "segment": key[3], "code_length": key[1],
                "short_level": key[2], "b0_index": left["b0_index"],
                "A": left, "B": right,
            })

    selected = []
    used_anchor_chars = set()
    for structure, needed in STRUCTURE_NEEDS:
        pool = sorted(pairs_by_structure[structure],
                      key=lambda item: (item["segment"], item["b0_index"],
                                        item["code_length"], item["short_level"]))
        for segment in range(4):
            if needed == 0:
                break
            for item in pool:
                if item["segment"] != segment:
                    continue
                if item["A"]["char"] in used_anchor_chars or item["B"]["char"] in used_anchor_chars:
                    continue
                selected.append(item)
                used_anchor_chars.update((item["A"]["char"], item["B"]["char"]))
                needed -= 1
                break
        if needed:
            raise ValueError(f"锚点不足：{structure} 缺 {needed} 对")

    if len(selected) != 8:
        raise ValueError("锚点对数不是 8")
    groups = {}
    for arm in ("A", "B"):
        anchors = [item[arm] for item in selected]
        groups[arm] = {
            "anchor_rows": anchors,
            "anchor_chars": {row["char"] for row in anchors},
            "other_chars": {item["B" if arm == "A" else "A"]["char"] for item in selected},
            "taught_keys": set().union(*(cell["key"] for row in anchors for cell in row["roots"])),
        }

    used_contexts = set()
    used_words = set()
    for arm in ("A", "B"):
        group = groups[arm]
        anchor_chars = group["anchor_chars"]
        other_chars = group["other_chars"]
        selected_words = []
        for item in word_candidates:
            text = item["text"]
            if not any(char in anchor_chars for char in text):
                continue
            if any(char in other_chars for char in text):
                continue
            if text in DEMO_PHRASES or text in used_words:
                continue
            selected_words.append({
                "text": text,
                "code": item["code"],
                "weight": item["weight"],
                "anchor_chars": [char for char in text if char in anchor_chars],
                "char_codes": [_char_codes(by_char, char) for char in text],
            })
            used_words.add(text)
            if len(selected_words) == 4:
                break
        if len(selected_words) != 4:
            raise ValueError(f"{arm} 组双字词不足")

        contexts = []
        for index, sentence in d20_sorted:
            if sentence in used_contexts:
                continue
            if not any(char in sentence for char in anchor_chars):
                continue
            if any(char in sentence for char in other_chars):
                continue
            contexts.append({
                "text": sentence,
                "source": "D20",
                "source_index": index,
                "key_sequence": None,
            })
            used_contexts.add(sentence)
            if len(contexts) == 8:
                break
        if len(contexts) < 8:
            # Registered core words of 2-4 characters containing an anchor.
            for item in word_candidates:
                text = item["text"]
                if len(text) < 2 or len(text) > 4:
                    continue
                if text in used_contexts or text in used_words or text in DEMO_PHRASES:
                    continue
                if not any(char in text for char in anchor_chars):
                    continue
                if any(char in text for char in other_chars):
                    continue
                contexts.append({
                    "text": text,
                    "source": "core-word",
                    "source_index": None,
                    "code": item["code"],
                    "char_codes": [_char_codes(by_char, char) for char in text],
                    "key_sequence": None,
                })
                used_contexts.add(text)
                if len(contexts) == 8:
                    break
        if len(contexts) != 8:
            raise ValueError(f"{arm} 组新语境不足：{len(contexts)}/8")

        groups[arm]["words"] = selected_words
        groups[arm]["contexts"] = contexts

    # Character forms in any taught material cannot be reused as holdout new chars.
    material_chars = set(DEMO_CHARS)
    for arm in ("A", "B"):
        group = groups[arm]
        material_chars.update(group["anchor_chars"])
        material_chars.update(group["other_chars"])
        for word in group["words"]:
            material_chars.update(word["text"])
        for context in group["contexts"]:
            material_chars.update(context["text"])

    used_new = set()
    gaps = []
    for arm in ("A", "B"):
        group = groups[arm]
        pool = []
        for row in eligible:
            if row["char"] in material_chars or row["char"] in used_new:
                continue
            if any(cell["key"] not in group["taught_keys"] for cell in row["roots"]):
                continue
            pool.append(row)
        occasions = {}
        for occasion in OCCASIONS:
            new_chars = []
            for structure, count in OCCASION_STRUCTURES:
                picked = 0
                for row in pool:
                    if row["char"] in used_new or row["structure"] != structure:
                        continue
                    new_chars.append(_anchor_record(row))
                    used_new.add(row["char"])
                    picked += 1
                    if picked == count:
                        break
                if picked != count:
                    gaps.append(f"{arm}/{occasion}/{structure}: 缺 {count - picked} 个")
            contexts = group["contexts"][OCCASIONS.index(occasion) * 2:
                                          OCCASIONS.index(occasion) * 2 + 2]
            occasions[occasion] = {"new_chars": new_chars, "contexts": contexts}
        group["occasions"] = occasions

    if gaps:
        raise ValueError("新字不足：" + "；".join(gaps))

    output_groups = {}
    for arm in ("A", "B"):
        group = groups[arm]
        anchors = [_anchor_record(row) for row in group["anchor_rows"]]
        occasions = {}
        for occasion in OCCASIONS:
            entry = group["occasions"][occasion]
            contexts = []
            for context in entry["contexts"]:
                if context["source"] == "D20":
                    contexts.append({"text": context["text"], "source": "D20",
                                     "source_index": context["source_index"]})
                else:
                    contexts.append({"text": context["text"], "source": "core-word",
                                     "code": context["code"],
                                     "char_codes": context["char_codes"]})
            occasions[occasion] = {
                "new_chars": entry["new_chars"],
                "contexts": contexts,
            }
        output_groups[arm] = {
            "taught_keys": sorted(group["taught_keys"]),
            "anchors": anchors,
            "words": group["words"],
            "occasions": occasions,
        }

    sample = {
        "schema": SCHEMA,
        "protocol": PROTOCOL,
        "strata": list(STRATA),
        "allocation_orders": list(ALLOCATION_ORDERS),
        "sources": inputs["sources"],
        "exclusions": {
            "demo_chars": "".join(sorted(DEMO_CHARS)),
            "demo_phrases": sorted(DEMO_PHRASES),
            "reasons": {
                "total_b0_rows": len(rows),
                "eligible_anchor_rows": len(eligible),
                **dict(sorted(reasons.items())),
            },
            "gaps": [
                "B0-runtime 只在识别码中携带结构；v1 的锚点与新字限定为带识别码的 full 合体字（码长 3），4 码结构待协议升版补数据",
                "4 码词/句仍需 T-LOOP-17 用隔离引擎核验按真实确认与恢复步骤计键",
            ],
        },
        "counts": {
            "anchors_per_group": 8,
            "words_per_group": 4,
            "new_chars_per_occasion": 4,
            "contexts_per_occasion": 2,
        },
        "groups": output_groups,
    }
    validate_samples(sample)
    return sample


def validate_samples(sample):
    if sample.get("schema") != SCHEMA or sample.get("protocol") != PROTOCOL:
        raise ValueError("样本协议版本不符")
    if sample.get("strata") != list(STRATA):
        raise ValueError("分层不符")
    anchors = {arm: sample["groups"][arm]["anchors"] for arm in ("A", "B")}
    for index in range(8):
        a, b = anchors["A"][index], anchors["B"][index]
        for field in ("structure", "code_length", "short_level", "segment"):
            if a[field] != b[field]:
                raise ValueError(f"锚点第 {index + 1} 对未按 {field} 匹配")

    anchor_sets = {arm: {item["char"] for item in anchors[arm]} for arm in ("A", "B")}
    all_anchor_chars = anchor_sets["A"] | anchor_sets["B"]
    if len(all_anchor_chars) != 16:
        raise ValueError("锚点跨组重复或数量不符")
    if all_anchor_chars & DEMO_CHARS:
        raise ValueError("锚点含 §2 示范字")

    words = {arm: sample["groups"][arm]["words"] for arm in ("A", "B")}
    contexts = {arm: [] for arm in ("A", "B")}
    new_chars = {arm: [] for arm in ("A", "B")}
    for arm in ("A", "B"):
        group = sample["groups"][arm]
        if len(group["anchors"]) != 8:
            raise ValueError(f"{arm} 锚点数不符")
        structures = Counter(item["structure"] for item in group["anchors"])
        if structures != Counter({"左右": 4, "上下": 2, "杂合": 2}):
            raise ValueError(f"{arm} 锚点结构分布不符：{structures}")
        if len(group["words"]) != 4:
            raise ValueError(f"{arm} 双字词数量不符")
        for word in group["words"]:
            if len(word["text"]) != 2 or len(word["char_codes"]) != 2:
                raise ValueError("双字词字段非法")
            if not any(ch in anchor_sets[arm] for ch in word["text"]):
                raise ValueError("双字词未包含本组锚点")
            if any(ch in anchor_sets["B" if arm == "A" else "A"] for ch in word["text"]):
                raise ValueError("双字词含其它组锚点")
        for occasion in OCCASIONS:
            entry = group["occasions"][occasion]
            if len(entry["contexts"]) != 2:
                raise ValueError(f"{arm}/{occasion} 语境数不符")
            for context in entry["contexts"]:
                text = context["text"]
                contexts[arm].append(text)
                if not any(ch in text for ch in anchor_sets[arm]):
                    raise ValueError("语境不含本组锚点")
                if any(ch in anchor_sets["B" if arm == "A" else "A"] for ch in text):
                    raise ValueError("语境含其它组锚点")
            if len(entry["new_chars"]) != 4:
                raise ValueError(f"{arm}/{occasion} 新字数不符")
            counts = Counter(item["structure"] for item in entry["new_chars"])
            if counts != Counter({"左右": 2, "上下": 1, "杂合": 1}):
                raise ValueError(f"{arm}/{occasion} 新字结构不符：{counts}")
            for item in entry["new_chars"]:
                if not set(cell[1] for cell in item["roots"]) <= set(group["taught_keys"]):
                    raise ValueError("新字根键不在本组所教")
                new_chars[arm].append(item["char"])

    all_new = new_chars["A"] + new_chars["B"]
    if len(all_new) != 32 or len(set(all_new)) != 32:
        raise ValueError("新字跨组或跨测次重复")
    if set(all_new) & all_anchor_chars or set(all_new) & DEMO_CHARS:
        raise ValueError("新字与锚点或示范重叠")

    all_texts = []
    for arm in ("A", "B"):
        all_texts.extend(word["text"] for word in words[arm])
        all_texts.extend(contexts[arm])
    if len(all_texts) != len(set(all_texts)):
        raise ValueError("词或语境跨组/跨测次重复")
    material = "".join(all_texts) + "".join(all_anchor_chars)
    if any(char in material for char in all_new):
        raise ValueError("新字出现在教学词、语境或锚点材料中")
    for arm in ("A", "B"):
        other_targets = anchor_sets["B" if arm == "A" else "A"] | set(new_chars["B" if arm == "A" else "A"])
        for text in [word["text"] for word in words[arm]] + contexts[arm]:
            if any(char in other_targets for char in text):
                raise ValueError("材料含其它组目标")
    if len(set(word["text"] for arm in ("A", "B") for word in words[arm])) != 8:
        raise ValueError("双字词重复")
    if len(set(contexts["A"] + contexts["B"])) != 16:
        raise ValueError("语境重复")

def serialize(sample):
    return json.dumps(sample, ensure_ascii=False, indent=2, sort_keys=True) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args(argv)
    if args.write == args.check:
        parser.error("需要且只能指定 --write 或 --check")
    sample = build_samples(load_inputs(ROOT))
    text = serialize(sample)
    path = args.out if args.out.is_absolute() else ROOT / args.out
    if args.write:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        print(f"写入 {args.out}：{sha256(path)}")
        return 0
    if not path.is_file() or path.read_text(encoding="utf-8") != text:
        print("冻结样本与生成器不一致", file=sys.stderr)
        return 1
    print(f"样本一致：{sha256(path)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
