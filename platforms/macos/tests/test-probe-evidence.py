"""Static artifact checks and offline performance evidence, without any GUI events."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
PROBE = ROOT / "tools/macos-probe"


class ProbeEvidence(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)

    def test_artifacts_follow_target_link_and_exclude_build_tools(self):
        # Use real Cargo metadata. Only nm is simulated.
        target = self.out / "cache"
        link = self.out / "target"
        link.symlink_to(target)
        (target / "debug/build").mkdir(parents=True)
        (target / "debug/build/build-script").write_text(" U _socket")
        nm = self.out / "nm"
        nm.write_text('#!/bin/sh\ncat "$2"\n')
        nm.chmod(0o700)
        env = dict(os.environ, PATH=f"{self.out}:{os.environ['PATH']}", CARGO_TARGET_DIR=str(link))

        def scan(code, message):
            result = subprocess.run(["./scripts/verify-no-network.sh", "--require-artifacts"],
                                    env=env, cwd=ROOT, text=True, capture_output=True)
            self.assertEqual(result.returncode, code, result.stdout + result.stderr)
            self.assertIn(message, result.stdout + result.stderr)

        scan(1, "未找到")
        binary = target / "debug/ime-cli"
        binary.write_text(" U _free")
        scan(0, "已检查 1 个")
        binary.write_text(" U _socket")
        scan(1, "网络符号")
        nm.write_text("#!/bin/sh\nexit 1\n")
        scan(1, "无法读取符号表")

    def test_performance_requires_complete_evidence(self):
        for name, text in {"steady-rss-kb": "10240", "footprint-samples-mb": "30M",
                           "net.csv": "1,0", "host-uptime-s": "15"}.items():
            (self.out / name).write_text(text)
        source = "cn.jokerhub.inputmethod.Lampyris.default"
        good = dict(current_source=source, keys_seen=3, has_non_ascii=True,
                    events=[{"ms": 55}, {"ms": 3}, {"ms": 7}])
        (self.out / "round-zh-0.json").write_text(json.dumps(good))
        second = self.out / "round-paging-0.json"

        def check(code):
            result = subprocess.run([sys.executable, PROBE / "perf-summary.py", self.out,
                                     "16", "30", "44", "10240", "8", "900", source, "2"],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, code, result.stdout + result.stderr)
            report = json.loads(result.stdout)
            self.assertEqual(report["result"], {0: "PASS", 1: "FAIL", 78: "BLOCKED"}[code])
            return report

        check(78)
        second.write_text("BLOCKED")
        check(78)
        for change in (dict(current_source=source + ".other"), dict(events=[]),
                       dict(has_non_ascii=False), dict(events=[{"ms": 1}, {"ms": -1}])):
            second.write_text(json.dumps({**good, **change}))
            check(78)
        second.write_text(json.dumps(good))
        segment = check(0)["segments"]["paging"]
        self.assertEqual(segment["cold_first_key_ms"]["max"], 55)
        self.assertEqual((segment["p95_ms"], segment["p99_ms"], segment["max_ms"]), (7, 7, 7))
        (self.out / "net.csv").write_text("1,1")
        check(1)
        (self.out / "net.csv").unlink()
        check(78)


if __name__ == "__main__":
    unittest.main()
