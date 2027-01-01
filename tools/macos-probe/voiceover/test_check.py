"""Offline checks for the local probe. No VoiceOver or screen access."""
import unittest
from unittest.mock import patch

import numpy as np

import check


class ProbeTest(unittest.TestCase):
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

    def test_compare(self):
        ref = np.random.default_rng(1).normal(size=check.RATE)
        self.assertTrue(check.check("gain", ref, ref * 0.6))
        for sample in (ref[::-1], ref[:24000], np.tile(ref, 2), np.zeros_like(ref)):
            self.assertFalse(check.check("fault", ref, sample))


if __name__ == "__main__":
    unittest.main()
