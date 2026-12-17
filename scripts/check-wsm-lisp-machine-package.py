#!/usr/bin/env python3
"""Fail-closed validator for the WSM Lisp-machine package inventory."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

CLASSIFICATIONS = {
    "WSM-PACKAGE-SEMANTIC",
    "TARGET-SERVICE",
    "MECHANISM-ONLY",
    "FUTURE-UNPROVED",
}
AVAILABILITY = {
    "NOT_IMPLEMENTED",
    "HOSTED_REFERENCE_ONLY",
    "PARTIAL_MECHANISM_ONLY",
    "QEMU_PACKAGE_PATH_WITNESSED",
    "QEMU_MECHANISM_ONLY",
    "PARTIAL_QEMU_WITNESS",
    "BLOCKED_DEPENDENCY",
    "BLOCKED_BY_ROOT_COMPLETENESS",
}
QEMU_STATES = {"PASS", "PARTIAL", "NOT_RUN"}
RELOCATION_STATES = {"PROVEN", "NOT_PROVEN", "NOT_APPLICABLE"}
CORE_RELATIONSHIPS = {"NONE", "CONSUMES-CORE", "BRIDGE"}

EXPECTED_OPERATIONS = {
    "INSTALL-DEFINITION",
    "DESCRIBE-DEFINITION",
    "INSPECT-OBJECT",
    "BACKTRACE-TASK",
    "HEAP-SUMMARY",
    "DISASSEMBLE-DEFINITION",
    "TASK-STATE",
    "SUSPEND-TASK",
    "RESUME-TASK",
    "ABORT-TASK",
    "SAVE-LIVE-IMAGE",
    "RESTORE-LIVE-IMAGE",
    "REBIND-CAPABILITIES",
    "EVENT-HISTORY",
    "EVENT-RING-APPEND",
    "MMIO-CAPABILITY",
    "MMIO-READ",
    "MMIO-WRITE",
    "PCI-CONFIG-READ",
    "BLOCK-READ",
    "BLOCK-WRITE",
    "BLOCK-FLUSH",
    "GC-COLLECT",
    "ROOT-ENUMERATION",
}


class ContractError(Exception):
    """The contract is malformed or makes an unsupported evidence claim."""


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ContractError(message)


def nonblank(value: Any, field: str) -> None:
    require(isinstance(value, str) and bool(value.strip()), f"{field} must be a non-empty string")


def validate(contract: Any, root: Path) -> dict[str, int]:
    require(isinstance(contract, dict), "top-level JSON value must be an object")
    require(contract.get("contract_id") == "wsm-os-lisp-machine-package", "unexpected contract_id")
    require(contract.get("schema_version") == 1, "schema_version must be 1")
    require(contract.get("contract_status") == "INITIAL_INVENTORY", "unexpected contract_status")
    require(contract.get("owner_issue") == 74, "owner_issue must be #74")

    authority = contract.get("authority")
    require(isinstance(authority, dict), "authority must be an object")
    for key in ("language_semantics", "compiler", "target_runtime_and_machine_package", "mechanism", "rule"):
        nonblank(authority.get(key), f"authority.{key}")

    operations = contract.get("operations")
    require(isinstance(operations, list), "operations must be an array")
    seen: set[str] = set()
    counts = {"operations": 0, "qemu_pass": 0, "qemu_partial": 0, "not_implemented": 0}

    for index, operation in enumerate(operations):
        prefix = f"operations[{index}]"
        require(isinstance(operation, dict), f"{prefix} must be an object")
        name = operation.get("name")
        nonblank(name, f"{prefix}.name")
        require(name not in seen, f"duplicate operation: {name}")
        seen.add(name)

        require(operation.get("classification") in CLASSIFICATIONS, f"{name}: invalid classification")
        require(operation.get("availability_status") in AVAILABILITY, f"{name}: invalid availability_status")
        require(operation.get("survives_image_relocation") in RELOCATION_STATES, f"{name}: invalid relocation state")
        require(operation.get("core_relationship") in CORE_RELATIONSHIPS, f"{name}: invalid core_relationship")
        nonblank(operation.get("observable_law"), f"{name}.observable_law")
        nonblank(operation.get("failure_mode"), f"{name}.failure_mode")

        evidence_task = operation.get("current_evidence_task")
        require(isinstance(evidence_task, dict), f"{name}: current_evidence_task must be an object")
        for key in ("issue", "task", "scope"):
            nonblank(evidence_task.get(key), f"{name}.current_evidence_task.{key}")

        qemu = operation.get("qemu_evidence")
        require(isinstance(qemu, dict), f"{name}: qemu_evidence must be an object")
        qemu_state = qemu.get("status")
        require(qemu_state in QEMU_STATES, f"{name}: invalid qemu_evidence.status")
        nonblank(qemu.get("scope"), f"{name}.qemu_evidence.scope")
        references = qemu.get("references")
        require(isinstance(references, list), f"{name}: qemu_evidence.references must be an array")

        # References identify repository source/context files. They are not
        # proof that QEMU ran; only qemu_evidence.status records that fact.
        if qemu_state in {"PASS", "PARTIAL"}:
            require(bool(references), f"{name}: QEMU evidence state requires references")

        # Validate every listed path regardless of QEMU state. NOT_RUN entries
        # may retain design/source references without claiming an executed run.
        for ref_index, reference in enumerate(references):
            ref_prefix = f"{name}.qemu_evidence.references[{ref_index}]"
            require(isinstance(reference, dict), f"{ref_prefix} must be an object")
            path = reference.get("path")
            nonblank(path, f"{ref_prefix}.path")
            require("://" not in path and not path.startswith("/"), f"{ref_prefix}: expected repo-relative path")
            target = (root / path).resolve()
            require(target.is_relative_to(root.resolve()), f"{ref_prefix}: path escapes repository root")
            require(target.is_file(), f"{ref_prefix}: reference file does not exist: {path}")

        if qemu_state == "PASS":
            counts["qemu_pass"] += 1
        elif qemu_state == "PARTIAL":
            counts["qemu_partial"] += 1

        if operation["availability_status"] == "QEMU_PACKAGE_PATH_WITNESSED":
            require(qemu_state == "PASS", f"{name}: package-path-witnessed requires QEMU PASS")
        if operation["availability_status"] == "QEMU_MECHANISM_ONLY":
            require(qemu_state == "PASS", f"{name}: mechanism-witnessed requires QEMU PASS")
        if operation["availability_status"] == "NOT_IMPLEMENTED":
            counts["not_implemented"] += 1

        # QEMU execution is not physical-machine evidence and cannot prove image relocation.
        if operation["survives_image_relocation"] == "PROVEN":
            require(
                operation.get("relocation_evidence"),
                f"{name}: PROVEN relocation requires an explicit relocation_evidence field",
            )

        counts["operations"] += 1

    require(seen == EXPECTED_OPERATIONS, (
        f"operation inventory mismatch: missing={sorted(EXPECTED_OPERATIONS - seen)}, "
        f"unexpected={sorted(seen - EXPECTED_OPERATIONS)}"
    ))
    for classification in CLASSIFICATIONS:
        require(any(item["classification"] == classification for item in operations),
                f"no operation classified as {classification}")

    interpretation = contract.get("interpretation")
    require(isinstance(interpretation, list) and len(interpretation) >= 4,
            "interpretation must include the evidence-boundary rules")
    return counts


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--contract",
        type=Path,
        default=Path("contracts/wsm-lisp-machine-package-v1.json"),
        help="path to the versioned package contract",
    )
    args = parser.parse_args()

    root = Path.cwd().resolve()
    contract_path = args.contract.resolve()
    if not contract_path.is_relative_to(root):
        print("WSM-PACKAGE-CONTRACT: FAIL: contract path escapes repository root", file=sys.stderr)
        return 2

    try:
        with contract_path.open("r", encoding="utf-8") as stream:
            contract = json.load(stream)
        counts = validate(contract, root)
    except (OSError, json.JSONDecodeError, ContractError) as error:
        print(f"WSM-PACKAGE-CONTRACT: FAIL: {error}", file=sys.stderr)
        return 1

    print(
        "WSM-PACKAGE-CONTRACT: PASS "
        f"operations={counts['operations']} "
        f"qemu_pass={counts['qemu_pass']} "
        f"qemu_partial={counts['qemu_partial']} "
        f"not_implemented={counts['not_implemented']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
