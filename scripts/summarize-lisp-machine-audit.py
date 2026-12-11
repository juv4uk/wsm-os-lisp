#!/usr/bin/env python3
"""Aggregate the fifteen static inventory-lane reports into one evidence file."""
from __future__ import annotations
import hashlib, json, sys
from pathlib import Path

AGENTS = [f"A{i}" for i in range(1, 16)]

def main() -> int:
    if len(sys.argv) != 3:
        print("RESULT: FAIL usage")
        return 2
    source, output = Path(sys.argv[1]), Path(sys.argv[2])
    output.mkdir(parents=True, exist_ok=True)
    reports = {}
    missing = []
    for agent in AGENTS:
        path = source / f"{agent}.json"
        if not path.is_file():
            missing.append(agent)
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        if data.get("agent") != agent or data.get("schema") != "wsm-os-lisp/readiness-inventory/1":
            raise SystemExit(f"invalid report for {agent}")
        reports[agent] = {
            "topic": data["topic"],
            "assessment": data["assessment"],
            "missing_paths": data["missing_paths"],
            "report_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        }
    complete = len(reports) == len(AGENTS) and not missing
    aggregate = {
        "schema": "wsm-os-lisp/readiness-inventory-aggregate/1",
        "audit_gate": "PASS" if complete else "FAIL",
        "agents_expected": AGENTS,
        "agents_received": sorted(reports),
        "missing_agents": missing,
        "product_readiness": "NOT_READY",
        "product_readiness_reason": "This workflow is a static inventory audit. It explicitly does not replace missing FFI, canonical SENS artifact-to-runtime integration, integrated GUI/input, full image persistence/restore, or physical-hardware evidence.",
        "reports": reports,
    }
    payload = (json.dumps(aggregate, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode()
    path = output / "aggregate.json"
    path.write_bytes(payload)
    digest = hashlib.sha256(payload).hexdigest()
    (output / "aggregate.digest").write_text(
        f"{digest}  evidence/lisp-machine-audit/aggregate.json\n",
        encoding="ascii",
    )
    print(f"AGENTS_RECEIVED={len(reports)}/15")
    print(f"MISSING_AGENTS={','.join(missing) if missing else 'none'}")
    print(f"PRODUCT_READINESS={aggregate['product_readiness']}")
    print(f"EVIDENCE_SHA256={digest}")
    print("RESULT: PASS" if complete else "RESULT: FAIL missing_or_invalid_agent_reports")
    return 0 if complete else 1

if __name__ == "__main__":
    raise SystemExit(main())
