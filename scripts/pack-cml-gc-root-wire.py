#!/usr/bin/env python3
"""Pack only real, pinned CML root records into the existing WSM wire-v1 ABI.

This is an integration fixture, not a collector. It fails closed if CML emits
any shape not representable by the current WSM consumer.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import struct
from pathlib import Path

MAGIC = 0x4752434D  # "GCRM"
WIRE_VERSION = 1
ENTRY_STRIDE = 32
PC_BASE = 0x100000  # src/linker.ld places the beginning of .text at 1 MiB


def parse_manifest(path: Path):
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0] != "CML_GC_ROOT_MAP_V1":
        raise SystemExit("unsupported/missing CML_GC_ROOT_MAP_V1 header")
    records = []
    required = {"id", "label", "allocator", "kind", "frame", "stack", "regs"}
    for line in lines[1:]:
        if not line:
            continue
        if not line.startswith("site "):
            raise SystemExit(f"invalid CML record line: {line!r}")
        fields = {}
        for token in line[5:].split():
            if "=" not in token:
                raise SystemExit(f"invalid CML token: {token!r}")
            key, value = token.split("=", 1)
            if key in fields:
                raise SystemExit(f"duplicate CML field: {key}")
            fields[key] = value
        if set(fields) != required:
            raise SystemExit(f"CML field set mismatch: {sorted(fields)}")
        def int_field(name):
            try:
                return int(fields[name], 10)
            except ValueError as exc:
                raise SystemExit(f"invalid integer {name}") from exc
        site_id = int_field("id")
        stack = () if fields["stack"] == "-" else tuple(int(x, 10) for x in fields["stack"].split(","))
        regs = () if fields["regs"] == "-" else tuple(fields["regs"].split(","))
        rec = {
            "id": site_id,
            "label": fields["label"],
            "allocator": fields["allocator"],
            "kind": fields["kind"],
            "frame": int_field("frame"),
            "stack": stack,
            "regs": regs,
        }
        records.append(rec)

    if len(records) != 2:
        raise SystemExit(f"expected exactly 2 SENS PairConstruct records, got {len(records)}")
    if [r["id"] for r in records] != [0, 1]:
        raise SystemExit("CML site IDs must be exactly 0,1")
    labels = set()
    for rec in records:
        if rec["label"] != f'.Lgc_return_{rec["id"]}' or rec["label"] in labels:
            raise SystemExit("CML root label identity is invalid or duplicated")
        labels.add(rec["label"])
        if rec["allocator"] != "wsm_cons" or rec["kind"] != "runtime-call-structured":
            raise SystemExit("only SENS-authorized PairConstruct wsm_cons records are admitted")
        if rec["frame"] <= 0 or rec["frame"] % 16:
            raise SystemExit("CML frame size must be a positive 16-byte multiple")
        if len(rec["stack"]) > 2:
            raise SystemExit("GCRM v1 admits at most two rewriteable stack roots")
        for off in rec["stack"]:
            if off < 0 or off % 8 or off + 8 > rec["frame"]:
                raise SystemExit("CML stack root is unaligned or outside its frame")
        if rec["regs"] != ("%rdx", "%rsi"):
            raise SystemExit("PairConstruct root registers must be exactly %rdx,%rsi")
    return records


def pack_wire(records) -> bytes:
    out = bytearray(struct.pack(
        "<IHHIIQQ", MAGIC, WIRE_VERSION, len(records), ENTRY_STRIDE, 0, PC_BASE, 0
    ))
    for rec in records:
        # WSM v1: bit0=%rsi, bit1=%rdx. No certified-empty records here.
        mask = (1 if "%rsi" in rec["regs"] else 0) | (2 if "%rdx" in rec["regs"] else 0)
        roots = list(rec["stack"]) + [0, 0]
        out.extend(struct.pack(
            "<IBBBBQIIQ",
            rec["id"], 1, mask, 0, len(rec["stack"]), rec["frame"],
            roots[0], roots[1], 0
        ))
    if len(out) != 32 + len(records) * ENTRY_STRIDE:
        raise SystemExit("internal wire-v1 packing length mismatch")
    return bytes(out)


def replace_once(text: str, old: str, new: str, what: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"expected exactly one {what}, found {count}")
    return text.replace(old, new, 1)


def make_combined_assembly(source_assembly: Path, wire_path: Path, records) -> str:
    asm = source_assembly.read_text(encoding="utf-8")
    asm = replace_once(asm, ".globl wsm_entry\n", ".globl cml_generated_gc_entry\n", "CML entry export")
    asm = replace_once(asm, ".type wsm_entry, @function\n", ".type cml_generated_gc_entry, @function\n", "CML entry type")
    asm = replace_once(asm, "wsm_entry:\n", "cml_generated_gc_entry:\n", "CML entry label")
    asm = replace_once(asm, ".size wsm_entry, .-wsm_entry", ".size cml_generated_gc_entry, .-cml_generated_gc_entry", "CML entry size")
    bind_section = '.section .wsm_gc_root_pc_bind,"a",@progbits\n'
    asm = replace_once(
        asm, bind_section,
        bind_section + ".globl __wsm_gc_pc_bind_start\n__wsm_gc_pc_bind_start:\n",
        "CML linker-binding section"
    )

    wire_abs = str(wire_path.resolve()).replace("\\", "\\\\").replace('"', '\\"')
    count = len(records)
    last_stack_count = len(records[-1]["stack"])
    wrapper = f"""
.section .rodata
.p2align 4
.globl __wsm_gc_root_wire_start
__wsm_gc_root_wire_start:
.incbin "{wire_abs}"
__wsm_gc_root_wire_end:

.section .text
.globl wsm_entry
.type wsm_entry, @function
wsm_entry:
    # Preserve the target context and keep System V call alignment.
    pushq %r12
    subq $16, %rsp
    movq %rdi, %r12

    # Register the actual CML-produced root records and the relocations emitted
    # by X86CompiledProgram::assembly_with_gc_root_pc_bindings().
    movq %r12, %rdi
    leaq __wsm_gc_root_wire_start(%rip), %rsi
    leaq __wsm_gc_pc_bind_start(%rip), %rdx
    movq ${count}, %rcx
    call wsm_gc_wire_register

    # Execute the untouched SENS-authorized CML program. Each PairConstruct
    # wsm_cons return PC must resolve to one of the just-registered maps.
    movq %r12, %rdi
    call cml_generated_gc_entry
    movq %rax, 0(%rsp)

    # Observe only: no mark, sweep, relocation, or allocator policy change.
    movq %r12, %rdi
    call wsm_gc_safepoint_state
    cmpl $1, %eax                       # GC_STATE_CERTIFIED
    jne .Lwsm_cml_gc_witness_fail
    movq %r12, %rdi
    call wsm_gc_safepoint_stack_count
    cmpl ${last_stack_count}, %eax      # exact final PairConstruct stack-root count
    jne .Lwsm_cml_gc_witness_fail
    movq %r12, %rdi
    call wsm_gc_safepoint_captures
    cmpq ${count}, %rax                # every CML safe point was classified
    jne .Lwsm_cml_gc_witness_fail

    movq 0(%rsp), %rax
    addq $16, %rsp
    popq %r12
    ret

.Lwsm_cml_gc_witness_fail:
    movq %r12, %rdi
    movl $4, %esi                       # ERR_ABI
    xorl %edx, %edx
    call wsm_fail
    ud2
.size wsm_entry, .-wsm_entry
"""
    return asm + "\n" + wrapper


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--assembly", required=True, type=Path)
    parser.add_argument("--wire", required=True, type=Path)
    parser.add_argument("--combined-assembly", required=True, type=Path)
    parser.add_argument("--metadata", required=True, type=Path)
    parser.add_argument("--cml-sha", required=True)
    parser.add_argument("--sens-sha", required=True)
    parser.add_argument("--target-sha", required=True)
    args = parser.parse_args()

    records = parse_manifest(args.manifest)
    wire = pack_wire(records)
    args.wire.parent.mkdir(parents=True, exist_ok=True)
    args.wire.write_bytes(wire)
    combined = make_combined_assembly(args.assembly, args.wire, records)
    args.combined_assembly.write_text(combined, encoding="utf-8")

    metadata = {
        "schema": "wsm-cml-gc-root-producer-qemu/1",
        "status": "pending-qemu",
        "source_projection": "canonical SENS D3 PairConstruct binary fixture",
        "cml_commit": args.cml_sha,
        "sens_submodule_commit": args.sens_sha,
        "target_abi_commit": args.target_sha,
        "target_abi_version": 11,
        "wire_schema": "GCRM-v1",
        "pc_base": PC_BASE,
        "producer": "SENS pinned compiler-export -> CML lower_current_sens_binary_projection -> X86FreestandingBackend",
        "records": [
            {
                "site_id": r["id"],
                "return_label": r["label"],
                "allocator": r["allocator"],
                "certificate_kind": r["kind"],
                "frame_bytes": r["frame"],
                "stack_offsets": list(r["stack"]),
                "register_roots": list(r["regs"]),
            }
            for r in records
        ],
        "expected_certified_allocations": len(records),
        "collector_enabled": False,
        "claims": [
            "canonical SENS PairConstruct source was admitted through the pinned verified compiler export",
            "CML-generated root manifest is packed without widening compiler-certified locations",
            "CML return-label relocations are linked into the real WSM kernel ELF",
            "WSM runtime registers the linked final-PC table and classifies each real wsm_cons call",
        ],
        "non_claims": [
            "no mark/sweep/free-list or moving collection",
            "no allocation-time reclamation or OOM replacement",
            "no completeness claim beyond the two PairConstruct sites in this fixture",
            "register-root rewrite/write-back for a moving collector is not proved by this observation",
            "no final GC section ABI ratification",
        ],
    }
    metadata["wire_sha256"] = hashlib.sha256(wire).hexdigest()
    metadata["assembly_sha256"] = hashlib.sha256(combined.encode()).hexdigest()
    args.metadata.parent.mkdir(parents=True, exist_ok=True)
    args.metadata.write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"PACK-CML-GC-ROOT-WIRE-PASS: {len(records)} records, {len(wire)} wire bytes")


if __name__ == "__main__":
    main()
