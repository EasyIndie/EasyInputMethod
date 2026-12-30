#!/usr/bin/env python3
"""M2 L1–L5 课程编排生成/校验（项目自编，CC-BY-SA-4.0，ADR-486）。

只引用随包 B0 / 键位布局 / 核心词表并排除 D28 迁移留出样本；不写入答案，答案由宿主实时解析。
用法: python3 tools/build-m2-course.py [--write|--check]
"""
from __future__ import annotations
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
B0 = ROOT / "data/generated/B0-runtime.tsv"
LAYOUT = ROOT / "modules/keymap/data/key-roots-wubi86.tsv"
CORE = ROOT / "data/generated/wubi86-core.tsv"
HOLDOUT = ROOT / "data/transfer-samples-v1.json"
OUT = ROOT / "data/lessons/course-v1.tsv"


def cjk_chars(value: str) -> set[str]:
    return {ch for ch in value if "\u3400" <= ch <= "\u9fff"}


def load_b0():
    rows = []
    for raw in B0.read_text(encoding="utf-8").splitlines():
        if raw.startswith("#") or not raw.strip():
            continue
        f = raw.split("\t")
        if len(f) != 6:
            continue
        ch, code, quality, roots_field, rec_field, short_field = f
        roots = []
        for cell in roots_field.split():
            if ":" in cell:
                g, k = cell.split(":", 1)
                roots.append((g, k.upper()))
        slots = short_field.split("/")
        slots = (slots + ["-", "-", "-"])[:3]
        rec = None
        parts = rec_field.split("|")
        if len(parts) == 3 and parts[0]:
            rec = (parts[0].upper(), parts[1], parts[2])
        rows.append(dict(char=ch, code=code.upper(), quality=quality, roots=roots,
                         rec=rec, short1=slots[0] if slots[0] != "-" else None,
                         short2=slots[1] if slots[1] != "-" else None,
                         short3=slots[2] if slots[2] != "-" else None))
    return rows


def load_layout():
    entries = []
    for raw in LAYOUT.read_text(encoding="utf-8").splitlines():
        if raw.startswith("#") or not raw.strip():
            continue
        f = raw.split("\t")
        if len(f) < 6:
            continue
        entries.append(dict(letter=f[1], zone=int(f[2]), position=int(f[3]),
                            key_name=f[4], roots=f[5].split()))
    entries.sort(key=lambda e: (e["position"] if e["position"] else 999, e["letter"]))
    return entries


def load_holdout() -> set[str]:
    data = json.loads(HOLDOUT.read_text(encoding="utf-8"))
    held: set[str] = set()

    def walk(node, key=""):
        if isinstance(node, dict):
            for k, v in node.items():
                walk(v, k)
        elif isinstance(node, list):
            for v in node:
                walk(v, key)
        elif isinstance(node, str):
            if key in {"char", "anchor_chars"}:
                held.update(cjk_chars(node))

    walk(data.get("groups", {}))
    return held


def load_core():
    out = []
    for raw in CORE.read_text(encoding="utf-8").splitlines():
        if raw.startswith("#") or not raw.strip():
            continue
        f = raw.split("\t")
        if len(f) >= 3 and len(f[0]) == 4 and 2 <= len(f[1]) <= 4:
            try:
                out.append((f[0].lower(), f[1], int(f[2])))
            except ValueError:
                pass
    return out


def load_sentences():
    import re
    text = (ROOT / "platforms/macos/Sources/PassageBank.swift").read_text(encoding="utf-8")
    block = text.split("static let sentences: [String] = [", 1)[1].split("]", 1)[0]
    return re.findall(r'"([^"]+)"', block)


def build_rows():
    b0 = load_b0()
    by_char = {r["char"]: r for r in b0}
    layout = load_layout()
    held = load_holdout()
    rows = []
    gaps = []
    used_examples = set()

    def usable(ch: str) -> bool:
        return ch in by_char and by_char[ch]["quality"] == "full" and ch not in held

    layout_by_zone = {}
    for entry in layout:
        layout_by_zone.setdefault(entry["zone"], []).append(entry)

    def splittable(ch: str) -> bool:
        r = by_char.get(ch)
        if not r or r["quality"] != "full" or ch in held or len(r["roots"]) < 2:
            return False
        first = r["roots"][0][0]
        answer = {g for g, _ in r["roots"]}
        zone = None
        for entry in layout:
            if entry["key_name"] == first or first in entry["roots"]:
                zone = entry["zone"]
                break
        if zone is None:
            return False
        for entry in layout_by_zone.get(zone, []):
            for glyph in [entry["key_name"]] + entry["roots"]:
                if glyph and glyph != first and glyph not in answer:
                    return True
        return False

    def add_group(unit, group, items):
        """items: list of (step, kind, ref, capability, prompt); 保证每组 <=5 个不同目标。"""
        refs = [it[2] for it in items]
        assert len(items) <= 5, (unit, group, len(items))
        assert len(set(refs)) == len(refs), (unit, group, refs)
        for step, kind, ref, cap, prompt in items:
            rows.append((unit, group, step, kind, ref, cap, prompt))
        used_examples.update(refs)

    # L1：25 键各一组（键名示范 + 同键不同根换例），口/囗对比，Z 不当字根。
    for entry in layout:
        if entry["letter"] == "Z":
            continue
        key_name = entry["key_name"]
        quiz = next((g for g in entry["roots"] if g and g != key_name), None)
        if not quiz:
            gaps.append(("L1", entry["letter"], "该键没有不同的第二字根"))
            continue
        add_group("L1", f"l1-key-{entry['letter']}", [
            ("demo", "demo", key_name, "root_key", f"先看键名「{key_name}」在 {entry['letter']} 键；记住键名字形。"),
            ("quiz", "quiz", quiz, "root_key", f"换一个同键字根「{quiz}」，它在哪个键？"),
        ])
    add_group("L1", "l1-contrast", [
        ("demo", "demo", "口", "root_key", "口在 K 键：嘴巴的字根。"),
        ("quiz", "quiz", "囗", "root_key", "囗是包围外框，它在哪个键？"),
    ])
    if len([r for r in rows if r[0] == "L1" and r[1].startswith("l1-key-")]) != 50:
        gaps.append(("L1", "keys", "25 键未全部枚举"))

    # L2：25 个一级简码按键盘顺序逐项；示范 + 不同的换例（循环下一个一级简码字）。
    short1_by_key = {}
    for r in b0:
        if r["short1"] and len(r["short1"]) == 1:
            short1_by_key[r["short1"].lower()] = r["char"]
    key_order = [e["letter"].lower() for e in layout if e["letter"] != "Z"]
    ordered_short1 = [(k, short1_by_key[k]) for k in key_order if k in short1_by_key]
    if len(ordered_short1) != 25:
        gaps.append(("L2", "short1", f"一级简码仅 {len(ordered_short1)}/25"))
    for index, (key, ch) in enumerate(ordered_short1):
        quiz_ch = ordered_short1[(index + 1) % len(ordered_short1)][1]
        add_group("L2", f"l2-short1-{key.upper()}", [
            ("demo", "demo", ch, "code1", f"看「{ch}」，一级简码在 {key.upper()} 键。"),
            ("quiz", "quiz", quiz_ch, "code1", f"换一个一级简码字「{quiz_ch}」，打出它的简码。"),
        ])

    # L3：B0 文件顺序的 full 合体字（>=2 根），两两一组示范/换例，留出排除。
    l3_pool = []
    priority = ["明", "休", "章", "林", "安", "回", "好", "字"]
    for ch in priority:
        if splittable(ch):
            l3_pool.append(ch)
    for r in b0:
        if len(l3_pool) >= 16:
            break
        if splittable(r["char"]) and r["char"] not in l3_pool:
            l3_pool.append(r["char"])
    if len(l3_pool) < 2:
        gaps.append(("L3", "split", "没有足够的已核验合体字"))
    for i in range(0, len(l3_pool) - 1, 2):
        demo, quiz = l3_pool[i], l3_pool[i + 1]
        add_group("L3", f"l3-split-{i // 2 + 1}", [
            ("demo", "demo", demo, "split", f"先看「{demo}」的有序根实例；按书写顺序拆根。"),
            ("quiz", "quiz", quiz, "split", f"换成「{quiz}」，先自己拆根再核对。"),
        ])

    # L4：5×3 末笔结构格，每格示范 + 不同换例；另加全码合法简码对比。
    strokes = ["横", "竖", "撇", "捺", "折"]
    structures = ["左右", "上下", "杂合"]
    for stroke in strokes:
        for structure in structures:
            pool = [r["char"] for r in b0 if usable(r["char"]) and r["rec"]
                    and r["rec"][1] == stroke and r["rec"][2] == structure]
            if len(pool) < 2:
                gaps.append(("L4", f"{stroke}-{structure}", "可验证例字不足 2 个"))
                continue
            demo, quiz = pool[0], pool[1]
            add_group("L4", f"l4-rec-{stroke}-{structure}", [
                ("demo", "demo", demo, "recognition", f"看「{demo}」，末笔{stroke}、{structure}结构，识别码是什么字母？"),
                ("quiz", "quiz", quiz, "recognition", f"换一个同格字「{quiz}」，判断末笔与结构。"),
            ])
    if usable("明") and usable("安"):
        add_group("L4", "l4-legal-short", [
            ("demo", "demo", "明", "code", "「明」的完整码 JEG；JE 是合法二级简码，本题要求完整码。"),
            ("quiz", "quiz", "安", "code", "打「安」的完整码；注意 PV 是合法简码。"),
        ])

    # L5：键名字、成字字根、特例、四根与多根缺口。
    key_names = [e["key_name"] for e in layout if e["letter"] != "Z"]
    for index, ch in enumerate(key_names):
        quiz_ch = key_names[(index + 1) % len(key_names)]
        add_group("L5", f"l5-keyname-{index + 1:02d}", [
            ("demo", "demo", ch, "code", f"键名字「{ch}」：连续按所在键四下，看完整码。"),
            ("quiz", "quiz", quiz_ch, "code", f"换一个键名字「{quiz_ch}」，打出完整码。"),
        ])
    standalone = [r["char"] for r in b0 if usable(r["char"]) and r["quality"] == "full"
                  and len(r["roots"]) == 1]
    for i in range(0, len(standalone) - 1, 2):
        demo, quiz = standalone[i], standalone[i + 1]
        add_group("L5", f"l5-root-{i // 2 + 1:02d}", [
            ("demo", "demo", demo, "code", f"成字字根「{demo}」按规则取码，看完整码。"),
            ("quiz", "quiz", quiz, "code", f"换一个成字字根「{quiz}」，打出完整码。"),
        ])
    if len(standalone) % 2:
        gaps.append(("L5", "standalone-roots-tail", f"成字字根剩余 1 项无不同换例：{standalone[-1]}"))
    if usable("方"):
        special_quiz = "书" if usable("书") and by_char["书"]["roots"] else ("马" if usable("马") else None)
        if special_quiz:
            add_group("L5", "l5-special-fang", [
                ("demo", "demo", "方", "code", "「方」是单列特例 YYGN：先看它的完整码。"),
                ("quiz", "quiz", special_quiz, "code", f"换一个特例/成字字根「{special_quiz}」，核对完整码。"),
            ])
        else:
            gaps.append(("L5", "special", "特例方缺少不同的可验证换例"))
    four = [r["char"] for r in b0 if usable(r["char"]) and r["quality"] == "full"
            and len(r["roots"]) == 4 and len(r["code"]) == 4]
    if len(four) >= 2:
        add_group("L5", "l5-four-roots", [
            ("demo", "demo", "照" if "照" in four else four[0], "code", "四根取齐「照」JVKO：按第一、二、三、四根取码。"),
            ("quiz", "quiz", four[1] if four[0] == (("照" if "照" in four else four[0])) else four[0],
             "code", "换一个四根字，打出完整码。"),
        ])
    else:
        gaps.append(("L5", "four-roots", "可验证四根字不足 2 个"))
    if usable("木"):
        quiz_ch = "书" if usable("书") else ("马" if usable("马") else None)
        if quiz_ch:
            add_group("L5", "l5-key-vs-code", [
                ("demo", "demo", "木", "root_key", "木在 S 键：先分清字根键位。"),
                ("quiz", "quiz", quiz_ch, "code", f"换成「{quiz_ch}」：这次问的是完整码，不是只找键。"),
            ])
    # B0 最多 4 根，验证不了「超过四根取第一、二、三、末」的实例，明确留缺口。
    gaps.append(("L5", "multi-roots", "B0 仅存至多 4 根实例，超过四根取码无已核验例字；保留缺口不猜"))

    # L6：二/三/四字词与同码词；贡献同时符合核心词条与逐字码。
    core = load_core()
    core_by_word = {}
    for code, word, weight in core:
        core_by_word.setdefault(word, code)

    def verified_phrase_word(word, allow_held=False):
        code = core_by_word.get(word)
        if not code or len(code) != 4 or not (2 <= len(word) <= 4):
            return False
        if not allow_held and any(not usable(ch) for ch in word):
            return False
        spans = {2: [2, 2], 3: [1, 1, 2], 4: [1, 1, 1, 1]}[len(word)]
        pos = 0
        built = []
        for ch, span in zip(word, spans):
            r = by_char.get(ch)
            if not r or len(r["code"]) < span:
                return False
            built.append(r["code"][:span].lower())
            pos += span
        return "".join(built) == code

    if verified_phrase_word("学习", allow_held=True) and verified_phrase_word("明天", allow_held=True):
        add_group("L6", "l6-phrase-2", [
            ("demo", "demo", "学习", "phrase", "两字 2+2：学习 IPNU；明天 JE+GD。"),
            ("quiz", "quiz", "明天", "phrase", "换一个词「明天」，先试整词再确认文字。"),
        ])
    else:
        gaps.append(("L6", "l6-phrase-2", "两字词核心词条或逐字贡献未通过核验"))
    three_quiz = next((w for code, w, weight in sorted(core, key=lambda r: (-r[2], r[0], r[1]))
                       if len(w) == 3 and w != "计算机" and verified_phrase_word(w)), None)
    if verified_phrase_word("计算机", allow_held=True) and three_quiz:
        add_group("L6", "l6-phrase-3", [
            ("demo", "demo", "计算机", "phrase", "三字 1+1+2：计算机 Y+T+SM。"),
            ("quiz", "quiz", three_quiz, "phrase", f"换一个三字词「{three_quiz}」，前两字首码、末字前两码。"),
        ])
    else:
        gaps.append(("L6", "l6-phrase-3", "三字词缺少不同换例或核验失败"))
    four_quiz = next((w for code, w, weight in sorted(core, key=lambda r: (-r[2], r[0], r[1]))
                      if len(w) == 4 and w != "工作计划" and verified_phrase_word(w)
                      and w not in {"没有", "不是", "不能", "不同", "具有", "有关", "不会", "还有"}), None)
    if verified_phrase_word("工作计划", allow_held=True) and four_quiz:
        add_group("L6", "l6-phrase-4", [
            ("demo", "demo", "工作计划", "phrase", "四字各取首码：工作计划 A+W+Y+A。"),
            ("quiz", "quiz", four_quiz, "phrase", f"换一个四字词「{four_quiz}」，各取首码。"),
        ])
    else:
        gaps.append(("L6", "l6-phrase-4", "四字词缺少不同换例"))
    if verified_phrase_word("中路") and verified_phrase_word("踌躇")             and core_by_word.get("中路") == core_by_word.get("踌躇") == "khkh":
        add_group("L6", "l6-same-code", [
            ("demo", "demo", "中路", "phrase", "同码 khkh：看候选文字选「中路」，不背数字位。"),
            ("quiz", "quiz", "踌躇", "phrase", "再看同码另一个词「踌躇」，按文字确认。"),
        ])
    else:
        gaps.append(("L6", "l6-same-code", "同码例词未通过核验"))

    # L7：D20 已核验词片段与整句；缺句由模型回退词或字。
    sentences = load_sentences()
    l7_demo_sentence = "明天记得早起。"
    l7_quiz_sentence = next((s for s in sentences if "明天" in s and s != l7_demo_sentence), None)
    if l7_demo_sentence in sentences and l7_quiz_sentence:
        add_group("L7", "l7-sentence-ming", [
            ("demo", "demo", l7_demo_sentence, "trial", "整句跟打：保留标点，只看文字是否一致。"),
            ("quiz", "trial", l7_quiz_sentence, "trial", "换一个含「明天」的整句，先看文字再核对。"),
        ])
    else:
        gaps.append(("L7", "l7-sentence-ming", "D20 缺少含目标的不同整句"))
    if verified_phrase_word("明天") and verified_phrase_word("学习"):
        add_group("L7", "l7-fragment-ming", [
            ("demo", "demo", "明天", "trial", "先练已核验词片段「明天」，不按任意位置截句。"),
            ("quiz", "trial", "学习", "trial", "换一个已核验词片段「学习」，再试整句。"),
        ])
    else:
        gaps.append(("L7", "l7-fragment-ming", "缺少可核验词片段"))

    # §2 定位题：只读引用，不保存等级。
    placement = [
        ("p1", "回", "split", "「回」的外框用哪个字根，根序是什么？"),
        ("p2", "好", "split", "「好」的有序字根是哪两个？"),
        ("p3", "明", "recognition", "「明」的末码（识别码）是什么字母？"),
        ("p4", "学习", "phrase", "「学习」的词组码是哪四个字母？"),
        ("p5", "明天", "repair", "短语「明天记得早起。」的原文是哪一个？"),
    ]
    for pid, ref, cap, prompt in placement:
        add_group("placement", f"placement-{pid}", [
            ("quiz", "choice", ref, cap, prompt),
        ])

    header = [
        "# 萤火虫 M2 课程编排 v1（项目自编，CC-BY-SA-4.0，ADR-486 / T-LOOP-16）",
        "# 只引用随包 B0 / 键位布局 / 核心词表，排除 D28 迁移留出样本；答案由宿主实时解析，不在此硬编码。",
        "# unit\tgroup\tstep\tkind\tref\tcapability\tprompt",
        f"# 覆盖：L1 键 {len([r for r in rows if r[1].startswith('l1-key-') and r[2] == 'demo'])}/25；"
        f"L2 一级简码 {len(ordered_short1)}/25；L4 识别码格 {len({r[1] for r in rows if r[0] == 'L4' and r[1].startswith('l4-rec-')})}/15；"
        f"L5 键名字 {len(key_names)}/25；成字字根 {len(standalone)}；L6 词 {len([r for r in rows if r[0] == 'L6' and r[2] == 'demo'])} 组；L7 句/片段 {len([r for r in rows if r[0] == 'L7' and r[2] == 'demo'])} 组；组数 {len(set((r[0], r[1]) for r in rows))}",
    ]
    for unit, group, reason in gaps:
        header.append(f"# gap {unit} {group} {reason}")
    lines = header + ["\t".join(r) for r in rows]
    return "\n".join(lines) + "\n", len(rows), len(gaps)


def main() -> int:
    text, count, gaps = build_rows()
    mode = sys.argv[1] if len(sys.argv) > 1 else "--check"
    if mode == "--write":
        OUT.parent.mkdir(parents=True, exist_ok=True)
        OUT.write_text(text, encoding="utf-8")
        print(f"wrote {OUT.relative_to(ROOT)}: {count} rows, {gaps} gaps")
        return 0
    if mode == "--check":
        if not OUT.exists() or OUT.read_text(encoding="utf-8") != text:
            print(f"course-v1.tsv 与生成器不一致；请运行 python3 tools/build-m2-course.py --write")
            return 1
        print(f"course-v1.tsv 可复现：{count} rows, {gaps} gaps")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
