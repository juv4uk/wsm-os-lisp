#!/usr/bin/env python3
"""A15 final gate: two independently pinned QEMU witnesses or explicit FAIL."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class GateError(Exception):
    pass


def tokens(source: str):
    i = 0
    while i < len(source):
        ch = source[i]
        if ch == ";":
            while i < len(source) and source[i] != "\n":
                i += 1
        elif ch.isspace():
            i += 1
        elif ch in "()":
            yield ch
            i += 1
        elif ch == '"':
            i += 1
            buf = []
            while i < len(source):
                ch = source[i]
                if ch == '"':
                    i += 1
                    break
                if ch == "\\" and i + 1 < len(source):
                    i += 1
                    ch = source[i]
                buf.append(ch)
                i += 1
            else:
                raise GateError("unterminated string")
            yield ("str", "".join(buf))
        else:
            start = i
            while i < len(source) and not source[i].isspace() and source[i] not in "();":
                i += 1
            yield ("atom", source[start:i])


def parse(source: str):
    stack = [[]]
    for token in tokens(source):
        if token == "(":
            stack.append([])
        elif token == ")":
            if len(stack) < 2:
                raise GateError("unbalanced ')'")
            item = stack.pop()
            stack[-1].append(item)
        else:
            kind, value = token
            stack[-1].append(value if kind == "str" else ("atom", value))
    if len(stack) != 1:
        raise GateError("unbalanced '('")
    return stack[0]


def atom(value):
    return value[1] if isinstance(value, tuple) and value[0] == "atom" else None


def alist(node):
    result = {}
    if not isinstance(node, list):
        return result
    for item in node:
        if isinstance(item, list) and len(item) >= 3 and atom(item[1]) == ".":
            key = atom(item[0])
            if key:
                result[key] = item[2]
    return result


def is_done(fields):
    value = fields.get("done")
    return atom(value) == "t" or (
        isinstance(value, list) and bool(value) and atom(value[0]) == "t"
    )


def read_pin(path: Path, field: str):
    source = path.read_text(encoding="utf-8")
    match = re.search(r'\(' + re.escape(field) + r'\s+(?:\.\s*)?"([0-9a-f]{40})"\)', source)
    if not match:
        raise GateError(f"{path.relative_to(ROOT)} missing exact {field} pin")
    return match.group(1)


def text_value(value):
    if isinstance(value, str):
        return value
    return atom(value) or ""


def historical_witnesses(fields):
    value = fields.get("historical-qemu-witnesses")
    if not isinstance(value, list):
        return []
    return [alist(item) for item in value if isinstance(item, list)]


def witness(fields, expected_source_kind: str, expected_source_suffix: str):
    value = fields.get("qemu-witness")
    record = alist(value)
    required = (
        "run-id",
        "log-sha256",
        "cml-revision",
        "target-abi-revision",
        "result",
        "source-kind",
        "source-path",
        "source-sha256",
        "compiled-artifact-sha256",
        "producer-manifest-sha256",
    )
    missing = [key for key in required if key not in record]
    if missing:
        return None, "missing:" + ",".join(missing)
    run_id = atom(record["run-id"])
    log_sha = text_value(record["log-sha256"])
    cml = text_value(record["cml-revision"])
    target = text_value(record["target-abi-revision"])
    result = atom(record["result"])
    source_kind = text_value(record["source-kind"])
    source_path = text_value(record["source-path"])
    source_sha = text_value(record["source-sha256"])
    artifact_sha = text_value(record["compiled-artifact-sha256"])
    manifest_sha = text_value(record["producer-manifest-sha256"])
    if not run_id or not re.fullmatch(r"[0-9]+", run_id):
        return None, "invalid-run-id"
    if not re.fullmatch(r"[0-9a-f]{64}", log_sha):
        return None, "invalid-log-sha256"
    if not re.fullmatch(r"[0-9a-f]{40}", cml) or not re.fullmatch(r"[0-9a-f]{40}", target):
        return None, "invalid-source-pin"
    for label, digest in (
        ("source", source_sha),
        ("compiled-artifact", artifact_sha),
        ("producer-manifest", manifest_sha),
    ):
        if not re.fullmatch(r"[0-9a-f]{64}", digest):
            return None, "invalid-" + label + "-sha256"
    if result != "PASS":
        return None, "qemu-result-not-pass"
    if source_kind != expected_source_kind:
        return None, "source-kind-not-" + expected_source_kind
    if not source_path.endswith(expected_source_suffix):
        return None, "source-path-not-" + expected_source_suffix
    return {
        "run-id": run_id,
        "log-sha256": log_sha,
        "cml-revision": cml,
        "target-abi-revision": target,
        "source-kind": source_kind,
        "source-path": source_path,
        "source-sha256": source_sha,
        "compiled-artifact-sha256": artifact_sha,
        "producer-manifest-sha256": manifest_sha,
    }, "PASS"


def main():
    tree = parse((ROOT / "tasks.lisp").read_text(encoding="utf-8"))
    if len(tree) != 1:
        raise GateError("tasks.lisp must contain one root form")
    top = alist(tree[0])
    task_list = top.get("tasks")
    if not isinstance(task_list, list):
        raise GateError("tasks.lisp has no tasks list")

    task_map = {}
    for entry in task_list:
        if isinstance(entry, list) and len(entry) >= 3 and isinstance(entry[0], str) and atom(entry[1]) == ".":
            task_map[entry[0]] = alist(entry[2])

    self_id = "WSM-OS-CONSTITUTION-READER-META-EVAL"
    machine_id = "WSM-OS-VIRTIO-BLK-DATA-IO-Q6B"
    graduation_id = "WSM-OS-TWO-WITNESSES-GRADUATION-CHECK"
    for task_id in (self_id, machine_id, graduation_id):
        if task_id not in task_map:
            raise GateError("required task missing: " + task_id)

    cml_lock = read_pin(ROOT / "contracts/cml.lock", "cml-revision")
    target_lock = read_pin(ROOT / "contracts/cml.lock", "target-abi-revision")
    target_pin = read_pin(ROOT / "target-abi-pin.lisp", "commit")
    target_coherent = target_lock == target_pin

    self_done = is_done(task_map[self_id])
    machine_done = is_done(task_map[machine_id])
    self_witness, self_status = witness(task_map[self_id], "wsm-program", "meta-eval.wsm")
    machine_witness, machine_status = witness(task_map[machine_id], "wsm-driver", "driver.wsm")
    machine_history = historical_witnesses(task_map[machine_id])
    historical_data_io = [
        item for item in machine_history
        if item.get("kind") in ("virtio-blk-sector-roundtrip", "virtio-blk-fail-closed-matrix")
    ]
    historical_pin_matches = [
        item for item in historical_data_io
        if text_value(item.get("cml-revision")) == cml_lock
        and text_value(item.get("target-abi-revision")) == target_pin
        and atom(item.get("result")) == "PASS"
    ]

    shared_cml = bool(self_witness and machine_witness and
                      self_witness["cml-revision"] == machine_witness["cml-revision"] == cml_lock)
    shared_target = bool(self_witness and machine_witness and
                         self_witness["target-abi-revision"] == machine_witness["target-abi-revision"] == target_pin)
    graduation_done = is_done(task_map[graduation_id])

    print("A15_TWO_WITNESSES_GATE=START")
    print(f"SELF_HOST_TASK_DONE={str(self_done).lower()}")
    print(f"MACHINE_DATA_IO_TASK_DONE={str(machine_done).lower()}")
    print(f"SELF_HOST_QEMU_WITNESS={self_status}")
    print(f"MACHINE_QEMU_WITNESS={machine_status}")
    print(f"MACHINE_HISTORICAL_QEMU_WITNESS_COUNT={len(machine_history)}")
    print(f"MACHINE_HISTORICAL_DATA_IO_WITNESS_COUNT={len(historical_data_io)}")
    print(f"MACHINE_HISTORICAL_CURRENT_PIN_MATCH_COUNT={len(historical_pin_matches)}")
    print(f"CML_LOCK_REVISION={cml_lock}")
    print(f"TARGET_ABI_REVISION={target_pin}")
    print(f"TARGET_LOCK_COHERENT={str(target_coherent).lower()}")
    print(f"SHARED_CML_PIN={str(shared_cml).lower()}")
    print(f"SHARED_TARGET_PIN={str(shared_target).lower()}")
    print(f"GRADUATION_ALREADY_DONE={str(graduation_done).lower()}")

    if self_done and machine_done and self_witness and machine_witness and target_coherent and shared_cml and shared_target and not graduation_done:
        print("A15_TWO_WITNESSES_READY=PASS")
        return 0

    reasons = []
    if not self_done:
        reasons.append("self-host-meta-eval-task-open")
    if not machine_done:
        reasons.append("machine-data-io-task-open")
    if not self_witness:
        reasons.append("self-host-qemu-witness-" + self_status)
    if not machine_witness:
        reasons.append("machine-qemu-witness-" + machine_status)
        if historical_data_io:
            reasons.append("historical-machine-witnesses-not-current-wsm-driver-witness")
    if not target_coherent:
        reasons.append("target-abi-lock-pin-mismatch")
    if not shared_cml:
        reasons.append("same-cml-pin-not-proven")
    if not shared_target:
        reasons.append("same-target-pin-not-proven")
    if graduation_done:
        reasons.append("graduation-marked-done-before-gate-proof")
    print("A15_TWO_WITNESSES_READY=FAIL " + ",".join(reasons))
    return 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except GateError as exc:
        print("A15_TWO_WITNESSES_GATE_ERROR: " + str(exc), file=sys.stderr)
        sys.exit(2)
