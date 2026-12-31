"""Native offscreen candidate UI contracts, never showing a window."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

from local_acceptance_support import output_directory, record_probe

ROOT = Path(__file__).resolve().parents[3]
KEYMAP_SOURCES = ["KeyboardMapView.swift", "KeymapPanelView.swift", "KeyRootLayout.swift"]


@unittest.skipUnless(sys.platform == "darwin", "requires AppKit")
class WubiLearningTests(unittest.TestCase):
    def test_real_ffi_teaching_model(self):
        with tempfile.TemporaryDirectory(prefix="lampyris-learning-ui-") as folder:
            temporary = Path(folder)
            output = output_directory(ROOT / "platforms/macos/build/mvp-full-ui-review")
            output.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / "platforms/macos/tests/wubi-learning.swift", temporary / "main.swift")
            # 学习区结构化提示（ADR-311）：放到可执行文件同级的 Resources，走 B0 路径；
            # 同时保留"资源缺失 → D14 兜底"的用例（后续单独跑）。
            resources = temporary / "Resources"
            resources.mkdir()
            shutil.copyfile(ROOT / "data/generated/B0-runtime.tsv", resources / "B0-runtime.tsv")
            # 键位字根分布（modules/keymap 生成物）：与 bundle 内同名资源一致
            shutil.copyfile(ROOT / "modules/keymap/data/key-roots-wubi86.tsv",
                            resources / "key-roots-wubi86.tsv")
            # 词组题库（ADR-334）读随包码表
            shutil.copyfile(ROOT / "data/generated/wubi86-core.tsv", resources / "wubi86-core.tsv")
            shutil.copyfile(ROOT / "data/lessons/first-lesson-v1.tsv", resources / "first-lesson-v1.tsv")
            shutil.copyfile(ROOT / "data/lessons/course-v1.tsv", resources / "course-v1.tsv")
            shutil.copyfile(ROOT / "data/generated/pinyin-chars.tsv", resources / "pinyin-chars.tsv")
            shutil.copyfile(ROOT / "data/generated/pinyin-core.tsv", resources / "pinyin-core.tsv")
            # 三级简码题库（ADR-345/361）读随包权威表
            shutil.copyfile(ROOT / "data/sources/wubi86-level3-codes.tsv",
                            resources / "wubi86-level3-codes.tsv")
            environment = {**os.environ, "CARGO_NET_OFFLINE": "true",
                           "CLANG_MODULE_CACHE_PATH": (os.environ.get('LAMPYRIS_SWIFT_MODULE_CACHE') or str(temporary / 'module-cache'))}
            commands = [
                (["cargo", "build", "--release", "-p", "ime-ffi"], 60),
                (["swiftc", "-warnings-as-errors", "-I", str(ROOT / "crates/ime-ffi/include"),
                  str(temporary / "main.swift"),
                  str(ROOT / "platforms/macos/tests/LocalAcceptanceEvidence.swift"),
                  *[str(ROOT / ("modules/keymap/Sources" if name.startswith("Keyboard") or name.startswith("KeymapPanel") or name == "KeyRootLayout.swift" else "platforms/macos/Sources") / name) for name in
                    ["ImeSession.swift", "Config.swift", "CandidateWindow.swift", "InHostTextInput.swift", "WindowPlacement.swift", "CaretPlacement.swift",
                     "LearningHints.swift", "Practice.swift", "PracticeWindow.swift", "PassageBank.swift", "PassageWindow.swift", "PracticeAnswerView.swift", "PracticeExplanationView.swift", "RootNotes.swift", *KEYMAP_SOURCES]],
                  str(ROOT / "target/release/libime_ffi.a"), "-framework", "AppKit",
                  "-o", str(temporary / "probe")], 90),
                ([str(temporary / "probe"), str(temporary), str(output)], 180),
            ]
            for command, timeout in commands:
                if command[0] == str(temporary / "probe"):
                    record_probe(temporary / "probe")
                result = subprocess.run(command, cwd=ROOT, env=environment,
                                        capture_output=True, text=True, timeout=timeout)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertNotIn("Unable to simultaneously satisfy constraints", result.stderr)
            self.assertIn("PASS wubi-learning", result.stdout)


    def test_m2_course_generator(self):
        """课程生成器可复现、覆盖齐全、留出样本不进入 L3–L5 例题。"""
        import importlib.util
        spec = importlib.util.spec_from_file_location("m2_course", ROOT / "tools/build-m2-course.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        text, count, gaps = module.build_rows()
        self.assertEqual((ROOT / "data/lessons/course-v1.tsv").read_text(encoding="utf-8"), text)
        self.assertGreater(count, 200)
        self.assertGreaterEqual(gaps, 1)
        rows = [line.split("\t") for line in text.splitlines() if line and not line.startswith("#")]
        held = module.load_holdout()
        self.assertEqual({r[0] for r in rows if r[0] in {"L1", "L2", "L3", "L4", "L5", "L6", "L7"}},
                         {"L1", "L2", "L3", "L4", "L5", "L6", "L7"})
        # L6/L7 预排目标与 D28 盲测词/句分开，生产代码不引用盲测编号。
        self.assertTrue(any(r[0] == "L6" and r[4] == "学习" for r in rows))
        self.assertTrue(any(r[0] == "L6" and r[4] == "计算机" for r in rows))
        self.assertTrue(any(r[0] == "L7" and "明天" in r[4] for r in rows))
        production = (ROOT / "platforms/macos/Sources/Practice.swift").read_text(encoding="utf-8")
        self.assertNotIn("transfer-samples", production)
        self.assertNotIn("m1-holdout", production)
        # 每个非定位组：示范与换例不同，且组内目标数 <=5。
        groups = {}
        for r in rows:
            groups.setdefault((r[0], r[1]), []).append(r)
        for (unit, gid), members in groups.items():
            self.assertLessEqual(len({m[4] for m in members}), 5, gid)
            if unit.startswith("L"):
                steps = {m[2] for m in members}
                if "demo" in steps:
                    self.assertIn("quiz", steps, gid)
                    demo = [m[4] for m in members if m[2] == "demo"]
                    quiz = [m[4] for m in members if m[2] == "quiz"]
                    self.assertTrue(set(demo).isdisjoint(quiz), gid)
        # 必需枚举覆盖。
        self.assertEqual(len({r[4] for r in rows if r[1].startswith("l1-key-") and r[2] == "demo"}), 25)
        self.assertEqual(len({r[4] for r in rows if r[1].startswith("l2-short1-") and r[2] == "demo"}), 25)
        self.assertEqual(len({r[1] for r in rows if r[1].startswith("l4-rec-")}), 15)
        self.assertEqual(len({r[4] for r in rows if r[1].startswith("l5-keyname-") and r[2] == "demo"}), 25)
        # 留出排除：L3–L5 的例题不引用 D28 迁移样本中的目标字。
        for r in rows:
            if r[0] in {"L3", "L4", "L5"}:
                self.assertNotIn(r[4], held, f"{r[0]} {r[1]} {r[4]}")
        # 缺口明示，不静默造题。
        self.assertTrue(any("multi-roots" in line for line in text.splitlines() if line.startswith("# gap ")))

if __name__ == "__main__":
    unittest.main()
