from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "check-A15-graduation.py"
SPEC = importlib.util.spec_from_file_location("a15_graduation_gate", SCRIPT)
assert SPEC is not None and SPEC.loader is not None
A15 = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(A15)


def fields_for_witness(
    source_kind: str = "wsm-driver",
    source_path: str = "drivers/driver.wsm",
    include_manifest: bool = True,
):
    fields = [
        '(run-id . 12345)',
        f'(log-sha256 . "{"1" * 64}")',
        f'(cml-revision . "{"2" * 40}")',
        f'(target-abi-revision . "{"3" * 40}")',
        '(result . PASS)',
        f'(source-kind . "{source_kind}")',
        f'(source-path . "{source_path}")',
        f'(source-sha256 . "{"4" * 64}")',
        f'(compiled-artifact-sha256 . "{"5" * 64}")',
    ]
    if include_manifest:
        fields.append(f'(producer-manifest-sha256 . "{"6" * 64}")')
    source = "((" + "(qemu-witness . (" + " ".join(fields) + "))))"
    return A15.alist(A15.parse(source)[0])


class A15WitnessSchemaTests(unittest.TestCase):
    def test_valid_wsm_driver_witness_passes(self):
        value, status = A15.witness(
            fields_for_witness("wsm-driver", "drivers/driver.wsm"),
            "wsm-driver",
            "driver.wsm",
        )
        self.assertEqual(status, "PASS")
        self.assertEqual(value["source-kind"], "wsm-driver")

    def test_valid_self_host_program_witness_passes(self):
        value, status = A15.witness(
            fields_for_witness("wsm-program", "self-host/meta-eval.wsm"),
            "wsm-program",
            "meta-eval.wsm",
        )
        self.assertEqual(status, "PASS")
        self.assertEqual(value["source-path"], "self-host/meta-eval.wsm")

    def test_handwritten_assembly_cannot_claim_driver_witness(self):
        value, status = A15.witness(
            fields_for_witness("assembly", "artifacts/driver.s"),
            "wsm-driver",
            "driver.wsm",
        )
        self.assertIsNone(value)
        self.assertEqual(status, "source-kind-not-wsm-driver")

    def test_wrong_source_path_is_rejected(self):
        value, status = A15.witness(
            fields_for_witness("wsm-driver", "artifacts/probe.lisp"),
            "wsm-driver",
            "driver.wsm",
        )
        self.assertIsNone(value)
        self.assertEqual(status, "source-path-not-driver.wsm")

    def test_missing_producer_manifest_digest_is_rejected(self):
        value, status = A15.witness(
            fields_for_witness(include_manifest=False),
            "wsm-driver",
            "driver.wsm",
        )
        self.assertIsNone(value)
        self.assertEqual(status, "missing:producer-manifest-sha256")

    def test_historical_witnesses_are_not_promoted_to_current_witness(self):
        source = (
            '((historical-qemu-witnesses . ('
            '((kind . "virtio-blk-sector-roundtrip") '
            '(cml-revision . "old-cml") '
            '(target-abi-revision . "old-target") '
            '(result . PASS)))))'
        )
        fields = A15.alist(A15.parse(source)[0])
        history = A15.historical_witnesses(fields)
        self.assertEqual(len(history), 1)
        self.assertNotIn("qemu-witness", fields)
        self.assertEqual(history[0]["kind"], "virtio-blk-sector-roundtrip")


if __name__ == "__main__":
    unittest.main()
