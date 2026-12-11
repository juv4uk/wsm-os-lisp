# Lisp Machine: implementation step 1 — status and boundaries

**Scope:** first hosted Free Pascal vertical slice under `src/lisp/`.  
**Authority:** SENS Contract 12.0 remains the only source of SENS language semantics.  
**Status at this commit:** FPC 3.3.1 compilation has been added to hosted CI; do not consider the new `src/lisp` units compiled until the run for the commit adding the gate has completed successfully.

## Modules and their responsibilities

| Module | Responsibility | Explicit limitation |
|---|---|---|
| `uheap.pas` | Fixed-size cons-cell arena, opaque handles, lock markers and compaction. | Not a general variable-size allocator. Current self-test diagnostics use `SysUtils`; this hosted code is not yet a freestanding kernel allocator. Lock/compaction interactions require explicit tests before runtime use. |
| `ulisp_core.pas` | Local tagged values, symbol interning, cons, reader/printer, a bounded Lisp evaluator and closures. | This is an experimental Lisp bootstrap subset. It is not the SENS reader, evaluator, T5M decoder or Contract 12.0 implementation. |
| `region.pas` | Half-open horizontal scanline runs with union/intersection/difference/xor. | Current representation stores runs per scanline; no band coalescing/performance claim. |
| `surface.pas` | Borrowed pixel surface and clipped software drawing. | Its colour word ordering is local to this module; the GOP descriptor/format adapter is a separate integration task. |
| `view.pas` | Fixed-size view tree, sibling Z order, hit testing and visible regions. | No complete pointer-capture, keyboard bubbling or parent-clipped child compositor yet. |
| `desktop.pas` | Focus, menu owner, dirty tracking, event dispatch and repaint callback. | The current module is a model, not an interrupt-driven desktop. Menu painting and drag lifecycle remain to be wired and verified. |
| `ulisp_ffi.pas` | Internal Lisp-callable bridge to view/region/surface functions through opaque numeric IDs. | Its 27-name string table is a local Lisp bridge. It is **not** a SENS binary function table, not a T5M ABI and not proof of `.sens` execution. |

## Verification gates

The hosted GUI Pascal workflow runs four different forms of evidence:

1. Independent Python reference for the Lisp core.
2. FPC 3.3.1 build and execution of `ulisp_test.pas` (heap + core).
3. FPC 3.3.1 build and execution of `ulisp_ffi_test.pas` (region + surface + view + desktop + bridge).
4. Existing GUI region/menu/heap/window and GOP-surface tests.

The separate `ulisp_ffi_ref.py` currently imports `verify_region`, `verify_view`, and `verify_desktop`; those modules are not present in the committed tree. Its Python run is therefore **deferred** rather than repaired by aliasing unrelated reference files. The Pascal `FFISelfTest` remains the executable FFI test; independent Python parity for the bridge is still open.

Passing these tests establishes a hosted compiler/runtime slice only. It does not establish:
- UEFI/QEMU rendering into a real GOP descriptor;
- x86-64 target ABI or no-heap-runtime compatibility;
- a complete event queue, pointer capture or real mouse/keyboard interrupt path;
- a rendered menu bar;
- SENS Contract 12.0 semantic parity;
- a valid physical `.sens`/T5M → Lisp FFI binding.

## Integration boundary

The new code stays isolated in `src/lisp/`. It is not added to `src/runtime.s`, the UEFI entry, the Rust workspace, or the existing production build until the hosted FPC tests are green and the target ABI, ownership, and semantics boundaries are independently reviewed.

The global `GFiHook` and `GState` currently make the bridge a single-instance experiment. Do not treat it as a multi-machine service until ownership is moved into an explicit per-machine context.

## Reproducible local commands

```sh
python3 src/lisp/ulisp_ref.py
python3 src/lisp/ulisp_ffi_ref.py
./src/lisp/build_step1.sh
./src/lisp/build_step2.sh
```

Hosted CI compiles to a temporary output directory to avoid leaving generated `.ppu` or executables in the source tree.
