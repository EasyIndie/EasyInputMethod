from unittest import TestCase
from unittest.mock import patch
import os

from batch import resource, resource_tasks
from resources import summarize


class ResourceTests(TestCase):
    def test_account_scope(self):
        with patch("batch.command", return_value="") as command:
            self.assertIsNone(resource("apple"))
            command.assert_called_once_with("ps", "-U", str(os.getuid()), "-o", "pid=,comm=")

    def test_trace(self):
        samples = [(i/2, 20+i, 60+i/100) for i in range(12)]
        self.assertEqual(summarize(samples), dict(median=25.5, peak=31, seconds=5.5, cpu_ms=110))
        with self.assertRaises(ValueError):
            summarize(samples[:2]+samples[4:])
        with self.assertRaises(ValueError):
            summarize(samples+[(6,20,0)])

    def test_workload(self):
        _, keys, target = resource_tasks()[1]
        self.assertEqual((len(keys), len(target)), (50,25))


class LanguageTests(TestCase):
    def test_exact_language_probe(self):
        from batch import latin_warm, SOURCES
        sample = dict(text="g f d ", keys_seen=6, current_source=SOURCES["glimmer"], marked_at_end=False)
        self.assertTrue(latin_warm(sample))
        for key, value in (("text","g f d"),("keys_seen",5),("marked_at_end",True),
                           ("current_source",SOURCES["apple"])):
            self.assertFalse(latin_warm(dict(sample,**{key:value})))
