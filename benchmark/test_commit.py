import unittest

from commit import split, summarize


class CommitTests(unittest.TestCase):
    def test_split_and_medians(self):
        record = dict(callbacks=[
            dict(index=1, kind="marked", ms=4.0),
            dict(index=2, kind="marked", ms=3.0),
            dict(index=2, kind="commit", ms=5.0),
        ])
        self.assertEqual(split(record, "g "), dict(
            letter_first=[4.0], space_first=[3.0], space_commit=[5.0]))
        rows = {"steady": [dict(keys="g ", record=record)] * 2}
        self.assertEqual(summarize(rows)["steady"], dict(
            letter_first=4.0, space_first=3.0, space_commit=5.0, finish=2.0, spaces=2))
        with self.assertRaises(ValueError):
            split(dict(callbacks=[dict(index=1, kind="marked", ms=1.0)]), "g ")
        with self.assertRaises(ValueError):
            summarize({"steady": [dict(keys="g ", record=record)]})
