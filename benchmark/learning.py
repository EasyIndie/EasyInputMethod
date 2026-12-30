"""T-LOOP-04: explain same-code swaps, confirmation keys and restart state.

Runs only isolated temporary roots (prefix ime-learning-), never the installed
input method or user data. Every observed ranking must match the documented
core rules; an unexplained swap raises FAIL.
"""
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

from suite import DATA, HERE, sha

ROOT = HERE.parent
ENGINE = HERE / "out/engine"
REPLAY = HERE / "out/learning-replay"
CORE_PATH = DATA / "wubi86-core.tsv"
B0_PATH = DATA / "B0-runtime.tsv"
ITEMS = {"ytfy": ["高等教育", "义务教育"], "khkh": ["跟踪", "中路", "踌躇", "蹊跷"]}
CODES = ("ytfy", "khkh")
SELECTION_COUNTS = (0, 1, 2, 4, 8)
ROUNDS = int(os.environ.get("LEARNING_ROUNDS", "3"))
FIXED_SEQUENCES = (
    ("ytfy␠", "ytfy "),
    ("ytfy2", "ytfy2"),
    ("khkh␠", "khkh "),
    ("khkh2", "khkh2"),
    ("khkh3", "khkh3"),
    ("khkh=␠", "khkh= "),
    ("khkh=-␠", "khkh=- "),
)
MAX_U32 = 2**32 - 1


def ensure_replay():
    sources = [HERE / "learning_replay.swift", ROOT / "target/release/libime_ffi.a"]
    missing = [path for path in sources if not path.is_file()]
    if missing:
        raise RuntimeError("缺少学习回放构建输入；先运行 make benchmark-build：" +
                           ", ".join(str(p) for p in missing))
    if REPLAY.is_file() and all(REPLAY.stat().st_mtime >= p.stat().st_mtime for p in sources):
        return
    subprocess.run([
        "swiftc", "-O", "-warnings-as-errors",
        "-I", str(ROOT / "crates/ime-ffi/include"),
        str(HERE / "learning_replay.swift"), str(ROOT / "target/release/libime_ffi.a"),
        "-o", str(REPLAY),
    ], check=True)


def load_core(path=CORE_PATH):
    weights = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) >= 3:
            weights[(fields[0], fields[1])] = int(fields[2])
    return weights


def load_short2(path=B0_PATH):
    short2 = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) >= 6:
            slots = fields[5].split("/")
            if len(slots) >= 2 and slots[1] != "-":
                short2[fields[0]] = slots[1]
    return short2


def dict_map(rows):
    return {(scheme, code, text): int(weight) for scheme, code, text, weight in rows}


def dict_rows(mapping):
    return [[scheme, code, text, weight] for (scheme, code, text), weight in sorted(mapping.items())]


def predicted_order(input_code, candidates, dictionary, core, short2):
    """Mirror compare_candidates + promote_learned for non-pinyin candidates."""
    items = []
    for cand in candidates:
        if cand["source"] != "code_table":
            raise ValueError("模拟器只覆盖五笔码表来源：" + cand["source"])
        text = cand["text"]
        code = cand["code"].replace(" ", "")
        is_user = (code, text) not in core
        weight = 0 if is_user else core[(code, text)]
        learned = dictionary.get(("wubi", code, text), 0)
        if len(input_code) == 1 and code == input_code:
            is_short = True
        elif len(input_code) == 2 and code == input_code and short2.get(text) == input_code:
            is_short = True
        else:
            is_short = False
        items.append({
            "text": text, "code": code, "weight": weight,
            "is_user_word": is_user, "learned": learned,
            "score": learned if is_user else weight,
            "is_prefix": bool(cand.get("is_prefix")),
            "is_fuzzy": False, "is_short": is_short,
        })

    items.sort(key=lambda item: (
        -int(item["is_short"]),
        -int(item["is_user_word"] and item["learned"] >= 2),
        int(item["is_fuzzy"]),
        -item["score"], -item["weight"],
        int(item["is_prefix"]), item["text"].encode("utf-8"),
    ))
    if len(items) >= 2:
        first_is_short = items[0]["is_short"]
        index = 0
        while index < len(items):
            learned = items[index]["learned"]
            steps = 0 if learned == 0 else (1 if learned <= 3 else 2)
            if steps == 0:
                index += 1
                continue
            item = items[index]
            cls = (item["is_short"], bool(item["is_user_word"] and learned >= 2),
                   item["is_fuzzy"])
            floor = index
            while floor > 0:
                prev = items[floor - 1]
                if (prev["is_short"], bool(prev["is_user_word"] and prev["learned"] >= 2),
                        prev["is_fuzzy"]) != cls:
                    break
                floor -= 1
            first_learned = items[0]["learned"]
            reaches_first = (learned >= 8 and learned >= first_learned * 2
                             and not first_is_short)
            protected = 1 if index > 0 and not reaches_first else 0
            target = max(index - steps, floor, protected)
            if target < index:
                moved = items.pop(index)
                items.insert(target, moved)
            index += 1
    return [item["text"] for item in items], items


class Replay:
    def __init__(self, folder):
        ensure_replay()
        self.config = Path(folder) / "config.toml"
        self.process = subprocess.Popen(
            [str(REPLAY), str(self.config)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True,
        )

    def call(self, op):
        self.process.stdin.write(json.dumps(op, ensure_ascii=False) + "\n")
        self.process.stdin.flush()
        line = self.process.stdout.readline()
        if not line:
            error = self.process.stderr.read()
            raise RuntimeError("学习回放提前退出：" + error)
        return json.loads(line)

    def close(self):
        if self.process.poll() is None:
            self.process.stdin.close()
            code = self.process.wait(timeout=30)
            if code != 0:
                raise RuntimeError("学习回放退出码 " + str(code) + "：" +
                                   self.process.stderr.read())
        return self.process.stderr.read() if self.process.stderr else ""


def changed_rules(before, action, candidate, input_code):
    """Apply the real score rule and return (after, detail)."""
    after = dict(before)
    scheme = "pinyin" if candidate["source"] == "pinyin" else "wubi"
    code = candidate["code"].replace(" ", "")
    text = candidate["text"]
    key = (scheme, code, text)
    old = before.get(key, 0)
    if action == "learn":
        new = min(old + 1, MAX_U32)
        after[key] = new
        return after, {"action": "learn", "key": list(key), "old": old, "new": new,
                       "increment": 1}
    if scheme != "wubi":
        raise ValueError("learn_preferred 只适用于五笔")
    prefix = input_code if (input_code and "z" not in input_code
                            and code.startswith(input_code)) else code
    exact = code == prefix
    group = [(k, v) for k, v in before.items()
             if k[0] == "wubi" and k[1].startswith(prefix)
             and (k[1] == prefix) == exact]
    largest = max((v for _, v in group), default=0)
    divisor = 2 if largest > MAX_U32 // 2 else 1

    def normalized(value):
        return max(value // divisor, 1)

    if divisor == 2:
        for other_key, value in group:
            if other_key != key:
                after[other_key] = normalized(value)
    leader = max((normalized(value) for other_key, value in group
                  if other_key != key), default=0)
    current = normalized(old) if old else 0
    increment = leader // 4 + 1
    new = min(current + increment, MAX_U32)
    after[key] = new
    return after, {
        "action": "learn_preferred", "key": list(key), "prefix": prefix,
        "exact": exact, "divisor": divisor, "leader": leader,
        "old": old, "current": current, "increment": increment, "new": new,
    }


def snapshot(replay, codes=CODES):
    result = {"codes": {}, "dictionary": None}
    for code in codes:
        response = replay.call({"op": "query", "code": code})
        result["codes"][code] = response["candidates"]
        if result["dictionary"] is None:
            result["dictionary"] = response["dictionary"]
        elif response["dictionary"] != result["dictionary"]:
            raise ValueError("同一快照内词库不一致")
    return result


def condense(snapshot_value):
    return {
        "orders": {code: [{"rank": cand["rank"], "text": cand["text"],
                           "code": cand["code"], "weight": cand["weight"],
                           "source": cand["source"], "is_prefix": cand["is_prefix"]}
                          for cand in candidates]
                   for code, candidates in snapshot_value["codes"].items()},
        "dictionary": snapshot_value["dictionary"],
    }


def validate_snapshot(snapshot_value, core, short2, codes=CODES):
    dictionary = dict_map(snapshot_value["dictionary"])
    for code in codes:
        candidates = snapshot_value["codes"][code]
        observed = [cand["text"] for cand in candidates]
        predicted, _ = predicted_order(code, candidates, dictionary, core, short2)
        if observed != predicted:
            raise ValueError(f"未解释换位 FAIL code={code} observed={observed} "
                             f"predicted={predicted} dict={snapshot_value['dictionary']}")


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True)


def digest(value):
    return hashlib.sha256(canonical(value).encode("utf-8")).hexdigest()


def ranks_of(condensed, code):
    return {item["text"]: item["rank"] for item in condensed["orders"][code]}


def related(base_condensed, after_condensed, code):
    before = ranks_of(base_condensed, code)
    after = ranks_of(after_condensed, code)
    return [{"text": text, "before": before.get(text), "after": after.get(text)}
            for text in dict.fromkeys(list(before) + list(after))
            if before.get(text) != after.get(text)]


def fixed_sequence_trial(keys, core, short2):
    with tempfile.TemporaryDirectory(prefix="ime-learning-") as folder:
        replay = Replay(folder)
        before = snapshot(replay)
        validate_snapshot(before, core, short2)
        response = replay.call({"op": "keys", "keys": keys})
        after = snapshot(replay)
        validate_snapshot(after, core, short2)
        mapping = dict_map(before["dictionary"])
        events = response.get("events", [])
        rules = []
        for event in events:
            action = "learn_preferred" if event["preferred"] else "learn"
            expected, detail = changed_rules(
                mapping, action, event["candidate"], event["buffer"])
            if expected != dict_map(after["dictionary"]):
                raise ValueError(f"分数规则不符 events={events} actual={after['dictionary']}")
            mapping = expected
            rules.append({
                "key": event["key"], "page": event["page"], "index": event["index"],
                "preferred": event["preferred"], "input": event["buffer"],
                "candidate": event["candidate"], "rule": detail,
            })
        if not events and dict_map(after["dictionary"]) != dict_map(before["dictionary"]):
            raise ValueError("无选词事件却改写了词库")
        replay.close()
        restarted_replay = Replay(folder)
        restarted = snapshot(restarted_replay)
        restarted_replay.close()
        if condense(restarted) != condense(after):
            raise ValueError("固定键序重启后不一致")
        chosen_code = "ytfy" if keys.startswith("ytfy") else "khkh"
        other_code = "khkh" if chosen_code == "ytfy" else "ytfy"
        return {
            "keys": keys, "text": response["text"],
            "selected": response.get("selected"),
            "rules": rules,
            "before": condense(before), "after": condense(after),
            "related": related(condense(before), condense(after), chosen_code),
            "other_code": {"code": other_code,
                           "before": condense(before)["orders"][other_code],
                           "after": condense(after)["orders"][other_code]},
            "restart_matches": True,
        }


def target_trial(code, target, core, short2):
    other = "khkh" if code == "ytfy" else "ytfy"
    with tempfile.TemporaryDirectory(prefix="ime-learning-") as folder:
        replay = Replay(folder)
        checkpoints = {}
        current = snapshot(replay)
        validate_snapshot(current, core, short2)
        checkpoints["0"] = condense(current)
        history = []
        performed = 0
        for checkpoint in SELECTION_COUNTS[1:]:
            while performed < checkpoint:
                before = current
                response = replay.call({"op": "train", "code": code, "target": target})
                after = snapshot(replay)
                validate_snapshot(after, core, short2)
                selected = response["selected"]
                preferred = selected["index"] > 0 or selected["page"] > 0
                action = "learn_preferred" if preferred else "learn"
                expected, detail = changed_rules(
                    dict_map(before["dictionary"]), action, selected, code)
                if expected != dict_map(after["dictionary"]):
                    raise ValueError(f"分数规则不符 {code}/{target}: {after['dictionary']}")
                history.append({
                    "selection": performed + 1,
                    "candidate": selected,
                    "input": code,
                    "rule": detail,
                    "related": related(condense(before), condense(after), code),
                    "other_code_order": condense(after)["orders"][other],
                })
                current = after
                performed += 1
            checkpoints[str(checkpoint)] = condense(current)
        replay.close()
        restarted_replay = Replay(folder)
        restarted = snapshot(restarted_replay)
        restarted_replay.close()
        if condense(restarted) != checkpoints["8"]:
            raise ValueError(f"重启后状态不一致 {code}/{target}")
        return {
            "code": code, "target": target,
            "checkpoints": checkpoints,
            "history": history,
            "restart_matches": True,
        }


def repeat_roots(trial, label):
    representatives = []
    hashes = []
    for round_index in range(ROUNDS):
        roots = []
        for _ in range(2):
            result = trial()
            roots.append(result)
            hashes.append(digest(result))
        if roots[0] != roots[1]:
            raise ValueError(f"两个新根结果不同：{label} round {round_index + 1}")
        representatives.append(roots[0])
    if any(result != representatives[0] for result in representatives[1:]):
        raise ValueError(f"独立轮次结果不同：{label}")
    return representatives[0], hashes


def synthetic_trial(core, short2):
    with tempfile.TemporaryDirectory(prefix="ime-learning-") as folder:
        replay = Replay(folder)
        for text, times in (("甲乙", 3), ("丙丁", 1)):
            for _ in range(times):
                response = replay.call({"op": "add", "scheme": "wubi",
                                        "code": "khkh", "text": text})
                if response["status"] != 0:
                    raise ValueError("合成词库添加失败")
        initial = snapshot(replay)
        validate_snapshot(initial, core, short2)
        steps = []
        for _ in range(2):
            before = snapshot(replay)
            response = replay.call({"op": "train", "code": "khkh", "target": "踌躇"})
            after = snapshot(replay)
            validate_snapshot(after, core, short2)
            selected = response["selected"]
            preferred = selected["index"] > 0 or selected["page"] > 0
            action = "learn_preferred" if preferred else "learn"
            expected, detail = changed_rules(
                dict_map(before["dictionary"]), action, selected, "khkh")
            if expected != dict_map(after["dictionary"]):
                raise ValueError("合成同码词库分数规则不符")
            steps.append({
                "candidate": selected, "rule": detail,
                "related": related(condense(before), condense(after), "khkh"),
            })
        trained = snapshot(replay)
        export_path = Path(folder) / "export.tsv"
        response = replay.call({"op": "export", "path": str(export_path)})
        if response["status"] != 0 or not export_path.is_file():
            raise ValueError("导出失败")
        exported_text = export_path.read_text(encoding="utf-8")
        missing = replay.call({"op": "remove", "scheme": "wubi",
                               "code": "khkh", "text": "不存在"})
        if missing["status"] != -9:
            raise ValueError("删除不存在词条应返回 NOT_FOUND")
        before_remove = snapshot(replay)
        response = replay.call({"op": "remove", "scheme": "wubi",
                                "code": "khkh", "text": "甲乙"})
        if response["status"] != 0:
            raise ValueError("精确删除失败")
        after_remove = snapshot(replay)
        validate_snapshot(after_remove, core, short2)
        remaining = dict_map(after_remove["dictionary"])
        before_map = dict_map(before_remove["dictionary"])
        if ("wubi", "khkh", "甲乙") in remaining:
            raise ValueError("精确删除后词条仍在")
        if any(key != ("wubi", "khkh", "甲乙") and remaining.get(key) != value
               for key, value in before_map.items()):
            raise ValueError("单项删除改写了其它词条的分数")
        response = replay.call({"op": "import", "path": str(export_path)})
        if response["status"] != 0:
            raise ValueError("导入失败")
        restored = snapshot(replay)
        validate_snapshot(restored, core, short2)
        if dict_map(restored["dictionary"]) != before_map:
            raise ValueError("导出再导入未恢复相同初态")
        if condense(restored)["orders"] != condense(before_remove)["orders"]:
            raise ValueError("恢复到相同初态后候选顺序不同")
        replay.close()
        restarted_replay = Replay(folder)
        restarted = snapshot(restarted_replay)
        restarted_replay.close()
        if condense(restarted) != condense(restored):
            raise ValueError("导入后重启顺序不一致")
        with tempfile.TemporaryDirectory(prefix="ime-learning-") as other_folder:
            other = Replay(other_folder)
            response = other.call({"op": "import", "path": str(export_path)})
            if response["status"] != 0:
                raise ValueError("新根导入失败")
            imported_fresh = snapshot(other)
            other.close()
            other_restart = Replay(other_folder)
            fresh_restarted = snapshot(other_restart)
            other_restart.close()
        if condense(imported_fresh) != condense(restored):
            raise ValueError("新根导入恢复顺序不一致")
        if condense(fresh_restarted) != condense(restored):
            raise ValueError("新根导入重启恢复顺序不一致")
        return {
            "initial": condense(initial),
            "steps": steps,
            "trained": condense(trained),
            "export_sha256": hashlib.sha256(exported_text.encode("utf-8")).hexdigest(),
            "missing_remove_status": missing["status"],
            "removed": condense(after_remove),
            "other_entries_preserved": True,
            "restored": condense(restored),
            "restored_order_matches": True,
            "restart_matches": True,
            "fresh_root_matches": True,
            "fresh_root_initial": condense(fresh_restarted),
        }


def shortcode_guard_trial(core, short2):
    with tempfile.TemporaryDirectory(prefix="ime-learning-") as folder:
        replay = Replay(folder)
        before = snapshot(replay, codes=("j",))
        validate_snapshot(before, core, short2, codes=("j",))
        steps = []
        for _ in range(8):
            current = snapshot(replay, codes=("j",))
            response = replay.call({"op": "train", "code": "j", "target": "时"})
            after = snapshot(replay, codes=("j",))
            validate_snapshot(after, core, short2, codes=("j",))
            selected = response["selected"]
            preferred = selected["index"] > 0 or selected["page"] > 0
            action = "learn_preferred" if preferred else "learn"
            expected, detail = changed_rules(
                dict_map(current["dictionary"]), action, selected, "j")
            if expected != dict_map(after["dictionary"]):
                raise ValueError("简码保护轨迹分数规则不符")
            steps.append({"candidate": selected, "rule": detail})
        final = snapshot(replay, codes=("j",))
        replay.close()
        restarted_replay = Replay(folder)
        restarted = snapshot(restarted_replay, codes=("j",))
        restarted_replay.close()
        if condense(restarted) != condense(final):
            raise ValueError("简码保护重启不一致")
        order = final["codes"]["j"]
        first = order[0]
        target = next(cand for cand in order if cand["text"] == "时")
        learned = dict_map(final["dictionary"]).get(("wubi", "jf", "时"), 0)
        if not (first["text"] == "是" and first["code"] == "j"
                and learned >= 8 and target["rank"] != 1):
            raise ValueError("简码保护反例未成立")
        return {
            "before": condense(before), "after": condense(final),
            "steps": steps,
            "first_is_short_code": True,
            "first": first, "target": target, "target_learned": learned,
            "blocked": True, "restart_matches": True,
        }


def run():
    core = load_core()
    short2 = load_short2()
    fixed = {}
    for label, keys in FIXED_SEQUENCES:
        result, hashes = repeat_roots(
            lambda keys=keys: fixed_sequence_trial(keys, core, short2),
            f"fixed {label}")
        result["root_hashes"] = hashes
        result["rounds_identical"] = True
        fixed[label] = result

    matrix = {}
    for code, targets in ITEMS.items():
        matrix[code] = {}
        for target in targets:
            result, hashes = repeat_roots(
                lambda code=code, target=target: target_trial(code, target, core, short2),
                f"target {code}/{target}")
            result["root_hashes"] = hashes
            result["rounds_identical"] = True
            matrix[code][target] = result

    synthetic, synthetic_hashes = repeat_roots(
        lambda: synthetic_trial(core, short2), "synthetic dictionary")
    synthetic["root_hashes"] = synthetic_hashes
    guard, guard_hashes = repeat_roots(
        lambda: shortcode_guard_trial(core, short2), "shortcode guard")
    guard["root_hashes"] = guard_hashes

    return {
        "engine": sha(ENGINE),
        "table": sha(CORE_PATH),
        "rounds": ROUNDS,
        "roots_per_round": 2,
        "selection_counts": list(SELECTION_COUNTS),
        "fixed_sequences": fixed,
        "target_matrix": matrix,
        "synthetic_dictionary": synthetic,
        "shortcode_guard": guard,
    }


def summary(report):
    fixed = {}
    for label, result in report["fixed_sequences"].items():
        fixed[label] = {
            "text": result["text"],
            "selected": result["selected"]["text"] if result.get("selected") else None,
            "score": result["after"]["dictionary"],
            "related": result["related"],
            "restart_matches": result["restart_matches"],
        }
    matrix = {}
    for code, targets in report["target_matrix"].items():
        matrix[code] = {}
        for target, result in targets.items():
            matrix[code][target] = {
                "ranks_at_counts": {
                    count: next((item["rank"] for item in snapshot["orders"][code]
                                 if item["text"] == target), None)
                    for count, snapshot in result["checkpoints"].items()
                },
                "score_at_counts": {
                    count: next((weight for scheme, c, text, weight
                                 in snapshot["dictionary"]
                                 if scheme == "wubi" and text == target), 0)
                    for count, snapshot in result["checkpoints"].items()
                },
                "restart_matches": result["restart_matches"],
            }
    return {
        "engine": report["engine"],
        "table": report["table"],
        "rounds": report["rounds"],
        "roots_per_round": report["roots_per_round"],
        "identical_roots_and_rounds": True,
        "fixed_sequences": fixed,
        "target_matrix": matrix,
        "synthetic_dictionary": {
            "export_sha256": report["synthetic_dictionary"]["export_sha256"],
            "removed": True,
            "restored": True,
            "restart_matches": report["synthetic_dictionary"]["restart_matches"],
            "fresh_root_matches": report["synthetic_dictionary"]["fresh_root_matches"],
        },
        "shortcode_guard": {
            "first": report["shortcode_guard"]["first"]["text"],
            "target": report["shortcode_guard"]["target"]["text"],
            "target_rank": report["shortcode_guard"]["target"]["rank"],
            "target_learned": report["shortcode_guard"]["target_learned"],
            "blocked": report["shortcode_guard"]["blocked"],
        },
    }


if __name__ == "__main__":
    report = run()
    (HERE / "out").mkdir(exist_ok=True)
    (HERE / "out/learning.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8")
    print(json.dumps(summary(report), ensure_ascii=False, sort_keys=True))
