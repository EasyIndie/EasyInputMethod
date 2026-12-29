import unittest

from cross_report import APPS, CASES, SOURCES, report


class CrossTests(unittest.TestCase):
    def setUp(self):
        orders = [list(SOURCES),list(SOURCES)[::-1]]
        rows = []
        for n,order in enumerate(orders):
            for app in (APPS if n==0 else APPS[::-1]):
                for product in order:
                    for label,_,target in CASES:
                        rows.append([n,app,product,label,target])
        self.study = dict(status="COMPLETE", restored=True, baseline=dict(boot="same"),
                          orders=orders, cases=[list(c) for c in CASES], rows=rows)

    def test_exact(self):
        self.study["rows"][1][-1] += " "
        result = report(self.study)
        self.assertEqual(result["results"]["lampyris"][APPS[0]],dict(tested=10,passed=9))
        self.assertEqual(len(result["errors"]),1)

    def test_blocked(self):
        self.study["rows"][0][-1] = "g f d "
        del self.study["rows"][1:len(CASES)]
        result = report(self.study)
        self.assertEqual(result["results"]["lampyris"][APPS[0]],dict(tested=5,passed=5,blocked=1))

    def test_incomplete(self):
        self.study["rows"].pop()
        with self.assertRaises(ValueError):
            report(self.study)

    def test_fixed(self):
        self.study.update(fixed=True, orders=[["lampyris"]],
                          rows=[r for r in self.study["rows"] if r[0]==0 and r[2]=="lampyris"])
        self.assertEqual(report(self.study)["results"]["lampyris"]["text"]["passed"],5)

    def test_restore(self):
        self.study["restored"] = False
        with self.assertRaises(ValueError):
            report(self.study)
