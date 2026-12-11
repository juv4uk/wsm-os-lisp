#!/usr/bin/env python3
"""Regression fixtures for archive-scanner classification heuristics."""
from __future__ import annotations

import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location(
    "scan_archive", ROOT / "scripts" / "scan-archive.py"
)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError("cannot load scripts/scan-archive.py")
SCANNER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCANNER)

docs = ["# FPC unit: `wsm.bootinfo` The `wsm.bootinfo` unit decodes BootInfo."]
assert SCANNER.documentation_mentions_identifier("wsm.bootinfo", docs)
assert SCANNER.documentation_mentions_identifier("example.s", ["The `example.s` source is covered."])
assert not SCANNER.documentation_mentions_identifier("unmentioned.pas", docs)
assert not SCANNER.documentation_mentions_identifier("boot", ["The `bootloader` contract is documented."])

legacy_doc = "\n".join(
    [
        "| `test-repl-serial.py` | obsolete Cargo command | — (історія) |",
        "| `test-current.py` | current runner | active |",
        "| `test-ambiguous.py` | mentioned without disposition |",
    ]
)
assert SCANNER.is_legacy_inventory_entry("scripts/test-repl-serial.py", legacy_doc)
assert not SCANNER.is_legacy_inventory_entry("scripts/test-current.py", legacy_doc)
assert not SCANNER.is_legacy_inventory_entry("scripts/test-ambiguous.py", legacy_doc)

print(
    "ARCHIVE-SCANNER-FIXTURES: PASS "
    "(dotted module docs, exact historical table row, conservative default)"
)
