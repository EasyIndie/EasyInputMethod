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
class CandidatePresentationTests(unittest.TestCase):
    def test_key_dispatch_preserves_focus_until_feed(self):
        for file, state, count in [
            ("Sources/InputController.swift", "candidateSelection", 1),
            ("Sources/InHostTextInput.swift", "selection", 2),
            ("Preview/main.swift", "candidateSelection", 1),
        ]:
            with self.subTest(file=file):
                source = (ROOT / "platforms/macos" / file).read_text()
                self.assertEqual(source.count(f"{state}.feed("), count)
                self.assertNotIn("session.setHighlight(", source)

    def test_release_layout_logging_is_compiled_out(self):
        sources = ROOT / "platforms/macos/Sources"
        controller = (sources / "InputController.swift").read_text()
        self.assertNotIn("hudDiag", controller)
        self.assertNotIn("LAMPYRIS_LAYOUT_DIAGNOSTICS", (ROOT / "platforms/macos/build.sh").read_text())
        fields = (sources / "Config.swift").read_text().split("enum ImeDiag {", 1)[1].split("static func log", 1)[0]
        self.assertNotRegex(fields, r"\b(?!Bool\b|NSRect\b)[A-Z]\w*")
        for name in ["InputController.swift", "CandidateWindow.swift"]:
            for line in (sources / name).read_text().splitlines():
                if "ImeDiag.log(" in line:
                    self.assertIn("ImeDiag.log(.", line)

    def test_native_view_and_real_ffi_paging(self):
        with tempfile.TemporaryDirectory(prefix="lampyris-candidate-ui-") as folder:
            temporary = Path(folder)
            output = output_directory(ROOT / "platforms/macos/build/mvp-ui01-review")
            output.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / "platforms/macos/tests/candidate-presentation.swift", temporary / "main.swift")
            environment = {**os.environ, "CARGO_NET_OFFLINE": "true",
                           "CLANG_MODULE_CACHE_PATH": (os.environ.get('LAMPYRIS_SWIFT_MODULE_CACHE') or str(temporary / 'module-cache'))}
            compile_command = ["swiftc", "-warnings-as-errors", "-I", str(ROOT / "crates/ime-ffi/include"),
                  str(temporary / "main.swift"),
                  str(ROOT / "platforms/macos/tests/LocalAcceptanceEvidence.swift"),
                  *[str(ROOT / ("modules/keymap/Sources" if name.startswith("Keyboard") or name.startswith("KeymapPanel") or name == "KeyRootLayout.swift" else "platforms/macos/Sources") / name) for name in
                    ["ImeSession.swift", "Config.swift", "CandidateWindow.swift", "InHostTextInput.swift", "WindowPlacement.swift", "CaretPlacement.swift", "LearningHints.swift", "Practice.swift", "PracticeWindow.swift", "PassageBank.swift", "PassageWindow.swift", "PracticeAnswerView.swift", "PracticeExplanationView.swift", "RootNotes.swift", *KEYMAP_SOURCES, "StateHUD.swift"]],
                  str(ROOT / "target/release/libime_ffi.a"), "-framework", "AppKit"]
            commands = [
                (["cargo", "build", "--release", "-p", "ime-ffi"], 180),
                ([*compile_command, "-o", str(temporary / "probe")], 300),
                ([str(temporary / "probe"), str(temporary), str(output), str(ROOT / "data/generated")], 120),
            ]
            for command, timeout in commands:
                if command[0] == str(temporary / "probe"):
                    record_probe(temporary / "probe")
                result = subprocess.run(command, cwd=ROOT, env=environment,
                                        capture_output=True, text=True, timeout=timeout)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertNotIn("Unable to simultaneously satisfy constraints", result.stderr)
            self.assertIn("PASS candidate-presentation", result.stdout)

            # Only the dedicated build may emit layout events, and only on opt-in.
            probe = temporary / "probe"
            self.assertNotIn(b"LAMPYRIS_HUD_DIAG", probe.read_bytes())

            def check_log(binary, flag, expected):
                self.assertNotIn(b"lampyris-hud-diag.log", binary.read_bytes())
                private = temporary / (binary.name + "-" + flag)
                private.mkdir()
                result = subprocess.run([binary, "--layout-only", private],
                                        env={**environment, "LAMPYRIS_HUD_DIAG": flag},
                                        capture_output=True, text=True, timeout=10, check=True)
                self.assertEqual(result.stdout, "")
                self.assertEqual(result.stderr, expected)

            check_log(probe, "1", "")
            diagnostic = temporary / "layout-probe"
            subprocess.run([*compile_command, "-D", "LAMPYRIS_LAYOUT_DIAGNOSTICS",
                            "-o", diagnostic], cwd=ROOT, env=environment, timeout=300, check=True)
            check_log(diagnostic, "0", "")
            check_log(diagnostic, "1", "[hud] inlineStatus\n[hud] hidden\n")


if __name__ == "__main__":
    unittest.main()
