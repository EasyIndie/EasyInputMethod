from unittest import TestCase
from unittest.mock import patch

from learning import query, trial


class LearningTests(TestCase):
    def test_invalid_response(self):
        for output in ("1", "1\n0\t0\t10", "1\n1\t1\t10"):
            with patch("learning.command", return_value=output), self.assertRaises(ValueError):
                query("config", [("khkh", "中路")])

    def test_restart_drift(self):
        initial = [1, 2, 1, 2, 3, 8]
        promoted = [1, 2, 1, 3, 2, 8]
        with patch("learning.query", side_effect=[initial, [3, 2, 2, 2, 2], promoted, initial]):
            with self.assertRaises(ValueError):
                trial("khkh", "踌躇")
