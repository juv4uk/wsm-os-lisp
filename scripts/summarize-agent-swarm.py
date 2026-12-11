#!/usr/bin/env python3
"""Verify all 15 A1-A15 lane artifacts and run final QEMU only after full PASS.

The matrix jobs are evidence gates, not claims of autonomous code agents.
This coordinator verifies each raw log against its SHA-256 sidecar. Missing,
corrupt, FAIL, ERROR or BLOCKED lanes prevent graduation. Final QEMU is run
only when all fifteen lane records are present and PASS.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "target/agent-swarm/downloaded"
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "target/agent-swarm/summary.json"
LANES = [f"A{i}" for i in range(1, 16)]
RESULT_RE = re.compile(r"^RESULT: (PASS|FAIL|ERROR|BLOCKED)(?:\\s+(.*))?$", re.MULTILINE)


def locate(name: str) -> Path | None:
    hits = list(EVIDENCE.rglob(name)) if EVIDENCE.exists() else []
    return hits[0] if len(hits) == 1 else None


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


records = []
for lane in LANES:
    log_path = locate(f"{lane}.log")
    digest_path = locate(f"{lane}.digest")
    record = {"agent": lane, "status": "MISSING", "reason": "log or digest artifact not found"}
    if log_path is not None and digest_path is not None:
        actual = sha256(log_path)
        expected = digest_path.read_text(encoding="utf-8").strip().split()[0]
        raw = log_path.read_text(encoding="utf-8", errors="replace")
        matches = list(RESULT_RE.finditer(raw))
        if actual != expected:
            record = {"agent": lane, "status": "CORRUPT", "reason": "log SHA-256 differs from sidecar", "expected_sha256": expected, "actual_sha256": actual}
        elif not matches:
            record = {"agent": lane, "status": "UNCLASSIFIED", "reason": "log has no terminal RESULT marker", "log_sha256": actual}
        else:
            marker = matches[-1]
            record = {"agent": lane, "status": marker.group(1), "reason": (marker.group(2) or "").strip(), "log_sha256": actual}
    records.append(record)

all_lanes_pass = all(item["status"] == "PASS" for item in records)
final_qemu = {"status": "SKIPPED", "reason": "all 15 lanes must PASS before final QEMU replay"}
qemu_log_sha = None
if all_lanes_pass:
    qemu_log = OUT.parent / "final-qemu.log"
    qemu_log.parent.mkdir(parents=True, exist_ok=True)
    try:
        proc = subprocess.run(
            ["bash", "scripts/check-A5.sh"],
            cwd=ROOT,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=1800,
            check=False,
        )
        qemu_log.write_text(proc.stdout, encoding="utf-8")
        qemu_log_sha = sha256(qemu_log)
        final_qemu = {"status": "PASS" if proc.returncode == 0 else "FAIL", "exit_code": proc.returncode, "log_sha256": qemu_log_sha}
    except subprocess.TimeoutExpired as exc:
        output = exc.stdout or ""
        if isinstance(output, bytes):
            output = output.decode("utf-8", errors="replace")
        qemu_log.write_text(output + "\\nFINAL_QEMU_TIMEOUT\\n", encoding="utf-8")
        qemu_log_sha = sha256(qemu_log)
        final_qemu = {"status": "ERROR", "reason": "final QEMU gate exceeded 30-minute bound", "log_sha256": qemu_log_sha}

all_pass = all_lanes_pass and final_qemu["status"] == "PASS"
summary = {
    "schema": "wsm-os-lisp/agent-swarm-aggregate/1",
    "commit": os.environ.get("GITHUB_SHA", "unknown"),
    "run_id": os.environ.get("GITHUB_RUN_ID", "unknown"),
    "created_utc": datetime.now(timezone.utc).isoformat(),
    "lane_count": len(LANES),
    "lanes": records,
    "final_qemu": final_qemu,
    "graduation_result": "PASS" if all_pass else "NOT_GRADUATED",
    "note": "A PASS means all fifteen bounded gates and the final QEMU replay passed; it does not claim physical-hardware parity.",
}
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\\n", encoding="utf-8")
digest = sha256(OUT)
(OUT.parent / "summary.sha256").write_text(digest + "\\n", encoding="utf-8")
github_output = os.environ.get("GITHUB_OUTPUT")
if github_output:
    with open(github_output, "a", encoding="utf-8") as stream:
        stream.write(f"all_pass={'true' if all_pass else 'false'}\\n")
        stream.write(f"summary_sha256={digest}\\n")

print(f"A15-AGGREGATE: {'PASS' if all_pass else 'NOT_GRADUATED'}")
print(f"A15-SUMMARY-SHA256: {digest}")
for item in records:
    print(f"{item['agent']}: {item['status']} {item.get('reason', '')}".rstrip())
print(f"FINAL-QEMU: {final_qemu['status']}")
