from unittest import TestCase
from context_report import ABC, TARGET, methods, report


class ContextTests(TestCase):
    def setUp(self):
        via = dict(active=True,tis=ABC,context=ABC)
        pre = dict(active=True,tis=TARGET,context=TARGET,output="empty")
        post = dict(pre,keys=6,output="latin",marks=0,inserts=6)
        rows = [[n,ABC,m,via,TARGET,pre.copy(),post.copy()]
                for n in range(6) for m in methods(n,True)]
        self.batch = dict(control=True,baseline=dict(boot="same"),status="COMPLETE",
                          restored=True,rows=rows)

    def test_disagreement(self):
        self.batch["rows"][0][-1]["context"]=ABC
        counts = report(self.batch)["tis/external"]
        self.assertEqual((counts["disagree"],counts["latin"]),(1,2))

    def test_missing(self):
        self.batch["rows"].pop()
        with self.assertRaises(ValueError):
            report(self.batch)

    def test_incomplete_keys(self):
        self.batch["rows"][1][-1]["keys"]=5
        with self.assertRaises(ValueError):
            report(self.batch)
