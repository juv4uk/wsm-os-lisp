#!/usr/bin/env python3
"""Deterministic state-machine tests for the P2 human edit-cycle recorder."""
from __future__ import annotations

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "p2_human_cycle", ROOT / "scripts" / "p2_human_cycle.py"
)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError("cannot load scripts/p2_human_cycle.py")
TIMER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(TIMER)

BOOT = "fixture-boot-id"
START = "2026-12-12T00:00:00+00:00"


class HumanCycleTests(unittest.TestCase):
    def test_start_state_records_task_and_monotonic_origin(self) -> None:
        state = TIMER.start_state("W3", BOOT, 1_000_000_000, START)
        self.assertEqual(state["status"], "running")
        self.assertEqual(state["task_id"], "W3")
        self.assertEqual(state["active_ns"], 0)

    def test_pause_accumulates_only_active_segment(self) -> None:
        state = TIMER.start_state("W3", BOOT, 1_000_000_000, START)
        paused = TIMER.pause_state(
            state, BOOT, 4_000_000_000, "2026-12-12T00:00:03+00:00"
        )
        self.assertEqual(paused["status"], "paused")
        self.assertEqual(paused["active_ns"], 3_000_000_000)

    def test_resume_then_stop_excludes_pause_interval(self) -> None:
        state = TIMER.start_state("W3", BOOT, 1_000_000_000, START)
        state = TIMER.pause_state(
            state, BOOT, 4_000_000_000, "2026-12-12T00:00:03+00:00"
        )
        state = TIMER.resume_state(
            state, BOOT, 9_000_000_000, "2026-12-12T00:00:08+00:00"
        )
        row = TIMER.stop_state(
            state, BOOT, 11_000_000_000,
            "2026-12-12T00:00:10+00:00", "run-123", "fixture",
        )
        self.assertEqual(row["active_seconds"], 5.0)
        self.assertEqual(row["wall_seconds"], 10.0)
        self.assertEqual(row["paused_seconds"], 5.0)
        self.assertEqual(row["acceptance_run"], "run-123")

    def test_stop_while_paused_does_not_add_paused_time(self) -> None:
        state = TIMER.start_state("W3", BOOT, 1_000_000_000, START)
        state = TIMER.pause_state(
            state, BOOT, 3_000_000_000, "2026-12-12T00:00:02+00:00"
        )
        row = TIMER.stop_state(
            state, BOOT, 20_000_000_000,
            "2026-12-12T00:00:19+00:00",
        )
        self.assertEqual(row["active_seconds"], 2.0)
        self.assertEqual(row["paused_seconds"], 17.0)

    def test_double_pause_is_rejected(self) -> None:
        state = TIMER.start_state("W3", BOOT, 1, START)
        state = TIMER.pause_state(state, BOOT, 2, "2026-12-12T00:00:01+00:00")
        with self.assertRaises(ValueError):
            TIMER.pause_state(state, BOOT, 3, "2026-12-12T00:00:02+00:00")

    def test_resume_without_pause_is_rejected(self) -> None:
        state = TIMER.start_state("W3", BOOT, 1, START)
        with self.assertRaises(ValueError):
            TIMER.resume_state(state, BOOT, 2, "2026-12-12T00:00:01+00:00")

    def test_system_reboot_makes_monotonic_duration_unverifiable(self) -> None:
        state = TIMER.start_state("W3", BOOT, 1_000_000_000, START)
        with self.assertRaisesRegex(ValueError, "system boot changed"):
            TIMER.stop_state(
                state, "different-boot", 2_000_000_000,
                "2026-12-12T00:00:01+00:00",
            )

    def test_invalid_task_id_is_rejected(self) -> None:
        with self.assertRaises(ValueError):
            TIMER.start_state("../private", BOOT, 1, START)

    def test_tsv_appends_rows_and_preserves_active_vs_wall_time(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "human-cycle.tsv"
            row = {
                "task_id": "W3",
                "started_utc": START,
                "stopped_utc": "2026-12-12T00:00:10+00:00",
                "wall_seconds": 10.0,
                "active_seconds": 5.0,
                "paused_seconds": 5.0,
                "acceptance_run": "",
                "note": "fixture",
            }
            TIMER.append_result(path, row)
            TIMER.append_result(path, row)
            lines = path.read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(lines), 3)
        self.assertIn("active_seconds", lines[0])
        self.assertEqual(lines[1].split("\t")[4], "5.0")
        self.assertEqual(lines[1].split("\t")[3], "10.0")


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(HumanCycleTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    if not result.wasSuccessful():
        raise SystemExit(1)
    print("P2-HUMAN-CYCLE-FIXTURES: PASS (9 cases)")
