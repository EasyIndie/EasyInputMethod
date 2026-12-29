import json
import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from compare import compare
from live import scenarios, validate
from suite import bundle, cases, package, quality, quantile, sha


class BenchmarkTests(unittest.TestCase):
    def test_bundle_version_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)/"Contents"
            (root/"MacOS").mkdir(parents=True)
            (root/"MacOS/test").write_bytes(b"123")
            (root/"link").symlink_to(root/"MacOS/test")
            plist = plistlib.dumps(dict(CFBundleIdentifier="test", CFBundleVersion="1.1.2",
                                        CFBundleExecutable="test"))
            (root/"Info.plist").write_bytes(plist)
            result = bundle(Path(tmp))
            self.assertEqual(result["version"], "1.1.2")
            self.assertEqual(result["bytes"], len(plist)+3)

    def test_paired_tasks(self):
        tasks = list(cases())
        self.assertEqual(len(tasks), 17176)
        scores = quality([(task, 1, 0) for task in tasks])
        self.assertEqual(scores["groups"]["full/wubi"]["n"], 3755)
        self.assertEqual(scores["groups"]["word2/mixed"]["n"], 25)
        self.assertEqual(scores["groups"]["frequent/pinyin"]["n"], 1000)
        self.assertEqual(scores["displaced"], 0)

    def test_pages_and_pairing(self):
        a = ("full", "wubi", "fug", "垃", "full")
        b = ("full", "mixed", "fug", "垃", "full")
        scores = quality([(a, 1, 1), (b, 9, 0)])
        self.assertEqual(scores["groups"]["full/wubi"]["estimated_kspc"], 3)
        row = scores["groups"]["full/mixed"]
        self.assertEqual((row["top7"], row["reachable"], row["mrr7"]), (0, 1, 0))
        self.assertIsNone(row["estimated_kspc"])
        self.assertEqual(scores["pairs"]["full"]["lost7"], 1)
        self.assertEqual(scores["displaced"], 1)
        for records in ([(a, 1, 0)], [(a, 1, 0), (a, 2, 0), (b, 3, 0)]):
            with self.assertRaises(ValueError):
                quality(records)

    def test_quantile_and_callbacks(self):
        self.assertEqual(quantile(range(1, 101), .95), 95)
        self.assertEqual(len(scenarios("mixed")), 7)
        self.assertEqual(len(scenarios("wubi")), 5)
        sample = dict(current_source="test", keys_seen=2, text="你",
                      events=[dict(key="w", ms=11), dict(key="q", ms=2)])
        self.assertEqual(validate(sample, "test", "wq"), [11, 2])
        for changes in (dict(current_source="abc"), dict(keys_seen=1), dict(events=[]),
                        dict(events=sample["events"][::-1]), dict(events=[dict(key="w", ms=float("nan")), sample["events"][1]])):
            with self.assertRaises(ValueError):
                validate({**sample, **changes}, "test", "wq")

    @patch("suite.command")
    def test_package_identity(self, read):
        profile = dict(release="owner/name", version="v1", file="x.pkg")
        read.return_value = json.dumps(dict(tag_name="v1", assets=[
            dict(name="x.pkg", size=1024, browser_download_url="https://example.org/x.pkg")]))
        self.assertEqual(package(profile)["bytes"], 1024)
        with self.assertRaises(ValueError):
            package({**profile, "version":"v2"})
        read.return_value = "HTTP/2 200\ncontent-type: text/html\ncontent-length: 42"
        with self.assertRaises(ValueError):
            package(dict(url="https://example.org/err"))

    def test_comparison_refuses_changed_tasks(self):
        with tempfile.TemporaryDirectory() as tmp:
            a, b = Path(tmp)/"a", Path(tmp)/"b"
            for path in (a,b):
                path.mkdir()
                (path/"tasks.tsv").write_text("one\n")
                (path/"round-0.tsv").write_text("0\n1\t0\t500\n")
                (path/"summary.json").write_text(json.dumps(dict(schema=1,
                    tasks_sha256=sha(path/"tasks.tsv"), arch=path.name)))
            self.assertEqual(compare(a,b)["changed"], 0)
            (b/"round-0.tsv").write_text("0\n2\t0\t500\n")
            self.assertEqual(compare(a,b)["changed"], 1)
            (b/"tasks.tsv").write_text("other\n")
            with self.assertRaises(ValueError):
                compare(a,b)
