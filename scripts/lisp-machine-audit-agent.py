#!/usr/bin/env python3
"""Static subsystem inventory lane for the WSM Lisp Machine readiness audit.

A lane PASS means its inventory report was produced and hashed. It is not a
runtime or product-readiness verdict; each report carries an explicit maturity
assessment and the exact file-presence/SHA-256 observations.
"""
from __future__ import annotations
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPECS = {
  "A1": {
    "title": "UEFI and QEMU boot path",
    "assessment": "QEMU_BOOT_BASELINE_ONLY: committed UEFI/QEMU/serial witness material exists; physical-hardware parity is a separate unproved claim.",
    "paths": [
      "src/entry.s",
      "src/runtime.s",
      "scripts/build-uefi-image.sh",
      "scripts/run-qemu-uefi.sh",
      "scripts/rebuild-and-run-qemu.sh",
      "docs/QEMU-LOCAL-RUN.md",
      "artifacts/qemu-serial-transcript.txt"
    ]
  },
  "A2": {
    "title": "Hosted ULisp core and heap",
    "assessment": "HOSTED_STEP1_PASS: run 48882997298 passed 21 Python reference checks and 50 FPC tests; this does not prove SENS artifact or UEFI integration.",
    "paths": [
      "src/ulisp_core.pas",
      "src/uheap.pas",
      "tests/fpc/test_ulisp_core.pas",
      "docs/reference/ulisp_core_ref.py",
      "evidence/ulisp-hosted-step1.json",
      "evidence/ulisp-hosted-step1.digest"
    ]
  },
  "A3": {
    "title": "Capability-safe FFI bridge",
    "assessment": "NOT_VERIFIED: current main has no canonical ULisp FFI implementation; reference GUI modules alone are not a connected Lisp FFI.",
    "paths": [
      "docs/reference/ulisp_ffi.pas",
      "src/lisp/ulisp_ffi.pas",
      "src/lisp/ulispffi.pas",
      "docs/FFI-SPEC-27.md",
      "docs/reference/uwindows.pas",
      "docs/reference/uregion.pas",
      "docs/reference/uframebuffer.pas",
      "docs/reference/umenubar.pas"
    ]
  },
  "A4": {
    "title": "Canonical SENS/CML artifact consumer",
    "assessment": "PARTIAL: envelope validation/reference exists; it is not by itself a SENS .sens reader, decoder, or verified execution mapping.",
    "paths": [
      "docs/reference/uartifact.pas",
      "docs/reference/artifact_envelope_ref.py",
      "docs/reference/artifact_test.pas",
      "contracts/cml.lock",
      "artifacts/fixture-manifest.json",
      "docs/LISP-MACHINE-IMPLEMENTATION-STEP1.uk.md"
    ]
  },
  "A5": {
    "title": "Semantic authority and compiler provenance",
    "assessment": "PROVENANCE_REQUIRES_UPSTREAM_PARITY: local lock/document surfaces exist, but a local inventory cannot re-verify upstream SENS/CML revisions or grant semantic authority.",
    "paths": [
      "contracts/cml.lock",
      "contracts/sens.lock",
      "contracts/my-lisp/compiler-corpus.lock.my",
      ".gitmodules",
      "docs/TARGET-ABI.md",
      "docs/ADR-009-OPEN-LANGUAGE-AND-CODE-REUSE.md"
    ]
  },
  "A6": {
    "title": "Serial REPL and evaluator path",
    "assessment": "BOUNDED_SERIAL_REPL_WITNESS: a QEMU serial REPL transcript exists; it is not proof that the new hosted ULisp core is the same target runtime.",
    "paths": [
      "scripts/rebuild-and-run-repl.sh",
      "scripts/test-repl-serial.py",
      "artifacts/m5h-repl-fixture-qemu-serial-transcript.txt",
      "src/runtime.s",
      "docs/IMPLEMENTATION-PLAN.md"
    ]
  },
  "A7": {
    "title": "GUI geometry and framebuffer primitives",
    "assessment": "HOSTED_REFERENCE_ONLY: region/window/framebuffer/menu source and tests exist; that alone does not prove integrated target GUI behavior.",
    "paths": [
      "docs/reference/uregion.pas",
      "docs/reference/uwindows.pas",
      "docs/reference/uframebuffer.pas",
      "docs/reference/umenubar.pas",
      "docs/reference/region_test.pas",
      "docs/reference/windows_test.pas",
      "docs/reference/framebuffer_test.pas",
      "docs/reference/menubar_test.pas"
    ]
  },
  "A8": {
    "title": "Compositor, view tree, and interaction lifecycle",
    "assessment": "HOSTED_COMPONENTS_ONLY: compositor and view-tree reference components exist; integrated keyboard/pointer event lifecycle and target compositor remain unproved.",
    "paths": [
      "docs/reference/ucompositor.pas",
      "docs/reference/uviewtree.pas",
      "docs/reference/compositor_test.pas",
      "docs/reference/viewtree_test.pas",
      "docs/reference/compositor_ref.py",
      "docs/reference/viewtree_ref.py",
      "src/wsm.gop_surface.pas",
      "docs/GOP-SURFACE.md"
    ]
  },
  "A9": {
    "title": "Persistence and clean-restart storage",
    "assessment": "BOUNDED_PERSISTENCE_SUBSTRATE: QEMU block/sector/envelope checks exist; a general saved live Lisp image and restore/rebind flow are not proven by these files.",
    "paths": [
      "scripts/check-m2-clean-restart.sh",
      "scripts/check-m2-sector-roundtrip.sh",
      "scripts/check-m2-envelope.sh",
      "docs/M2-BLOCK-FALSIFIERS-EVIDENCE.md",
      "artifacts/fs-qemu-serial-transcript.txt",
      "docs/FS-READONLY-ADAPTER.md"
    ]
  },
  "A10": {
    "title": "Timer IRQ and task scheduling",
    "assessment": "TIMER_IRQ_SUBSTRATE_ONLY: a timer/IRQ proof lane exists; full multi-task scheduling and user-visible task lifecycle are not inferred from the timer probe.",
    "paths": [
      "scripts/check-m3-timer-irq.sh",
      "docs/M3-TIMER-IRQ-EVIDENCE.md",
      "artifacts/m3-timer-irq-probe.s",
      "src/entry.s",
      "docs/IMPLEMENTATION-PLAN.md"
    ]
  },
  "A11": {
    "title": "Block device, filesystem, and VirtIO",
    "assessment": "BOUNDED_DEVICE_SUBSTRATE: block/VirtIO/QEMU evidence is present; generalized storage services and Lisp image persistence remain separate obligations.",
    "paths": [
      "scripts/check-m2-virtqueue-setup.sh",
      "scripts/check-m2-dma-address.sh",
      "scripts/rebuild-and-run-fs-qemu.sh",
      "artifacts/fs-qemu-records.txt",
      "artifacts/fs-qemu-serial-transcript.txt",
      "docs/FS-READONLY-ADAPTER.md",
      "docs/Q6B-VIRTUAL-DISK-DESIGN.md"
    ]
  },
  "A12": {
    "title": "PCI/MMIO capabilities and device boundary",
    "assessment": "BOUNDED_QEMU_DEVICE_WITNESSES: specific PCI/MMIO/VirtIO QEMU fixtures exist; this does not prove broad driver coverage or physical device compatibility.",
    "paths": [
      "scripts/check-mmio-abi-bounded.sh",
      "scripts/check-mmio-bounded-poll.sh",
      "scripts/check-mmio-device-op.sh",
      "scripts/check-mmio-mutation-fail-closed.sh",
      "artifacts/d1-pci-config-capability-fixture-qemu-serial-transcript.txt",
      "artifacts/d2-virtio-blk-status-fixture-qemu-serial-transcript.txt",
      "artifacts/d3-mmio-identity-violation-adversarial-fixture-qemu-serial-transcript.txt"
    ]
  },
  "A13": {
    "title": "GC, roots, and safepoint capture",
    "assessment": "GC_FOUNDATION_AND_WITNESSES: root-map/safepoint validation lanes exist; do not equate them with a fully integrated production collector or image-lifetime proof.",
    "paths": [
      "scripts/check-gc-root-map-wire.sh",
      "scripts/check-gc-safepoint-capture.sh",
      "scripts/cml-gc-root-producer.rs",
      "docs/GC-ROOT-MAP-WIRE.md",
      "docs/GC-SAFEPOINT-CAPTURE.md",
      "docs/GC-CML-PRODUCER-TO-WSM-QEMU.md",
      "artifacts/nucleus-witness-gc-wire-certified-fixture-qemu-serial-transcript.txt"
    ]
  },
  "A14": {
    "title": "Build, CI, and evidence reproducibility",
    "assessment": "CI_INFRASTRUCTURE_PRESENT: many focused workflows and evidence scripts exist; this inventory does not assert every current workflow is green.",
    "paths": [
      ".github/workflows/ci.yml",
      ".github/workflows/gui-pascal-tests.yml",
      ".github/workflows/m0-m1-boot-witness.yml",
      ".github/workflows/m2-clean-restart.yml",
      ".github/workflows/m3-timer-irq.yml",
      "scripts/check-task-format.py",
      "scripts/check-task-dag.sh",
      "scripts/check-build-variance.sh"
    ]
  },
  "A15": {
    "title": "Independent integration coordinator",
    "assessment": "INTEGRATION_NOT_READY: current Step 1 hosted core proof is separate from the canonical SENS artifact consumer, FFI, integrated GUI/TUI, persistence/image restore, and physical-hardware graduation.",
    "paths": [
      "docs/LISP-MACHINE-IMPLEMENTATION-STEP1.uk.md",
      "docs/IMPLEMENTATION-PLAN.md",
      "docs/BOOTSTRAP-PLAN.md",
      "docs/LISP-MACHINE-FEATURE-RESEARCH.md",
      "tasks.lisp",
      "README.md"
    ]
  }
}

def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in SPECS:
        print("RESULT: FAIL invalid_agent_id")
        return 2
    agent = sys.argv[1]
    spec = SPECS[agent]
    inventory = {}
    for item in spec["paths"]:
        path = ROOT / item
        entry = {"present": path.is_file()}
        if path.is_file():
            entry["size_bytes"] = path.stat().st_size
            entry["sha256"] = sha256(path)
        inventory[item] = entry
    missing = [path for path, item in inventory.items() if not item["present"]]
    report = {
        "schema": "wsm-os-lisp/readiness-inventory/1",
        "agent": agent,
        "topic": spec["title"],
        "assessment": spec["assessment"],
        "inventory": inventory,
        "missing_paths": missing,
        "limitation": "Static repository inventory only. File presence and committed transcripts do not independently establish current runtime behavior.",
        "gate_result": "PASS",
    }
    output_dir = ROOT / "evidence" / "lisp-machine-audit"
    output_dir.mkdir(parents=True, exist_ok=True)
    output = output_dir / f"{agent}.json"
    encoded = (json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8")
    output.write_bytes(encoded)
    digest = hashlib.sha256(encoded).hexdigest()
    (output_dir / f"{agent}.digest").write_text(
        f"{digest}  evidence/lisp-machine-audit/{agent}.json\n",
        encoding="ascii",
    )
    print(f"AGENT={agent} TOPIC={spec['title']}")
    print(f"ASSESSMENT={spec['assessment']}")
    print(f"MISSING_PATHS={len(missing)}")
    print(f"EVIDENCE_SHA256={digest}")
    print("RESULT: PASS")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
