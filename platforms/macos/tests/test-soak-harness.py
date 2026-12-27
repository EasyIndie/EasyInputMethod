#!/usr/bin/env python3
"""久用探针的口径契约（报告 331 / ADR-389）。

久用验收最容易出的错不是产品，而是**探针把自己量进去**：
- `vmmap` 会 task_suspend 目标，被暂停期间的按键被记成 300–600 ms 的"卡顿"（实测 10/10 轮）；
- footprint 只有冷启动窗口内可比（ADR-385），窗口外的读数不能当门禁；
- 久用以前完全不看延迟，内存好看但手感可能已经坏了。

这三条都不该靠人记住，所以钉成测试。
"""
import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SOAK = ROOT / 'tools/macos-probe/soak-session.sh'
FOOTPRINT = ROOT / 'tools/macos-probe/footprint.swift'


class SoakHarnessTests(unittest.TestCase):
    def test_sampling_never_suspends_the_target(self):
        text = SOAK.read_text(encoding='utf-8')
        code = '\n'.join(line.split('#', 1)[0] for line in text.splitlines())
        self.assertNotIn('vmmap', code, '久用探针不得用 vmmap 采样：它会挂起宿主，把按键量成卡顿')
        self.assertIn('BIN/footprint', code, '久用探针必须用不挂起的 footprint 采样')
        self.assertTrue(FOOTPRINT.is_file(), '缺少 tools/macos-probe/footprint.swift')
        source = FOOTPRINT.read_text(encoding='utf-8')
        self.assertIn('proc_pid_rusage', source, 'footprint 必须走 proc_pid_rusage（不暂停进程）')
        self.assertIn('ri_phys_footprint', source)

    def test_footprint_gate_matches_the_project_limit(self):
        text = SOAK.read_text(encoding='utf-8')
        match = re.search(r'FOOTPRINT_HARD_MB="\$\{FOOTPRINT_HARD_MB:-(\d+)\}"', text)
        self.assertIsNotNone(match, '久用探针缺少 FOOTPRINT_HARD_MB 默认值')
        self.assertEqual(match.group(1), '44', '久用硬门应与 perf-session 一致（44 MiB，不加高）')


class SoakEvidenceTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = root = Path(folder.name)
        (root / "support").mkdir()
        learned = "# lampyris-user-dictionary v1\npinyin\tnihao\t你好\t3\n"
        (root / "learned.tsv").write_text(learned)
        (root / "support/user-dictionary.tsv").write_text(learned)
        self.inputs = [("wq nihao xuexi .", "你你好学习。"), ("nihao shijie .", "你好世界。")]
        (root / "rounds").write_text("".join(f"{k}\t09:00\t09:01\n" for k, _ in self.inputs))
        for i, (keys, text) in enumerate(self.inputs):
            self.write_round(i, keys, text)
        self.samples()

    def write_round(self, index, keys, text, ms=4, source="ime"):
        report = dict(text=text, current_source=source, has_non_ascii=True, keys_seen=len(keys),
                      events=[dict(key=k, ms=ms) for k in keys])
        (self.path / f"round-{index}.json").write_text(json.dumps(report))

    def samples(self, cold=43, late=45, connections=0, count=60):
        with (self.path / "samples").open("w") as f:
            for t in range(count):
                fp = (cold if t < 30 else late) if t % 5 == 0 else "-"
                print(t, 870 + t, connections, 10240, fp, file=f)

    def check(self, code):
        result = subprocess.run([sys.executable, SOAK.with_name("soak-summary.py"), self.path,
                                 "ime", "2", "60", "5", "44"], text=True, capture_output=True, timeout=5)
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        report = json.loads(result.stdout)
        self.assertEqual(report["result"], {0: "PASS", 1: "FAIL", 78: "BLOCKED"}[code])
        return report

    def test_real_time_window_and_whole_run_growth(self):
        report = self.check(0)
        self.assertEqual(report["footprint_window_samples"], 6)
        self.assertEqual(report["footprint_window_steady_mb"], 43)
        self.assertEqual(report["footprint_steady_mb"], 45)
        self.samples(45, 43)
        self.check(1)
        self.samples(32, 38)
        self.check(1)

    def test_all_rounds_need_the_source_text_and_every_key(self):
        keys, text = self.inputs[1]
        self.write_round(1, keys, text, source="other")
        self.check(78)
        self.write_round(1, keys, text[:-1])
        self.assertEqual(self.check(1)["mismatched_rounds"], [1])
        for bad in (keys[:-1], "x" + keys[1:]):
            self.write_round(1, bad, text)
            self.check(78)
        self.write_round(1, keys, text, ms=float("nan"))
        self.check(78)
        (self.path / "round-1.json").unlink()
        self.check(78)

    def test_missing_and_invalid_samples_never_count_as_zero_connections(self):
        self.samples(connections=1)
        self.check(1)
        self.samples(connections=-1)
        self.check(78)
        for count in (0, 10):
            self.samples(count=count)
            self.check(78)

    def test_unchanged_line_count_does_not_prove_persistence(self):
        self.assertEqual(self.check(0)["learned_delta"], 1)
        dictionary = self.path / "support/user-dictionary.tsv"
        dictionary.write_text(dictionary.read_text().replace("3\n", "1\n"))
        self.assertFalse(self.check(1)["dict_identical"])

    def test_latency_uses_measured_keys_at_40_ms_boundary(self):
        for ms, status in ((40, 0), (40.01, 1)):
            for i, (keys, text) in enumerate(self.inputs):
                self.write_round(i, keys, text, ms)
            self.assertEqual(self.check(status)["latency_p95_median_ms"], ms)

    def test_first_key_spike_is_visible_but_separate_from_continuous_typing(self):
        path = self.path / "round-0.json"
        report = json.loads(path.read_text())
        report["events"][0]["ms"] = 194.7
        path.write_text(json.dumps(report))
        summary = self.check(0)
        self.assertEqual(summary["first_key_max_ms"], 194.7)
        self.assertEqual(summary["steady_max_ms"], 4)


if __name__ == '__main__':
    unittest.main()
