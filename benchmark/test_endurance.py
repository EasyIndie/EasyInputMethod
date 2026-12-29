import unittest

from endurance_report import distribution, summarize_samples


class EnduranceTests(unittest.TestCase):
    def test_samples_delta_and_footprint(self):
        def sample(t, user, system, energy, footprint):
            return dict(t=t, rusage=dict(
                user_ns=user, system_ns=system, energy_nj=energy,
                idle_wakeups=int(t * 10), interrupt_wakeups=int(t * 2),
                disk_bytes_written=int(t * 100), footprint_bytes=int(footprint)))
        rows = [sample(i * .5, i * 1_000_000, i * 2_000_000, i * 5_000_000, 50 * 1048576 + i)
                for i in range(12)]
        result = summarize_samples(rows)
        self.assertEqual(result["duration_s"], 5.5)
        self.assertEqual(result["cpu_s"], 0.033)
        self.assertEqual(result["energy_j"], 0.055)
        self.assertEqual(result["disk_written_bytes"], 550)
        self.assertEqual(result["footprint_growth_mib"], round(11 / 1048576, 2))
        self.assertEqual(distribution([1, 2, 3])["p95"], 3)

    def test_reject_few_or_reversed(self):
        with self.assertRaises(ValueError):
            summarize_samples([])
        rows = [dict(t=0, rusage=dict(user_ns=1, system_ns=1, energy_nj=1, idle_wakeups=1,
                                      interrupt_wakeups=1, disk_bytes_written=1,
                                      footprint_bytes=1048576))] * 10
        with self.assertRaises(ValueError):
            summarize_samples(rows)


if __name__ == "__main__":
    unittest.main()
