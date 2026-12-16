#!/usr/bin/env python3
"""Fixture tests for the read-only RAPL sampler used by the P2 cycle gate."""
from __future__ import annotations

import csv
import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "p2_rapl_energy", ROOT / "scripts" / "p2_rapl_energy.py"
)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError("cannot load scripts/p2_rapl_energy.py")
RAPL = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RAPL)


def make_domain(root: Path, sysfs_id: str, name: str, energy: int,
                max_range: int | None = 1000000,
                max_power: int | None = 65000000) -> Path:
    domain = root / sysfs_id
    domain.mkdir(parents=True)
    (domain / "name").write_text(name, encoding="utf-8")
    (domain / "energy_uj").write_text(str(energy), encoding="ascii")
    if max_range is not None:
        (domain / "max_energy_range_uj").write_text(str(max_range), encoding="ascii")
    if max_power is not None:
        (domain / "constraint_0_max_power_uw").write_text(str(max_power), encoding="ascii")
    return domain


class RaplEnergyTests(unittest.TestCase):
    def test_snapshot_reads_all_domains(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            make_domain(root, "intel-rapl:0", "package-0", 12345)
            make_domain(root, "intel-rapl:0:0", "core", 456)
            snapshot = RAPL.take_snapshot(root)
        self.assertTrue(snapshot["available"])
        self.assertEqual(set(snapshot["domains"]), {"package-0", "core"})
        self.assertEqual(snapshot["domains"]["package-0"]["energy_uj"], 12345)

    def test_unavailable_sensor_is_not_zero(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            snapshot = RAPL.take_snapshot(Path(temporary) / "missing")
        self.assertFalse(snapshot["available"])
        self.assertIsNone(snapshot["domains"].get("package-0"))
        self.assertEqual(snapshot["unavailable_reason"],
                         "no_readable_intel_rapl_energy_uj_domains")

    def test_plain_counter_delta_with_bounded_wrap_window(self) -> None:
        before = {
            "available": True,
            "monotonic_ns": 1_000_000_000,
            "domains": {"package-0": {
                "energy_uj": 100, "max_energy_range_uj": 100000,
                "max_power_uw": 1000,
            }},
        }
        after = {
            "available": True,
            "monotonic_ns": 2_000_000_000,
            "domains": {"package-0": {
                "energy_uj": 700, "max_energy_range_uj": 100000,
                "max_power_uw": 1000,
            }},
        }
        row = RAPL.calculate_deltas(before, after)[0]
        self.assertEqual(row["energy_uj"], 600)
        self.assertEqual(row["status"], "ok")

    def test_single_modulo_wrap_is_marked_partial_not_exact(self) -> None:
        before = {
            "available": True,
            "monotonic_ns": 1_000_000_000,
            "domains": {"package-0": {
                "energy_uj": 950, "max_energy_range_uj": 1000,
                "max_power_uw": 10,
            }},
        }
        after = {
            "available": True,
            "monotonic_ns": 2_000_000_000,
            "domains": {"package-0": {
                "energy_uj": 20, "max_energy_range_uj": 1000,
                "max_power_uw": 10,
            }},
        }
        row = RAPL.calculate_deltas(before, after)[0]
        self.assertEqual(row["energy_uj"], 70)
        self.assertTrue(row["counter_wrapped"])
        self.assertEqual(row["status"], "partial")

    def test_multiple_wraps_possible_are_ambiguous(self) -> None:
        before = {
            "available": True,
            "monotonic_ns": 1_000_000_000,
            "domains": {"package-0": {
                "energy_uj": 950, "max_energy_range_uj": 1000,
                "max_power_uw": 5000,
            }},
        }
        after = {
            "available": True,
            "monotonic_ns": 2_000_000_000,
            "domains": {"package-0": {
                "energy_uj": 20, "max_energy_range_uj": 1000,
                "max_power_uw": 5000,
            }},
        }
        row = RAPL.calculate_deltas(before, after)[0]
        self.assertEqual(row["energy_uj"], 70)
        self.assertEqual(row["status"], "ambiguous")

    def test_counter_decrease_without_range_is_ambiguous(self) -> None:
        before = {
            "available": True, "monotonic_ns": 1,
            "domains": {"package-0": {
                "energy_uj": 100, "max_energy_range_uj": None,
                "max_power_uw": 1000,
            }},
        }
        after = {
            "available": True, "monotonic_ns": 2,
            "domains": {"package-0": {
                "energy_uj": 10, "max_energy_range_uj": None,
                "max_power_uw": 1000,
            }},
        }
        row = RAPL.calculate_deltas(before, after)[0]
        self.assertIsNone(row["energy_uj"])
        self.assertEqual(row["status"], "ambiguous")

    def test_missing_domain_in_after_snapshot_is_reported(self) -> None:
        before = {
            "available": True, "monotonic_ns": 1,
            "domains": {"package-0": {
                "energy_uj": 100, "max_energy_range_uj": 1000,
                "max_power_uw": 10,
            }},
        }
        after = {"available": True, "monotonic_ns": 2, "domains": {}}
        row = RAPL.calculate_deltas(before, after)[0]
        self.assertEqual(row["status"], "domain_missing_after")

    def test_tsv_appends_and_keeps_unavailable_distinct(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            before = root / "before.json"
            after = root / "after.json"
            output = root / "energy.tsv"
            payload = {
                "available": False,
                "monotonic_ns": 1,
                "domains": {},
                "unavailable_reason": "fixture_no_sensor",
            }
            before.write_text(__import__("json").dumps(payload), encoding="utf-8")
            after.write_text(__import__("json").dumps(payload), encoding="utf-8")
            rows = RAPL.append_tsv(
                before, after, output, "asm", "value", 1, "compile"
            )
            text = output.read_text(encoding="utf-8")
        self.assertEqual(rows[0]["status"], "unavailable")
        tsv_rows = list(csv.DictReader(text.splitlines(), delimiter="\t"))
        self.assertEqual(len(tsv_rows), 1)
        self.assertEqual(tsv_rows[0]["status"], "unavailable")
        self.assertEqual(tsv_rows[0]["energy_uj"], "")
        # A sub-millisecond test fixture legitimately has elapsed_ms=0;
        # that must not be confused with an energy measurement of zero.
        self.assertEqual(tsv_rows[0]["elapsed_ms"], "0")


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(RaplEnergyTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    if not result.wasSuccessful():
        raise SystemExit(1)
    print("P2-RAPL-FIXTURES: PASS (8 cases)")
