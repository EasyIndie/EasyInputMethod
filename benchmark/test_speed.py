from unittest import TestCase

from speed import compare, distribution, speed_tasks


class SpeedTests(TestCase):
    def test_same_work_reversed(self):
        warm, steady, fast = speed_tasks(0)
        self.assertEqual(speed_tasks(1), [warm,fast,steady])
        self.assertEqual(steady[1:],fast[1:])
        self.assertEqual((len(fast[1]),len(fast[2])), (100,50))

    def test_nearest_rank(self):
        self.assertEqual(distribution(list(range(1,201)))["p99"],198)

    def test_missing_callbacks_keep_text_result(self):
        rows = [dict(label=k,keys="g ",expected="一",record=dict(
            text="一",marked_at_end=False,current_source="x",events=[],keys_seen=2))
            for k in ("steady","fast") for _ in range(2)]
        result = compare(rows)
        self.assertEqual(result["fast"]["correct"],[True,True])
        self.assertEqual(len(result["fast"]["incomplete"]),2)
        self.assertNotIn("first", result["fast"])
        with self.assertRaises(ValueError):
            compare(rows[:-1])
