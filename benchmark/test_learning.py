from unittest import TestCase

import learning


def candidate(text, code, weight, is_prefix=False):
    return {"rank": 0, "text": text, "code": code, "weight": weight,
            "source": "code_table", "is_prefix": is_prefix}


class LearningRuleTests(TestCase):
    def test_learn_increments_selected_score(self):
        before = {("wubi", "khkh", "跟踪"): 1}
        after, detail = learning.changed_rules(
            before, "learn", candidate("跟踪", "khkh", 1222), "khkh")
        self.assertEqual(after, {("wubi", "khkh", "跟踪"): 2})
        self.assertEqual(detail["action"], "learn")
        self.assertEqual(detail["increment"], 1)

    def test_learn_preferred_uses_leader_quarter(self):
        before = {
            ("wubi", "khkh", "跟踪"): 8,
            ("wubi", "khkh", "踌躇"): 1,
        }
        after, detail = learning.changed_rules(
            before, "learn_preferred", candidate("踌躇", "khkh", 518), "khkh")
        self.assertEqual(detail["leader"], 8)
        self.assertEqual(detail["increment"], 3)
        self.assertEqual(detail["current"], 1)
        self.assertEqual(after[("wubi", "khkh", "踌躇")], 4)
        self.assertEqual(after[("wubi", "khkh", "跟踪")], 8)

    def test_learn_preferred_prefix_group(self):
        before = {
            ("wubi", "kh", "中"): 4,
            ("wubi", "khv", "跟"): 2,
            ("wubi", "kht", "路"): 4,
        }
        after, detail = learning.changed_rules(
            before, "learn_preferred", candidate("跟", "khv", 32393), "kh")
        self.assertEqual(detail["prefix"], "kh")
        self.assertFalse(detail["exact"])
        self.assertEqual(detail["leader"], 4)
        self.assertEqual(detail["increment"], 2)
        self.assertEqual(after[("wubi", "khv", "跟")], 4)
        self.assertEqual(after[("wubi", "kh", "中")], 4)

    def test_initial_order_and_promote_steps(self):
        core = {
            ("khkh", "跟踪"): 1222, ("khkh", "中路"): 1020,
            ("khkh", "踌躇"): 518, ("khkh", "跳跃"): 447,
        }
        cands = [candidate("跟踪", "khkh", 1222), candidate("中路", "khkh", 1020),
                 candidate("踌躇", "khkh", 518), candidate("跳跃", "khkh", 447)]
        order, _ = learning.predicted_order("khkh", cands, {}, core, {})
        self.assertEqual(order, ["跟踪", "中路", "踌躇", "跳跃"])
        learned1 = {("wubi", "khkh", "踌躇"): 1}
        order, _ = learning.predicted_order("khkh", cands, learned1, core, {})
        self.assertEqual(order, ["跟踪", "踌躇", "中路", "跳跃"])
        learned4 = {("wubi", "khkh", "踌躇"): 4}
        order, _ = learning.predicted_order("khkh", cands, learned4, core, {})
        self.assertEqual(order, ["跟踪", "踌躇", "中路", "跳跃"])
        learned8 = {("wubi", "khkh", "踌躇"): 8}
        order, _ = learning.predicted_order("khkh", cands, learned8, core, {})
        self.assertEqual(order, ["踌躇", "跟踪", "中路", "跳跃"])

    def test_shortcode_guard_blocks_first(self):
        core = {
            ("j", "是"): 796991, ("jf", "时"): 103735, ("jjjj", "日"): 78695,
        }
        cands = [candidate("是", "j", 796991),
                 candidate("时", "jf", 103735, is_prefix=True),
                 candidate("日", "jjjj", 78695, is_prefix=True)]
        learned = {("wubi", "jf", "时"): 8}
        order, items = learning.predicted_order("j", cands, learned, core, {})
        self.assertEqual(order[0], "是")
        self.assertEqual(order[1], "时")
        self.assertTrue(items[0]["is_short"])
        # Without the short-code first item, the same learned score reaches rank 1.
        no_short = cands[1:]
        core2 = {("jf", "时"): 103735, ("jjjj", "日"): 78695}
        order2, _ = learning.predicted_order("j", [candidate("时", "jf", 103735),
                                                   candidate("日", "jjjj", 78695)],
                                             learned, core2, {})
        self.assertEqual(order2[0], "时")

    def test_user_word_tier_and_partial_handler(self):
        # Synthetic same-code user words: tier >= 2 before table, tier 1 stays low.
        core = {("khkh", "跟踪"): 1222, ("khkh", "中路"): 1020}
        cands = [candidate("跟踪", "khkh", 1222), candidate("中路", "khkh", 1020),
                 candidate("甲乙", "khkh", 0), candidate("丙丁", "khkh", 0)]
        dictionary = {
            ("wubi", "khkh", "甲乙"): 3,
            ("wubi", "khkh", "丙丁"): 1,
        }
        order, _ = learning.predicted_order("khkh", cands, dictionary, core, {})
        self.assertEqual(order, ["甲乙", "跟踪", "丙丁", "中路"])

    def test_unexplained_swap_fails(self):
        core = {("khkh", "跟踪"): 1222, ("khkh", "中路"): 1020}
        cands = [candidate("跟踪", "khkh", 1222), candidate("中路", "khkh", 1020)]
        observed = [candidate("中路", "khkh", 1020), candidate("跟踪", "khkh", 1222)]
        snapshot = {"codes": {"khkh": observed}, "dictionary": []}
        with self.assertRaises(ValueError):
            learning.validate_snapshot(snapshot, core, {}, codes=("khkh",))

    def test_fixed_protocol_shape(self):
        self.assertEqual(len(learning.FIXED_SEQUENCES), 7)
        self.assertEqual(learning.SELECTION_COUNTS, (0, 1, 2, 4, 8))
        self.assertEqual([keys for _, keys in learning.FIXED_SEQUENCES],
                         ["ytfy ", "ytfy2", "khkh ", "khkh2", "khkh3",
                          "khkh= ", "khkh=- "])

    def test_core_and_short_table_are_loaded(self):
        core = learning.load_core()
        self.assertEqual(core[("khkh", "跟踪")], 1222)
        self.assertEqual(core[("ytfy", "高等教育")], 1341)
        self.assertEqual(learning.load_short2().get("中"), "kh")
