import unittest
from unittest.mock import patch
from audit import coverage
from batch import check, tasks


class EvidenceTests(unittest.TestCase):
    def test_coverage_excludes_absent(self):
        actual = coverage({"aa":{"甲","乙"},"b":{"丙"}},
                          [("sample","aa","甲"),("sample","b","丙"),("sample","b","丁")])
        self.assertEqual(dict(actual["sample"]),dict(total=3,present=2,unique=1,crowded=0))

    def test_environment_drift(self):
        for key in ("boot","power","model","client","policy"):
            with self.assertRaises(RuntimeError):
                check({key:"first"},{key:"second"},"mock")

    @patch("batch.current",return_value="other")
    def test_focus_guard(self, _):
        with self.assertRaises(RuntimeError):
            check({},{},"required")

    def test_tasks(self):
        panel = tasks()
        self.assertEqual(len({label for label,_,_ in panel}),len(panel))
        self.assertEqual(sum(len(target) for label,_,target in panel if label.startswith("simple")),25)
        self.assertTrue(all(len(keys)<60 and target for _,keys,target in panel))

    def test_two_stage_space(self):
        from panel_report import latency
        record = dict(text="一", current_source="test", keys_seen=2,
                      events=[dict(key="g", ms=2),dict(key=" ",ms=3)],
                      callbacks=[dict(index=1,kind="marked",ms=2),
                                 dict(index=2,kind="marked",ms=3),
                                 dict(index=2,kind="commit",ms=8)])
        result = latency(record,"g ")
        self.assertEqual(result["space"],[8])
        self.assertEqual(result["space_first"],[3])
        record["callbacks"].pop()
        with self.assertRaises(ValueError):
            latency(record,"g ")

    def test_incomplete_panel(self):
        from panel_report import score
        import tempfile
        from suite import write
        from pathlib import Path
        with tempfile.TemporaryDirectory() as tmp:
            write(Path(tmp)/"study.json",dict(status="BLOCKED"))
            with self.assertRaises(ValueError):
                score(Path(tmp))
