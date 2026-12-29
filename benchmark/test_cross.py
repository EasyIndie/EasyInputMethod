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

    def test_reject_missing_language_restore(self):
        self.study.update(language_check=True,languages=[
            dict(round=i,app=k,initial="g f d ",final="g f d ")
            for i in range(2) for k in (APPS if not i else APPS[::-1])])
        self.assertFalse(report(self.study)["errors"])
        del self.study["languages"][0]["final"]
        with self.assertRaises(ValueError):
            report(self.study)

    def test_source_trail(self):
        trails = [[n,a,p,[SOURCES[p]]] for n,a,p,label,_ in self.study["rows"] if label=="warm"]
        self.study.update(selector="system",trails=trails)
        self.assertFalse(report(self.study)["errors"])
        trails[-1][-1]=["wrong"]
        with self.assertRaises(ValueError):
            report(self.study)

    def test_cycle(self):
        from types import SimpleNamespace
        from unittest.mock import patch
        from cross import cycle
        import os
        console = SimpleNamespace(st_uid=os.getuid())
        with patch("cross.os.stat", return_value=console):
            state = iter(["a","b","c"])
            self.assertEqual(cycle("c",lambda:next(state),lambda:None),["a","b","c"])
            with self.assertRaises(RuntimeError):
                cycle("c",lambda:"a",lambda:None)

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


    def test_extended_apps(self):
        from cross_report import EXTENDED_APPS
        rows = [[n, app, p, label, target] for n,order in enumerate(self.study["orders"])
                for app in (EXTENDED_APPS if n==0 else EXTENDED_APPS[::-1]) for p in order
                for label,_,target in CASES]
        study = dict(status="COMPLETE", restored=True, baseline=dict(boot="same"),
                     orders=self.study["orders"], cases=self.study["cases"], rows=rows,
                     apps=EXTENDED_APPS)
        result = report(study)
        self.assertEqual(set(result["results"]["lampyris"]), set(EXTENDED_APPS))
        self.assertEqual(result["results"]["lampyris"]["code"], dict(tested=10,passed=10))
        study["apps"] = ["code"]
        with self.assertRaises(ValueError):
            report(study)


    def test_external_preloaded(self):
        from cross_report import EXTENDED_APPS
        orders = self.study["orders"]
        def app_order(n): return EXTENDED_APPS if n==0 else EXTENDED_APPS[::-1]
        rows = [[n, app, p, label, target] for n,order in enumerate(orders)
                for app in app_order(n) for p in order for label,_,target in CASES]
        trails = [[n, app, p, [SOURCES[p]]] for n,order in enumerate(orders)
                  for app in app_order(n) if app!="code" for p in order]
        preloaded = [[n, "code", p, SOURCES[p]] for n,order in enumerate(orders)
                     for app in app_order(n) if app=="code" for p in order]
        languages = [dict(round=n, app=app, initial="g f d ", final="g f d ")
                     for n in range(2) for app in app_order(n)]
        study = dict(status="COMPLETE", restored=True, baseline=dict(boot="same"),
                     orders=orders, cases=self.study["cases"], rows=rows, apps=EXTENDED_APPS,
                     selector="system", external_apps=["code"], trails=trails,
                     preloaded=preloaded, language_check=True, languages=languages)
        result = report(study)
        self.assertEqual(result["results"]["lampyris"]["code"], dict(tested=10,passed=10))
        study["preloaded"][0][3] = "wrong"
        with self.assertRaises(ValueError):
            report(study)


class LanguageCheckTests(unittest.TestCase):
    def test_restore_on_exception(self):
        from unittest.mock import patch
        from cross import language_check
        study = dict(language_check=True,languages=[])
        sent = []
        values = iter(["","g f d ",""]*2)
        with patch("cross.CONFIG") as config, patch("cross.time.sleep"):
            config.read_bytes.return_value = b'mode_switch = "shift"'
            with self.assertRaisesRegex(RuntimeError,"stop"):
                with language_check(study,0,"text","glimmer",sent.append,lambda:next(values)):
                    raise RuntimeError("stop")
        self.assertEqual(sent.count("shiftc"),2)
        self.assertEqual(study["languages"][0]["final"],"g f d ")
