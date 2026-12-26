# no_std tri-colour heap foundation

**Status:** mechanism prototype in `crates/wsm-core/src/heap.rs`; not connected to the production evaluator or bare-metal assembly allocator.

**Scope:** `wsm-os-lisp#60` (collector mechanism), with the exact-root dependency tracked by `wsm-os-lisp#61` and the SENS reachability contract in `juv4uk/sens/docs/gc-reachability-contract.md`.

## What this change provides

The new Rust module is allocation-free and `#![no_std]` compatible. The caller supplies both the slot array and the mark worklist. The heap therefore has no repository-wide 512-slot constant and does not request memory from a host allocator.

The mechanism includes:

- `ObjectId { slot, generation }` handles; fields are private and handles are issued by allocation;
- a non-moving `HeapSlot` store with White, Gray and Black mark states;
- an explicit `Edge` representation, with immediate values excluded from tracing;
- an iterative Pair child visitor;
- an exact, caller-declared root list;
- a caller-owned worklist, bounded by the supplied slot capacity;
- a free-list for reuse after sweep;
- generation increments on reclamation, with permanent retirement instead of generation wrap;
- allocation on OOM → collection only for a certified root state → one allocation retry;
- deterministic OOM when no reclaimable capacity remains or collection is not permitted.

## Current managed representation inventory

| Representation | Storage in this slice | Root / child rule | Status |
|---|---|---|---|
| Pair | `Object::Pair` in caller-owned slots | `car` and `cdr` are visited when they contain `Edge::Reference` | Implemented and unit-tested |
| Immediate value | `Edge::Immediate` | No heap edge | Implemented |
| Closure descriptor | Existing assembly descriptor in `src/entry.s` | Its `env` field needs a complete environment visitor and exact roots | Not admitted to this Rust heap |
| Environment / frame | No corresponding managed type in this module | Bindings and parent edge require an explicit visitor | Not admitted |
| Boxed Rational / exact values | Separate ABI v11 boxed-value mechanism | Must follow the existing boxed-object contract and coordinate with the boxed-runtime work | Not admitted |
| Symbols, capabilities, host handles | Existing ABI-specific/static or externally owned representations | Never guessed to be heap pointers; explicit ownership remains required | Not admitted |

This table is intentionally narrow. It does not claim that the Rust Pair heap is the same storage as the assembly runtime's 4096-cell heap or 1024-entry closure arena.

## Root contract

`RootState` distinguishes four cases:

- `Certified(&[ObjectId])`: the supplied list is the complete live root set for this collection point;
- `CertifiedEmpty`: the caller explicitly proves that the root set is empty;
- `NotSafepoint`: the caller has not proved root completeness; collection is not attempted;
- `Invalid`: root metadata is contradictory or malformed; allocation fails closed.

A missing map is never treated as an empty map. Invalid child handles abort marking before sweep, so malformed graphs do not cause reclamation.

The module currently accepts explicit roots from its caller. It does not discover Rust registers, native stack slots, CML frames, assembly registers, global definitions, or closure environments. The safepoint-capture and root-map wire witnesses prove metadata handling at the allocator boundary, but they do not yet prove compiler-produced complete roots for every live value.

## Execution boundary

This module is not called by `evaluate()`, `wsm_cons`, or `wsm_closure_new`. The existing x86-64 runtime still uses its tagged-word ABI, pointer-shaped cons values, separate closure arena, and structured OOM path.

Do not replace that OOM path until #61 provides a complete compiler/runtime root protocol and each managed representation has an exact child visitor. In particular, the existing `CML_GC_ROOT_MAP_V1` wire fixtures are hand-written mechanism witnesses; they are not proof that current CML emits complete maps.

## Required local checks

```sh
cargo fmt --check --package wsm-core
cargo test --locked -p wsm-core --lib
cargo clippy --locked -p wsm-core --lib -- -D warnings
cargo check --locked -p wsm-core --lib --target x86_64-unknown-none
python3 scripts/research-gc-mark-sweep-arena.py
```

The Rust tests cover reachable and unreachable graphs, rooted and unrooted cycles, iterative traversal of a 1024-object chain, slot reuse, stale-generation rejection, invalid child references, inadequate worklists, certified and uncertified OOM paths, and generation exhaustion.

## Next blockers before production activation

1. Complete #61: have CML emit and WSM consume exact roots for every permitted allocation safepoint, including values held in stack slots and registers.
2. Add and prove child visitors for each representation actually admitted to the machine heap, including closure/environment edges and any boxed values that are made reclaimable.
3. Decide and witness the exact relationship between this Rust storage model and the current assembly tagged-pointer ABI; do not reinterpret pointer words as `ObjectId` implicitly.
4. Integrate collection at an approved safepoint in the real allocator, then add QEMU witnesses for survival, reclamation, reuse, malformed roots, and structured OOM.
5. Keep ASM/Pascal FPC parity and the existing QEMU boot transcript unchanged until a separately reviewed ABI migration proves otherwise.

**Invariant:** collection preserves reachability; it does not define SENS meaning, expose GC metadata to Lisp programs, or control explicit host-resource lifetimes.
