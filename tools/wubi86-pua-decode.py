#!/usr/bin/env python3
"""五笔86 字根 PUA 解码器（T-ROOT86 辅助工具）。

## 要解决的问题

`data/sources/wubi-lex-86.txt`（aardio，MIT）给出「字 → 字根串」，但其中相当一部分
字根是 **Unicode 私用区（PUA）字符**：没有标准字形，肉眼看不到，也查不到对应哪个键。
于是学习表里 28 个生僻字卡在「这个部件落哪个键」上。

任务卡 §2.1 禁止「从码位反推拆法」——那是自证循环。本工具做的是另一件事：
**解码 PUA 字符本身的键位**。同一个 PUA 会在几十到几百个字里反复出现在同一位置，
用码表交叉统计就能拿到它的键位，且带明确的置信度与样本数。

## 重要前提

aardio 表的字根串是**字形拆分**，不等于五笔的取码序列：五笔「取大优先」会跳过若干小部件，
超过四个部件时只取前三 + 末，还会叠加末笔识别码。所以「第 i 个字根 ↔ 码第 i 位」只在大
多数常规字上成立——用它统计 PUA 的键位是可靠的（几百个样本会自我纠正），但**按字根串
直接拼出整码不可靠**，本工具因此把拼接结果标为「参考」，不用它做判定。

## 方法

1. 读码表（`data/generated/wubi86-core.tsv`，格式 `码\t字\t权重`）与字根串表。
2. 对每个 PUA 字根，收集它在所有字里「第 i 个字根 ↔ 码第 i 位」的对应关系，统计分布。
3. 主键占比 ≥ `--threshold`（默认 0.9）且样本 ≥ `--min-samples`（默认 3）判为可解码。
4. 把可读字根按 `modules/keymap/data/key-roots-wubi86.tsv` 映射到键位，
   与解码结果拼成完整五笔码，和码表比对——**这一步才验证拆法，PUA 解码只是给它铺路**。

## 用法

    python3 tools/wubi86-pua-decode.py                # 全部 PUA + 28 个目标字
    python3 tools/wubi86-pua-decode.py --chars 璺盥  # 只看指定字
    python3 tools/wubi86-pua-decode.py --all-pua      # 输出完整 PUA 解码表
"""

from __future__ import annotations

import argparse
import collections
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]

CODES = ROOT / 'data/generated/wubi86-core.tsv'
LEXI = ROOT / 'data/sources/wubi-lex-86.txt'
KEYROOTS = ROOT / 'modules/keymap/data/key-roots-wubi86.tsv'

# T-ROOT86 §2 记录的残余 28 字（学习表 partial）
DEFAULT_CHARS = '璺盥濮噗蹼幞镤驿驺骧夔辔爰遽纛侃彘羁袂餍燮豳耜鬯鲆菝巯坶'


def is_pua(char: str) -> bool:
    code = ord(char)
    return 0xE000 <= code <= 0xF8FF or 0xF0000 <= code <= 0x10FFFD


def read_codes(path: Path) -> dict[str, list[str]]:
    """`码\\t字\\t权重` → 字 → [码]。同字多码时全部保留。"""
    table: dict[str, list[str]] = collections.defaultdict(list)
    for line in path.read_text(encoding='utf-8').splitlines():
        line = line.strip('\ufeff')
        if not line or line.startswith('#'):
            continue
        parts = line.split('\t')
        if len(parts) >= 2 and len(parts[1]) == 1 and parts[0].isalpha():
            if parts[0] not in table[parts[1]]:
                table[parts[1]].append(parts[0])
    return table


def read_lexicon(path: Path) -> dict[str, list[str]]:
    """`字\\t字根 字根 …` → 字 → [字根]。字根以空白分隔。"""
    table: dict[str, list[str]] = {}
    for line in path.read_text(encoding='utf-8', errors='ignore').splitlines():
        line = line.strip('\ufeff')
        if not line or line.startswith('#'):
            continue
        parts = line.split('\t')
        if len(parts) >= 2 and len(parts[0]) == 1:
            # aardio 这份表是**逐字符拼接**（见 data/sources.toml），不是空格分隔。
            # 按空白拆会把整行当成一个字根，后续 PUA 统计就全错。
            table[parts[0]] = [c for c in parts[1] if not c.isspace()]
    return table


def read_keyroots(path: Path) -> dict[str, str]:
    """key-roots 表 → 字根字符 → 键位字母。

    注意：生成脚本刻意把**键名字本身**从 roots 列剔除（它单独占 keyname 列，
    避免同一行重复），所以 `口/人/水/土` 这些主字根必须从第 5 列补回来，
    否则 `口` `人` 会被误判成「表内无此根」。
    """
    mapping: dict[str, str] = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        if not line or line.startswith('#'):
            continue
        parts = line.split('\t')
        if len(parts) < 6:
            continue
        letter = parts[1]
        keyname = parts[4].strip()
        if len(keyname) == 1:
            mapping.setdefault(keyname, letter)
        for root in parts[5].split():
            if len(root) == 1:
                mapping.setdefault(root, letter)
    return mapping


def decode_pua(codes: dict[str, list[str]], lexicon: dict[str, list[str]]):
    """统计每个 PUA 字根占据的码位字母分布。"""
    observed: dict[str, collections.Counter] = collections.defaultdict(collections.Counter)
    witnesses: dict[str, list[tuple[str, str, int]]] = collections.defaultdict(list)
    for char, roots in lexicon.items():
        if char not in codes:
            continue
        # 取最长码：五笔全码才是完整拆分
        code = max(codes[char], key=len)
        for index, root in enumerate(roots):
            if is_pua(root) and index < len(code):
                observed[root][code[index]] += 1
                if len(witnesses[root]) < 5:
                    witnesses[root].append((char, code, index))
    return observed, witnesses


def verdict(counter: collections.Counter, threshold: float, min_samples: int):
    """返回 (键位或 None, 一致率, 样本数)。"""
    total = sum(counter.values())
    if total == 0:
        return None, 0.0, 0
    letter, hits = counter.most_common(1)[0]
    ratio = hits / total
    if ratio >= threshold and total >= min_samples:
        return letter, ratio, total
    return None, ratio, total


def explain_char(char: str, codes, lexicon, keyroots, observed, threshold, min_samples):
    """把一个字拆成：字根 → 键位来源 → 拼码 → 与码表比对。"""
    if char not in lexicon:
        return None
    roots = lexicon[char]
    code = max(codes[char], key=len) if char in codes else ''
    rows, assembled, unresolved = [], [], []
    for index, root in enumerate(roots):
        actual = code[index] if index < len(code) else '-'
        if is_pua(root):
            letter, ratio, total = verdict(observed[root], threshold, min_samples)
            source = f'PUA 统计 U+{ord(root):05X}'
            detail = f'n={total} {ratio:.0%}'
        elif root in keyroots:
            letter, ratio, total = keyroots[root], 1.0, 0
            source = 'key-roots 表'
            detail = '直接命中'
        else:
            letter, ratio, total = None, 0.0, 0
            source = '可读字根'
            detail = '表内无此根'
        rows.append((index + 1, root, letter, actual, source, detail))
        assembled.append(letter or '?')
        if letter is None:
            unresolved.append(root)
    guess = ''.join(assembled)
    return {
        'char': char, 'roots': roots, 'code': code, 'rows': rows,
        'guess': guess, 'unresolved': unresolved,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description='五笔86 字根 PUA 解码器')
    parser.add_argument('--chars', default=DEFAULT_CHARS, help='要解释的字（连续字符串）')
    parser.add_argument('--all-pua', action='store_true', help='输出完整 PUA 解码表')
    parser.add_argument('--threshold', type=float, default=0.9)
    parser.add_argument('--min-samples', type=int, default=3)
    args = parser.parse_args()

    for path in (CODES, LEXI, KEYROOTS):
        if not path.is_file():
            print(f'缺少数据文件：{path}', file=sys.stderr)
            if path == LEXI:
                print('  先跑：./data/sources/fetch-wubi-chaizi.sh', file=sys.stderr)
            return 2

    codes = read_codes(CODES)
    lexicon = read_lexicon(LEXI)
    keyroots = read_keyroots(KEYROOTS)
    print(f'码表 {len(codes)} 字 · 字根串 {len(lexicon)} 字 · key-roots {len(keyroots)} 个可读字根')

    observed, witnesses = decode_pua(codes, lexicon)
    confident = sum(1 for c in observed.values()
                    if verdict(c, args.threshold, args.min_samples)[0])
    print(f'PUA 字根 {len(observed)} 个，其中 {confident} 个可解码'
          f'（一致率 ≥{args.threshold:.0%}、样本 ≥{args.min_samples}）\n')

    if args.all_pua:
        print('=== 完整 PUA 解码表 ===')
        for root, counter in sorted(observed.items(), key=lambda kv: -sum(kv[1].values())):
            letter, ratio, total = verdict(counter, args.threshold, args.min_samples)
            mark = letter or '?'
            dist = ' '.join(f'{k}:{v}' for k, v in counter.most_common(3))
            print(f'U+{ord(root):05X}  n={total:>4}  {mark}  {ratio:>4.0%}  {dist}')
        print()

    chars = [c for c in dict.fromkeys(args.chars) if not c.isspace()]
    print(f'=== 目标 {len(chars)} 字 ===')
    solved = partial = missing = 0
    for char in chars:
        result = explain_char(char, codes, lexicon, keyroots, observed,
                              args.threshold, args.min_samples)
        if result is None:
            print(f'\n{char}  ❌ 字根串表里没有这个字')
            missing += 1
            continue
        rows, code, guess = result['rows'], result['code'], result['guess']
        matched = guess == code
        if matched and not result['unresolved']:
            solved += 1
        else:
            partial += 1
        flag = '（参考）一致' if matched else '（参考）不一致或不全'
        print(f'\n{char}  码表={code}  字根串拼接={guess}  {flag}')
        for index, root, letter, actual, source, detail in rows:
            show = f'U+{ord(root):05X}' if is_pua(root) else root
            print(f'   {index}. {show:<10} → {letter or "?":<2} '
                  f'(码位 {actual})  {source}  {detail}')
        if result['unresolved']:
            print(f'   未解析：{" ".join(result["unresolved"])}')

    print(f'\n统计：拼接参考一致 {solved} / 有缺口或不一致 {partial} / 缺数据 {missing}')
    print('注意：拼接只作参考——字根串是字形拆分，五笔会跳过小部件并叠加识别码；')
    print('      判定依据是每条 PUA 的统计置信度，不是拼接是否等于码表。')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
