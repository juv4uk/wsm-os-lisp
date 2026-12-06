# CML-produced root maps consumed by the WSM x86 runtime

Status: **bounded producer-to-consumer QEMU witness**.

Layer: compiler/runtime mechanism only. Semantic authority: none.

## Purpose

The WSM runtime already has a fail-closed consumer for the wire-v1 GC root-map record and the link-resolved return-PC table. Earlier QEMU fixtures were hand-written assembly, so they proved the runtime consumer but not the actual compiler producer.

This witness closes that seam for one deliberately narrow CML allocator family:

`emit_quoted` → three `wsm_cons` calls → `quote-bounded` root certificates.

The source projection is:

```lisp
(quote (A B C))
```

## Reproducible inputs

- CML: `004362ea3dbda8a0d2f73eb69c5b7ae43e07a609` (same pin as `contracts/cml.lock`)
- SENS submodule: `d0787a40fcea36501747732aa61b6de19fe29c70`
- target ABI: `b2176f95e1965d6c3c425dd42bde95958d5d4469`, ABI v11
- WSM linker `.text` base: `0x100000`

The Rust harness calls the public CML parser, lowerer, and `X86FreestandingBackend::compile_program_with_metadata`, then obtains the compiler-owned manifest and calls `assembly_with_gc_root_pc_bindings()`. No handwritten CML root record or return PC is supplied.

## Wire bridge

The current WSM consumer wire-v1 accepts at most two rewriteable stack offsets per record and has a fixed 32-byte record. The chosen CML `quote-bounded` records fit that existing boundary: each has exactly one tail slot and the two admitted call registers `%rsi/%rdx`.

The packer:
1. parses the actual `CML_GC_ROOT_MAP_V1` emitted by CML;
2. rejects anything other than exactly three unique `quote-bounded` `wsm_cons` sites with one in-frame stack root and `%rsi/%rdx`;
3. serializes those unchanged locations into the existing WSM `GCRM-v1` payload;
4. exposes the compiler-emitted `.wsm_gc_root_pc_bind` table and preserves its relocation expressions;
5. adds a small WSM entry wrapper that registers the payload, executes the generated CML program, and asserts three certified allocator captures.

The assembler object intentionally does not need to retain the local `.Lgc_return_N` names in its symbol table. The witness instead checks three `R_X86_64_64` relocations in `.rela.wsm_gc_root_pc_bind`, and requires each relocation addend to equal the matching `wsm_cons` `R_X86_64_PLT32` call relocation offset plus four bytes (the x86 rel32 displacement width). The linker resolves those relocation records into final PCs in the real WSM kernel ELF. The image-builder and QEMU steps run with `wsm-os-lisp` as their working directory because `entry.s` resolves the checked-in `src/bootloader-config.bin` include relative to that repository root. At allocator entry, the existing runtime classifies the actual call-site PC and allocator kind. A mismatch, absent label or malformed payload follows the existing fail-closed path.

## Expected evidence

A passing run must prove:
- CML emitted exactly three quote-root records, IDs 0–2;
- the final ELF contains exactly three unique linked PCs;
- WSM QEMU reports the CML program's value `(sym1 . (sym2 . (sym3 . nil)))`;
- runtime observation reports all three actual allocation sites as `CERTIFIED`, with one stack-tail root at the final site.

## Explicit non-claims

- No mark/sweep, free-list, moving collector or reclamation is executed.
- No allocation-time GC or OOM behavior is changed.
- This is not a proof for all allocator owners, all nested/lexical contexts, arbitrary closures, startup allocation or every native frame.
- The wire bridge is a bounded adapter to the existing WSM research wire-v1 consumer, not final ABI ratification.
- No SENS language meaning or identity is introduced by safepoints, return PCs, site IDs or wire records.

Run: `CML-produced GC roots consumed by WSM QEMU` in `.github/workflows/cml-gc-root-producer-consumer.yml`.
