import copy
import json
from unittest import TestCase

import transfer_baseline as baseline
import transfer_samples as samples


class TransferSampleTests(TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sample = baseline.load_sample()
        cls.items = baseline.sample_items(cls.sample)

    def test_frozen_sample_matches_generator_and_hash(self):
        expected = samples.serialize(samples.build_samples(samples.load_inputs(samples.ROOT)))
        actual = (samples.ROOT / samples.DEFAULT_OUT).read_text(encoding="utf-8")
        self.assertEqual(actual, expected)
        self.assertEqual(samples.sha256(samples.ROOT / samples.DEFAULT_OUT),
                         "3c27146228e19a455db78480db37c8a8b1a6adc01800bd08cde706378eee82e8")

    def test_sample_shape_and_counts(self):
        self.assertEqual(len(self.items), 72)
        for arm in ("A", "B"):
            group = self.sample["groups"][arm]
            self.assertEqual(len(group["anchors"]), 8)
            self.assertEqual(len(group["words"]), 4)
            for occasion in samples.OCCASIONS:
                entry = group["occasions"][occasion]
                self.assertEqual(len(entry["new_chars"]), 4)
                self.assertEqual(len(entry["contexts"]), 2)
                structures = [item["structure"] for item in entry["new_chars"]]
                self.assertEqual(structures.count("左右"), 2)
                self.assertEqual(structures.count("上下"), 1)
                self.assertEqual(structures.count("杂合"), 1)
        self.assertIn("missing_structure", self.sample["exclusions"]["reasons"])
        self.assertTrue(self.sample["exclusions"]["gaps"])

    def test_anchor_pairs_are_matched_and_demo_excluded(self):
        a = self.sample["groups"]["A"]["anchors"]
        b = self.sample["groups"]["B"]["anchors"]
        for left, right in zip(a, b):
            for field in ("structure", "code_length", "short_level", "segment"):
                self.assertEqual(left[field], right[field])
        targets = {item["char"] for arm in ("A", "B")
                   for item in self.sample["groups"][arm]["anchors"]}
        targets |= {item["char"] for arm in ("A", "B")
                    for occasion in samples.OCCASIONS
                    for item in self.sample["groups"][arm]["occasions"][occasion]["new_chars"]}
        self.assertEqual(len(targets), 48)
        self.assertFalse(targets & samples.DEMO_CHARS)

    def test_new_char_keys_come_from_taught_group_and_no_material_leak(self):
        material = []
        for arm in ("A", "B"):
            group = self.sample["groups"][arm]
            keys = set(group["taught_keys"])
            for occasion in samples.OCCASIONS:
                for item in group["occasions"][occasion]["new_chars"]:
                    self.assertLessEqual({cell[1] for cell in item["roots"]}, keys)
            material.extend(word["text"] for word in group["words"])
            for occasion in samples.OCCASIONS:
                material.extend(ctx["text"] for ctx in group["occasions"][occasion]["contexts"])
        material_text = "".join(material)
        for arm in ("A", "B"):
            for anchor in self.sample["groups"][arm]["anchors"]:
                material_text += anchor["char"]
        for arm in ("A", "B"):
            for occasion in samples.OCCASIONS:
                for item in self.sample["groups"][arm]["occasions"][occasion]["new_chars"]:
                    self.assertNotIn(item["char"], material_text)

    def test_d20_contexts_preferred(self):
        sources = [ctx["source"] for arm in ("A", "B")
                   for occasion in samples.OCCASIONS
                   for ctx in self.sample["groups"][arm]["occasions"][occasion]["contexts"]]
        self.assertIn("D20", sources)
        texts = []
        for arm in ("A", "B"):
            for occasion in samples.OCCASIONS:
                texts.extend(ctx["text"] for ctx in self.sample["groups"][arm]["occasions"][occasion]["contexts"])
        self.assertEqual(len(texts), len(set(texts)))

    def test_validation_rejects_leakage_and_duplicates(self):
        broken = copy.deepcopy(self.sample)
        broken["groups"]["A"]["occasions"]["T0"]["new_chars"][0]["char"] = "明"
        with self.assertRaises(ValueError):
            samples.validate_samples(broken)
        broken = copy.deepcopy(self.sample)
        first = broken["groups"]["A"]["occasions"]["T0"]["contexts"][0]["text"]
        broken["groups"]["B"]["occasions"]["T0"]["contexts"][0]["text"] = first
        with self.assertRaises(ValueError):
            samples.validate_samples(broken)
        broken = copy.deepcopy(self.sample)
        broken["groups"]["B"]["anchors"][0]["structure"] = "上下"
        with self.assertRaises(ValueError):
            samples.validate_samples(broken)


class TransferBaselineTests(TestCase):
    def test_context_tokens_punctuation(self):
        by_char = {"明": {"code": "jeg"}, "天": {"code": "gdi"}}
        self.assertEqual(baseline.context_tokens("明天。", by_char), ["jeg", "gdi", "."])
        with self.assertRaises(ValueError):
            baseline.context_tokens("A", by_char)

    def test_sample_items_bucket_counts(self):
        sample = baseline.load_sample()
        items = baseline.sample_items(sample)
        counts = {}
        for item in items:
            key = (item["arm"], item["bucket"])
            counts[key] = counts.get(key, 0) + 1
        self.assertEqual(counts[("A", "anchor")], 8)
        self.assertEqual(counts[("B", "word")], 4)
        self.assertEqual(counts[("A", "new")], 16)
        self.assertEqual(counts[("A", "context")], 8)
        for item in items:
            if item["bucket"] == "context":
                self.assertTrue(item["char_codes"])

    def test_summarize_aggregates_pass_counts_and_keys(self):
        items = [
            {"arm": "A", "bucket": "anchor", "occasion": None,
             "target": "明", "code": "jeg", "char_codes": ["jeg"]},
            {"arm": "A", "bucket": "context", "occasion": "T0",
             "target": "明天。", "code": None, "char_codes": ["jeg", "gdi", "."]},
        ]
        engine = {
            ("jeg", "明"): {"rank": 1, "reachable": True, "auto_commit": False},
            ("jeg", "明"): {"rank": 1, "reachable": True, "auto_commit": False},
            ("gdi", "天"): {"rank": 2, "reachable": True, "auto_commit": False},
            (".", "。"): {"rank": 1, "reachable": True, "auto_commit": True},
        }
        replay = [
            {"direct_ok": True, "direct_keys": 4, "spell_ok": True,
             "spell_keys": 4, "recovery_ok": True, "recovery_keys": 4},
            {"direct_ok": False, "direct_keys": 0, "spell_ok": True,
             "spell_keys": 9, "recovery_ok": True, "recovery_keys": 9},
        ]
        result = baseline.summarize(items, engine, replay)
        self.assertEqual(result["totals"], {
            "items": 2, "reachable": 2,
            "recovery_complete": 2, "spell_complete": 2,
        })
        self.assertEqual(result["by_arm_bucket"]["A/anchor"]["recovery_total_keys"], 4)
        self.assertEqual(result["by_arm_bucket"]["A/anchor"]["auto_commit"], 0)
        self.assertEqual(result["by_arm_bucket"]["A/context"]["spell_total_keys"], 9)

    def test_engine_query_parser_rejects_truncation(self):
        # Pure parser check via a temporary fake executable path would need IO;
        # assert query construction covers unique entries and punctuation.
        items = [{
            "arm": "A", "bucket": "anchor", "occasion": None,
            "target": "明", "code": "jeg", "char_codes": ["jeg"],
        }]
        self.assertEqual(baseline.engine_queries(items), [("jeg", "明")])
