"""Offline regression cases for ordered speech segments."""
import unittest

import numpy as np

from check import RATE, score
from segments import boundaries, compare


class SegmentTests(unittest.TestCase):
    def setUp(self):
        rng = np.random.default_rng(42)
        self.a, self.b, self.c = rng.choice([-0.2, 0.2], (3, RATE // 5))
        self.gap = np.zeros(RATE // 10)
        self.ref = np.r_[self.a, self.gap, self.b, self.gap, self.c]

    def test_pause_jitter(self):
        moved = np.r_[self.a, self.gap, np.zeros(960), self.b, self.gap, self.c]
        self.assertLess(score(self.ref, moved), 0.95)
        self.assertTrue(compare("停顿", self.ref, moved))

    def test_faults(self):
        a, b, c, gap = self.a, self.b, self.c, self.gap
        for name, sample in {
            "漏段": np.r_[a, gap, c],
            "错音": np.r_[a, gap, a, gap, c],
            "重复": np.r_[self.ref, gap, c],
            "截断": self.ref[:-RATE//10],
            "乱序": np.r_[b, gap, a, gap, c],
            "静音": np.zeros_like(self.ref),
            "过长停顿": np.r_[a, gap, gap, gap, b, gap, c],
        }.items():
            with self.subTest(name=name):
                self.assertFalse(compare(name, self.ref, sample))

    def test_first_pause_and_faults(self):
        a, b = self.a, self.b
        gap = np.zeros(RATE // 100)
        ref = np.r_[a, gap, b]
        moved = np.r_[a, gap, gap, b]
        self.assertLess(score(ref, moved), 0.95)
        self.assertTrue(compare("首段停顿", ref, moved))
        for bad in (np.r_[a, gap, a], np.r_[b, gap, a], moved[4800:],
                    np.r_[a, gap, gap, b, gap, self.c[:480]]):
            self.assertFalse(compare("首段异常", ref, bad))
        self.assertFalse(compare("后段异常", np.r_[ref, self.gap, ref],
                                 np.r_[ref, self.gap, moved]))

    def test_cutoff(self):
        n = RATE * 45 // 1000
        self.assertEqual(len(boundaries(np.r_[1, np.zeros(n-1), 1])), 1)
        self.assertEqual(len(boundaries(np.r_[1, np.zeros(n), 1])), 2)
        self.assertFalse(compare("无声", np.zeros(10), np.zeros(10)))


if __name__ == "__main__":
    unittest.main()
