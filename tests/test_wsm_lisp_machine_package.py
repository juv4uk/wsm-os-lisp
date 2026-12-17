#!/usr/bin/env python3
"""Regression tests for WSM package evidence-reference semantics."""

from __future__ import annotations

import copy
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import check_wsm_lisp_machine_package as validator  # noqa: E402


class PackageContractReferenceTests(unittest.TestCase):
    def setUp(self) -> None:
        contract_path = ROOT / "contracts" / "wsm-lisp-machine-package-v1.json"
        self.contract = json.loads(contract_path.read_text(encoding="utf-8"))

    def operation(self, name: str) -> dict:
        return next(item for item in self.contract["operations"] if item["name"] == name)

    def test_full_inventory_accepts_not_run_context_references(self) -> None:
        not_run = self.operation("DESCRIBE-DEFINITION")
        self.assertEqual(not_run["qemu_evidence"]["status"], "NOT_RUN")
        self.assertTrue(not_run["qemu_evidence"]["references"])
        counts = validator.validate(self.contract, ROOT)
        self.assertEqual(counts["operations"], 24)
        self.assertGreater(counts["qemu_pass"], 0)
        self.assertGreater(counts["qemu_partial"], 0)

    def test_missing_reference_path_fails_even_for_not_run(self) -> None:
        broken = copy.deepcopy(self.contract)
        item = next(x for x in broken["operations"] if x["name"] == "DESCRIBE-DEFINITION")
        item["qemu_evidence"]["references"] = [{"path": "docs/__missing_package_source__.md"}]
        with self.assertRaisesRegex(validator.ContractError, "reference file does not exist"):
            validator.validate(broken, ROOT)

    def test_pass_requires_at_least_one_reference(self) -> None:
        broken = copy.deepcopy(self.contract)
        item = next(x for x in broken["operations"] if x["name"] == "MMIO-READ")
        item["qemu_evidence"]["references"] = []
        with self.assertRaisesRegex(validator.ContractError, "QEMU evidence state requires references"):
            validator.validate(broken, ROOT)

    def test_package_path_claim_requires_full_qemu_pass(self) -> None:
        broken = copy.deepcopy(self.contract)
        item = next(x for x in broken["operations"] if x["name"] == "MMIO-READ")
        item["qemu_evidence"]["status"] = "PARTIAL"
        with self.assertRaisesRegex(validator.ContractError, "package-path-witnessed requires QEMU PASS"):
            validator.validate(broken, ROOT)

    def test_not_run_context_references_do_not_increment_qemu_counts(self) -> None:
        counts = validator.validate(self.contract, ROOT)
        self.assertEqual(counts["qemu_pass"], sum(
            item["qemu_evidence"]["status"] == "PASS" for item in self.contract["operations"]
        ))
        self.assertEqual(counts["qemu_partial"], sum(
            item["qemu_evidence"]["status"] == "PARTIAL" for item in self.contract["operations"]
        ))


if __name__ == "__main__":
    unittest.main()
