from unittest import TestCase

from switch_report import APPS, TARGET, plan, report
from switching import ABC, classify


class SwitchTests(TestCase):
    def setUp(self):
        rows = [[app,m,TARGET,"一地在","g f d " if m=="typed" else None]
                for app in APPS for m in plan()]
        self.study = dict(switch=True,initial=TARGET,baseline=dict(boot="same"),
                          restored=True,status="COMPLETE",loads=[1]*len(rows),rows=rows)

    def test_paths(self):
        self.assertEqual(plan()[1:],plan()[:0:-1])
        self.assertEqual(report(self.study)["typed"], {"abc_latin":6,"chinese":6})
        self.assertEqual(classify(TARGET,"g f d\xa0"),"latin")
        self.assertEqual(classify(TARGET,"g f d"),"other")

    def test_skipped(self):
        row = self.study["rows"][1]
        row[2:4] = [ABC,None]
        self.assertEqual(report(self.study)["direct"]["wrong_source"],1)
        row[3] = "g f d "
        with self.assertRaises(ValueError):
            report(self.study)

    def test_truncated(self):
        self.study["rows"].pop()
        with self.assertRaises(ValueError):
            report(self.study)


class EntryTests(TestCase):
    def test_source_and_editor_order(self):
        from entry import routes, summarize
        rows = [[app,src,"一地在","一地在"] for i,src in enumerate(routes())
                for app in (APPS[::-1] if i%2 else APPS)]
        study = dict(entry=True,status="COMPLETE",restored=True,baseline=dict(boot="same"),rows=rows)
        self.assertEqual(len(summarize(study)),18)
        rows[0][1] = ABC
        with self.assertRaises(ValueError):
            summarize(study)
