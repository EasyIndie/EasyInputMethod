"""Offline checks for the local probe. No VoiceOver or screen access."""
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

import numpy as np

import check
import practice


class ProbeTest(unittest.TestCase):
    def test_guard_blocks_even_with_audio_ready(self):
        with tempfile.TemporaryDirectory() as path, patch.object(
                check.sys, "argv", ["probe", "0", path, str(os.getpid())]):
            check.check_environment()
            Path(path, "blocked").touch()
            with self.assertRaisesRegex(RuntimeError, "BLOCKED"):
                next(check.blocks(None, 1))

    def test_guard_changed_during_wait(self):
        with patch.object(check, "check_environment",
                          side_effect=[None, RuntimeError("BLOCKED")]), \
                patch.object(check.select, "select", return_value=([], [], [])):
            with self.assertRaisesRegex(RuntimeError, "BLOCKED"):
                next(check.blocks(None, 1))

    def test_interruption_never_requests_refocus(self):
        with tempfile.TemporaryDirectory() as path, patch.object(
                check.sys, "argv", ["probe", "0", path, str(os.getpid())]):
            ui = Mock()
            Path(path, "blocked").touch()
            with self.assertRaisesRegex(RuntimeError, "BLOCKED"):
                check.close_window(ui)
            self.assertFalse(Path(path, "return").exists())
            ui.terminate.assert_called_once()

    def test_boundaries(self):
        zero = np.zeros(check.FRAME)
        voice = np.ones(check.FRAME)
        frames = [zero] * 70 + [voice] + [zero] * 59 + [voice] + [zero] * 60
        with patch.object(check, "blocks", return_value=iter(frames)):
            audio = check.capture(None, "test")
        self.assertEqual(len(audio), 61 * check.FRAME)

    def test_no_onset_or_no_tail(self):
        for level in (0, 1):
            with patch.object(check, "blocks", return_value=[np.full(check.FRAME, level)] * 90):
                with self.assertRaises(RuntimeError):
                    check.capture(None, "test")

    def test_classification(self):
        zero = np.zeros(check.FRAME)
        for frames, reason in [([], "CAPTURE_GAP"), ([zero]*250, "NO_ONSET"),
                               ([zero]*70 + [zero+1]*100, "NO_END")]:
            with patch.object(check, "blocks", return_value=iter(frames)):
                with self.assertRaisesRegex(RuntimeError, reason):
                    check.capture(None, "quiz", practice=True)
        practice.validate_state("save", "OK 1")
        for state, reason in [("FAIL", "PRODUCT_UI"), ("OK 2", "PRODUCT_POST"),
                              ("OK 0", "PRODUCT_POST"), ("", "PROBE_EXIT"),
                              ("INACTIVE", "FOREGROUND")]:
            with self.assertRaisesRegex(RuntimeError, reason):
                practice.validate_state("save", state)

    def test_ready_requires_sound_then_full_quiet(self):
        zero = np.zeros(check.FRAME)
        for frames, reason in [([zero] * 150, "NO_ONSET"),
                               ([zero+1] + [zero]*124, "NO_END")]:
            with patch.object(check, "blocks", return_value=frames):
                with self.assertRaisesRegex(RuntimeError, reason):
                    check.capture(None, "ready-tone", readiness=True)
        with patch.object(check, "blocks", return_value=[zero+1] + [zero]*125):
            self.assertEqual(len(check.capture(None, "ready-tone", readiness=True)), check.FRAME)

    def test_ready_cannot_use_silence_before_focus(self):
        ui = Mock()
        zero = np.zeros(check.FRAME)
        with patch.object(practice, "blocks", return_value=[zero]*200), \
                patch.object(practice.select, "select", return_value=([], [], [])):
            with self.assertRaisesRegex(RuntimeError, "BLOCKED READY"):
                practice.wait_ready(None, ui)
        ui.stdin.write.assert_not_called()

    def test_ready_focus_loss(self):
        ui = Mock()
        ui.stdout.readline.side_effect = [b"READY", b"INACTIVE"]
        with patch.object(practice, "blocks", return_value=[np.zeros(check.FRAME)]*2), \
                patch.object(practice.select, "select", return_value=([ui.stdout], [], [])):
            with self.assertRaisesRegex(RuntimeError, "BLOCKED READY"):
                practice.wait_ready(None, ui)
        ui.stdin.write.assert_not_called()

    def test_practice_runs_each_path_once_without_comparison(self):
        sample = np.ones(10)
        def observe(pipe, failure):
            return [("step", sample)] * (8 if failure else 9)
        with patch.object(practice, "observe", side_effect=observe) as paths, \
                patch.object(practice, "check", side_effect=AssertionError):
            self.assertTrue(practice.run(None))
            self.assertEqual([call.args[1] for call in paths.call_args_list], [False, True])

    def test_incomplete_or_timeout_cannot_pass(self):
        with patch.object(practice, "observe", return_value=[]):
            with self.assertRaisesRegex(RuntimeError, "INCOMPLETE"):
                practice.run(None)
        with patch.object(practice, "observe", side_effect=RuntimeError("NO_END")):
            with self.assertRaisesRegex(RuntimeError, "NO_END"):
                practice.run(None)

    def test_comparison_is_opt_in(self):
        sample = np.ones(10)
        def observe(pipe, failure):
            return [("step", sample)] * (8 if failure else 9)
        with patch.object(practice, "observe", side_effect=observe) as paths, \
                patch.object(practice, "check", return_value=True), \
                patch("segments.compare", return_value=False) as compare:
            self.assertFalse(practice.run(None, diagnostic=True))
            self.assertEqual(paths.call_count, 4)
            self.assertEqual(compare.call_count, 17)

    def test_compare(self):
        ref = np.random.default_rng(1).normal(size=check.RATE)
        self.assertTrue(check.check("gain", ref, ref * 0.6))
        for sample in (ref[::-1], ref[:24000], np.tile(ref, 2), np.zeros_like(ref)):
            self.assertFalse(check.check("fault", ref, sample))


if __name__ == "__main__":
    unittest.main()
