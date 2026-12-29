import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from choices import SOURCES, choice_tasks, summarize


class ChoiceTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        orders = [list(SOURCES), list(SOURCES)[::-1]]
        self.study = self.folder / "study.json"
        self.study.write_text(json.dumps(dict(schema=5, status="COMPLETE", restored=True,
            baseline=dict(boot="test"), sources=SOURCES, orders=orders, hold=45, gap=95,
            tasks=choice_tasks(), started=0, finished=80)))
        i = 0
        for n, order in enumerate(orders):
            for p in order:
                for label, keys, target in choice_tasks():
                    record = dict(current_source=SOURCES[p], thermal_state=0, keys_seen=len(keys),
                                  text=target, marked_at_end=label == "next")
                    row = dict(start=i, elapsed=1, round=n, product=p, label=label, keys=keys,
                               expected=target, source=SOURCES[p], record=record, waited=0, load=[1])
                    (self.folder / f"{n}-{p}-{label}.json").write_text(json.dumps(row))
                    i += 1

    def test_preserves_pending(self):
        self.assertEqual(summarize(self.folder)["outputs"]["apple"]["next"], [["蹊跷", True]] * 2)

    def test_keeps_trailing_spaces(self):
        path = self.folder / "1-glimmer-default.json"
        row = json.loads(path.read_text())
        row["record"]["text"] += " "
        path.write_text(json.dumps(row))
        self.assertEqual(summarize(self.folder)["changed"]["glimmer"], ["default"])

    def test_rejects_unrestored(self):
        self.study.write_text(json.dumps(dict(json.loads(self.study.read_text()), restored=False)))
        with self.assertRaises(ValueError):
            summarize(self.folder)

    def test_rejects_missing_key(self):
        path = self.folder / "1-apple-back.json"
        row = json.loads(path.read_text())
        row["record"]["keys_seen"] -= 1
        path.write_text(json.dumps(row))
        with self.assertRaises(ValueError):
            summarize(self.folder)
