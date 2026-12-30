import copy
import json
from unittest import TestCase

from transfer import (
    ALLOCATION_ORDERS, ITEM_LIMITS_SECONDS, evaluate, synthetic_fixture, validate,
)


def record(pair, arm, time, bucket="context", allocated=2, success=1,
           stratum="novice", first=None, status="ok", timeouts=0, duration_s=20.0):
    return {
        "pair": pair, "stratum": stratum, "arm": arm, "train": arm,
        "first": first if first is not None else arm, "time": time,
        "bucket": bucket, "allocated": allocated, "success": success,
        "timeouts": timeouts, "duration_s": duration_s, "status": status,
    }


    def test_synthetic_pilot_rehearsal(self):
        from pilot_rehearsal import rehearse
        report = rehearse()
        novice = report["strata"]["novice"]
        self.assertEqual(novice["net_change_pp"], 50.0)
        self.assertIsNone(report["strata"]["experienced"]["net_change_pp"])
        self.assertEqual(report["strata"]["experienced"]["excluded"].get("missing_T2"), 1)
        self.assertEqual(report["strata"]["experienced"]["excluded"].get("exit"), 1)


class TransferTests(TestCase):
    def test_allocation_orders_are_fixed(self):
        self.assertEqual(len(ALLOCATION_ORDERS), 4)
        self.assertEqual(ITEM_LIMITS_SECONDS, {"char": 30, "word": 45, "phrase": 90})

    def test_synthetic_zero_net_change(self):
        report = evaluate(synthetic_fixture())
        novice = report["strata"]["novice"]
        self.assertEqual(novice["sample_count"], 2)
        self.assertEqual(novice["pairable"], {"A": 1, "B": 1})
        self.assertEqual(novice["change"]["A"]["median"], 50.0)
        self.assertEqual(novice["change"]["B"]["median"], 50.0)
        self.assertEqual(novice["net_change_pp"], 0.0)
        self.assertIsNone(novice["net_reason"])
        self.assertEqual(novice["totals"]["A"]["T0_success"], 1)
        self.assertEqual(novice["totals"]["A"]["T2_allocated"], 2)

    def test_positive_net_change(self):
        rows = [
            record(1, "A", "T0", success=1), record(1, "A", "T2", success=2),
            record(2, "B", "T0", success=1), record(2, "B", "T2", success=1),
        ]
        self.assertEqual(evaluate(rows)["strata"]["novice"]["net_change_pp"], 50.0)

    def test_negative_net_change(self):
        rows = [
            record(1, "A", "T0", success=1), record(1, "A", "T2", success=1),
            record(2, "B", "T0", success=1), record(2, "B", "T2", success=2),
        ]
        self.assertEqual(evaluate(rows)["strata"]["novice"]["net_change_pp"], -50.0)

    def test_people_and_items_are_distinct(self):
        # One person answers 2 of 2, another 0 of 2: median change uses both.
        rows = [
            record(1, "A", "T0", allocated=2, success=1),
            record(1, "A", "T2", allocated=2, success=2),
            record(2, "A", "T0", allocated=2, success=1),
            record(2, "A", "T2", allocated=2, success=1),
        ]
        report = evaluate(rows)["strata"]["novice"]
        self.assertEqual(report["sample_count"], 2)
        self.assertEqual(report["pairable"]["A"], 2)
        self.assertEqual(report["change"]["A"]["median"], 25.0)
        self.assertEqual(report["change"]["A"]["min"], 0.0)
        self.assertEqual(report["change"]["A"]["max"], 50.0)

    def test_empty_denominator_is_not_zero(self):
        rows = [
            record(1, "A", "T0", allocated=0, success=0, duration_s=0),
            record(1, "A", "T2", allocated=2, success=2),
        ]
        report = evaluate(rows)["strata"]["novice"]
        self.assertEqual(report["excluded"], {"empty_denominator_T0": 1})
        self.assertEqual(report["change"]["A"]["median"], None)
        self.assertIsNone(report["net_change_pp"])

    def test_missing_t2_differs_from_zero_items(self):
        missing = [record(1, "A", "T0", success=1)]
        zero = [record(1, "A", "T0", success=1),
                record(1, "A", "T2", allocated=0, success=0, duration_s=0)]
        self.assertEqual(evaluate(missing)["strata"]["novice"]["excluded"],
                         {"missing_T2": 1})
        self.assertEqual(evaluate(zero)["strata"]["novice"]["excluded"],
                         {"empty_denominator_T2": 1})

    def test_duplicate_primary_key_rejected(self):
        rows = [record(1, "A", "T0"), record(1, "A", "T0", success=2)]
        with self.assertRaises(ValueError):
            validate(rows)

    def test_success_out_of_range_rejected(self):
        for allocated, success in ((0, 1), (2, 3), (-1, 0), (2, -1)):
            with self.assertRaises(ValueError):
                validate([record(1, "A", "T0", allocated=allocated,
                                 success=success, duration_s=0)])

    def test_timeout_count_cannot_exceed_failures(self):
        with self.assertRaises(ValueError):
            validate([record(1, "A", "T0", allocated=2, success=1, timeouts=2)])
        row = record(1, "A", "T0", allocated=2, success=1, timeouts=1, duration_s=90)
        self.assertEqual(validate([row])[0]["timeouts"], 1)

    def test_timeout_duration_capped(self):
        with self.assertRaises(ValueError):
            validate([record(1, "A", "T0", allocated=1, success=0, timeouts=1,
                             duration_s=91)])
        with self.assertRaises(ValueError):
            validate([record(1, "A", "T0", duration_s=-1)])

    def test_exit_and_lost_are_not_zero(self):
        for status, reason in (("exit", "exit"), ("lost", "lost"),
                               ("invalid", "invalid")):
            rows = [
                record(1, "A", "T0", status=status, allocated=0, success=0,
                       duration_s=0),
                record(1, "A", "T2", success=2),
            ]
            report = evaluate(rows)["strata"]["novice"]
            self.assertEqual(report["excluded"], {reason: 1})
            self.assertEqual(report["change"]["A"]["median"], None)

    def test_inconsistent_assignment_rejected(self):
        rows = [record(1, "A", "T0"), record(1, "A", "T2")]
        rows[1]["first"] = "B"
        with self.assertRaises(ValueError):
            validate(rows)
        rows = [record(1, "A", "T0"), record(1, "A", "T2")]
        rows[1]["stratum"] = "experienced"
        with self.assertRaises(ValueError):
            validate(rows)

    def test_unknown_source_rejected(self):
        for field, value in (("stratum", "unknown"), ("bucket", "text"),
                             ("time", "T9"), ("arm", "C"), ("status", "done")):
            row = record(1, "A", "T0")
            row[field] = value
            with self.assertRaises(ValueError):
                validate([row])

    def test_unpaired_arm_does_not_compute_net(self):
        rows = [record(1, "A", "T0", success=1),
                record(1, "A", "T2", success=2)]
        report = evaluate(rows)["strata"]["novice"]
        self.assertIsNone(report["net_change_pp"])
        self.assertEqual(report["net_reason"], "no_control_arm")

    def test_no_data_is_null_and_no_pair_ids(self):
        report = evaluate([])
        self.assertIsNone(report["strata"]["novice"]["net_change_pp"])
        self.assertEqual(report["strata"]["novice"]["excluded"], {})
        self.assertEqual(report["strata"]["novice"]["net_reason"], "no_data")
        rows = copy.deepcopy(synthetic_fixture())
        rows[0]["pair"] = 987654
        rows[1]["pair"] = 987654
        text = json.dumps(evaluate(rows), ensure_ascii=False)
        self.assertNotIn("987654", text)
        self.assertNotIn('"pair"', text)

    def test_strata_reported_separately(self):
        rows = [
            record(1, "A", "T0", success=1), record(1, "A", "T2", success=2),
            record(2, "B", "T0", success=1), record(2, "B", "T2", success=1),
            record(3, "A", "T0", stratum="experienced", success=0),
            record(3, "A", "T2", stratum="experienced", success=1),
            record(4, "B", "T0", stratum="experienced", success=0),
            record(4, "B", "T2", stratum="experienced", success=0),
        ]
        report = evaluate(rows)
        self.assertEqual(report["strata"]["novice"]["net_change_pp"], 50.0)
        self.assertEqual(report["strata"]["experienced"]["net_change_pp"], 50.0)
