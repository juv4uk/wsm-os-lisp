# Oracle Infrastructure Comparison: nvdriver vs gp107-nvidia-re REA Corpus

**Purpose**: External reference comparison only. Does not imply GP107 support or automatic tool porting.
**Created**: 2026-12-11
**Verification State**: See manifest.json evidence_levels

## 1. nvdriver Oracle Tools Overview

| Tool | Purpose | Target GPU(s) | GP107 Adaptation Status |
|------|---------|---------------|------------------------|
| `tools/oracle_gmc_*.py` | GMCAPI oracle generation | GV100/GA10x/AD10x | `PENDING` — nvkv/GMC-specific; requires GP107 oracle rewrite |
| `validate_all.sh` | Multi-gate validation | GV100 (primary), AD107, GP104 | ❌ `mock_gv100_diff.py` subset only; not standalone GP107 gate |
| `check_kernel_module.py` | Kernel module hygiene | All targets | `PENDING` — IBT/SLS/BTI/PAC checks; security ≠ GP107 validation |
| `mock_gv100_diff.py` | GV100 binary diff | GV100 only | ❌ ❌ NOT GP107 (uses GV100 baseline) |
| `test_gate_cases.py` | 18 gate cases | nvdriver-specific | `PENDING` — nvdriver-specific; not GP107 gates |
| `oracle_live_runtime_wiring.py` | Live runtime wiring | GV100 | ❌ NOT GP107 |
| `tools/check_*.py` (60+ files) | Individual checks | Various | `PENDING` — each must be GP107-adapted individually |
| `tools/generate_*.py` (80+ files) | Profile/gate/oracle generation | nvdriver release pipeline | `PENDING` — pipeline-specific; not portable |
| `tools/driver_profile.py` | GMCAPI profile generation | Release-specific | `PENDING` — release-specific; not GP107-portable |
| `tools/gmc_facts.py` | Facts extraction from open-kernel | 580.178.04 tree | `PENDING` — tree-specific; not GP107-portable |
| `tools/gmc_keys.py` | Key extraction | 580.178.04 tree | `PENDING` — tree-specific; not GP107-portable |
| `tools/gmc_class_db.py` | Class database | 580.178.04 tree | `PENDING` — tree-specific; not GP107-portable |
| `tools/decode_rmapi_tables.py` | RM API tables decode | Open-kernel build | `PENDING` — open-kernel-specific; not GP107-portable |

## 2. REA Corpus Oracle Integration

| REA Evidence | nvdriver Tool Compatibility | GP107 Adaptation |
|-------------|----------------------------|------------------|
| `evidence-lazarus-nativeeval-g3-2/witness.json` | Lazarus physical D3 witness | `PENDING` — D3 mechanism comparison; separate from kernel UVM |
| `evidence/rust-lisp-machine/witness.json` | WSM Rust/WASI witness | `ADAPTABLE` — host/import allowlist may be reused; module_sha256 `b854ee7b...` |
| `evidence/rust-lisp-fresh-fpc/witness.json` | Fresh FPC compile gate | `PENDING` — FPC version-specific; not kernel |
| `evidence/rust-lisp-fpc-parity/witness.json` | Frozen FPC vs Rust parity | `PENDING` — parity across substrates; not GPU-specific |
| `evidence/rea-20261128/` (nvidia-uvm.ko) | N/A (nvdriver uses different code path) | `PENDING` — our nvidia-uvm.ko BTF and symbols need own oracle |
| `witness.json` (24 records, 19+5) | D3 mechanisms, D1/D3 values | `PENDING` — SENS D1/D3 mechanisms comparison; separate from GPU driver |
| Module SHA-256 `b854ee7b1a3ea7c1c0ea20908ffe544fd3a72e764d1a7a82c768f66331c29135` | Rust WASI core module | `ADAPTABLE` — host allowlist (`proc_exit`, `fd_write`, `args_sizes_get`, `args_get`) may be reused |

## 3. Comparison: nvdriver Oracles vs gp107-nvidia-re Oracles

| Aspect | nvdriver Oracles | gp107-nvidia-re Oracles | Adaptation Status |
|--------|------------------|------------------------|-------------------|
| **Binary baseline** | `nvidia_rs.ko` from nvdriver 0.2.0 | `nvidia-uvm.ko` (SHA: `81b21527...`) + `nvidia.ko` (SHA: `95c5fa5...`) | ❌ Different baselines; cannot directly compare |
| **Oracle schema** | Custom per-tool | `lazarus-native-d3-physical-witness/v1`, `wsm-rust-wasi-lisp-witness/1`, `wsm-rust-fpc-pinned-parity/1` | ❌ Different schemas; not portable |
| **Positive records** | Varies by tool | 19 positive + 5 negative (D3 mechanisms) | ❌ Different content; D3 vs GPU driver |
| **Negative records** | Varies | 5 negative (car/cdr arity, D3:001) | ❌ Different errors; arity vs GPU |
| **Exit code semantics** | exit=0 success, exit=1 fail-closed | exit=0 success, exit=1 SENS rejected, exit=2 Lazarus | ❌ Different error taxonomies |
| **stdout/stderr format** | Tool-specific | Byte-exact match for every pinned record | ❌ Format differs; not portable |
| **Import allowlist** | `proc_exit`, `fd_write`, `args_sizes_get`, `args_get` | Same 4 imports for WASI host | ✅ **Partially adaptable** — same 4 WASI syscalls |
| **Language contract** | `12.0` (SENS Contract) | `12.0` (SENS Contract) | ✅ Same contract version |
| **Core execution** | `no_std`, `no_alloc` | `no_std`, `no_alloc` (wsm-core) | ✅ Same memory model |
| **Host runtime** | wasmtime 51.0.0 | wasmtime (implied) | ✅ Same runtime family |
| **Evidence state reporting** | Per-tool status | `NOT_VERIFIED`/`OFFLINE_ORACLE_PASS`/`BOOT_WITNESS_PASS` etc. | `PENDING` — need unified state schema |

## 4. Portability Analysis: What Can Be Adapted

### ✅ Potentially Adaptable

| Item | Reason | Adaptation Required |
|------|--------|---------------------|
| WASI import allowlist (`proc_exit`, `fd_write`, `args_sizes_get`, `args_get`) | Same 4 syscalls in both targets | Reuse allowlist; verify GP107 module imports same set |
| SENS Contract `12.0` | Same semantic authority | Reuse contract level; do not conflate with GPU support |
| `no_std`/`no_alloc` memory model | Same embedded Rust constraints | Reuse memory model documentation |
| wasmtime host runtime | Same WebAssembly runtime family | Reuse host harness; verify command parity |

### ❌ NOT Portable (Do Not Adapt)

| Item | Reason | Required Action |
|------|--------|-----------------|
| `mock_gv100_diff.py` | GV100-specific binary diff | Create GP107-specific diff baseline from actual GP107 `.ko` |
| `oracle_gmc_*.py` | GMC/NVKV/GMCAPI-specific | Create GP107-specific oracle; do not reuse GMC tables |
| `mock_gv100` baseline | GV100 binary reference | Create GP107 binary baseline from actual GP107 `.ko` |
| `validate_all.sh` gates | GV100/AD107/GP104-specific | Create GP107-specific gate checks |
| `test_gate_cases.py` (18 cases) | nvdriver-specific | Define GP107-specific gate cases |
| `oracle_live_runtime_wiring.py` | GV100 live runtime | Create GP107 live runtime wiring (if applicable) |
| HANDOFF.md waves 6-9 content | GV100/GA10x/AD10x specific | Analyze GP107 Pre-GSP/ACR/PMU independently |
| 77/77 CUDA parity | AD107 (RTX 4060) only | Do not claim for GP107; document as AD107-only |
| 76/76 UVM CRC | Version-specific | Verify GP107 CRC independently; do not reuse |
| PREEMPT_RT hardening | IBT/SLS/BTI/PAC | Security ≠ real-time; create separate RT witness |

## 5. Required GP107-Specific Oracle Infrastructure

To build GP107-compatible oracle infrastructure, the following must be created:

1. **GP107 binary baseline** — SHA-256 of actual `nvidia-uvm.ko` and `nvidia.ko` from GTX 1050 Ti
2. **GP107 BTF dump** — `uvm_mutex_t`, `uvm_spinlock_irqsave_t` field layouts from actual `.ko`
3. **GP107 ioctl parity checklist** — list of UVM ioctls to verify on GP107
4. **GP107 D3 mechanism test cases** — adapted from lazarus nativeeval, specific to GP107
5. **GP107 import allowlist verification** — confirm 4 WASI syscalls work with GP107 module
6. **GP107 CRC table** — CONFIG_MODVERSIONS symbols for GP107 `.ko`, separate from nvdriver's
7. **GP107 gate checks** — 18/18 test_gate_cases.py equivalent for GP107, or justification why not needed
8. **GP107 PREEMPT_RT witness** — separate from nvdriver hardening; measure worst-case latency

## 6. Evidence State Summary for Oracle Infrastructure

| Category | State | Justification |
|----------|-------|---------------|
| GP107 oracle baseline | `NOT_VERIFIED` | No GP107-specific oracle baseline created |
| Tool adaptation | `PENDING` | Some items (import allowlist) adaptable; most NOT portable |
| Schema compatibility | `PENDING` | Need to map nvdriver oracles to REA schema or create new |
| Cross-project reuse | `NOT_VERIFIED` | No GP107 oracles currently reuse nvdriver oracles |
| Unified state schema | `PENDING` | Need to define `NOT_VERIFIED`/`OFFLINE_ORACLE_PASS` etc. for GP107 |

## 7. Engineering Recommendations

1. **Do not port nvdriver oracles directly** — create GP107-specific oracles from actual GP107 binary
2. **Keep import allowlist** (`proc_exit`, `fd_write`, `args_sizes_get`, `args_get`) — same 4 WASI syscalls are reusable
3. **Create GP107 binary baseline** — document SHA-256 of `nvidia-uvm.ko` and `nvidia.ko` from GTX 1050 Ti
4. **Map REA schemas** — determine how nvdriver oracle results map to `lazarus-native-d3-physical-witness/v1`, `wsm-rust-wasi-lisp-witness/1`, etc.
5. **Do not reuse `mock_gv100_diff.py`** — create GP107-specific diff baseline
6. **Do not reuse `validate_all.sh` gates** — create GP107-specific gate checks
7. **Maintain strict separation** — nvdriver oracles are for nvdriver GPUs; gp107-nvidia-re oracles are for GP107
8. **Document what IS adaptable** — import allowlist, contract version, memory model; document what is NOT

> **Final**: Oracle infrastructure states are `PENDING` for adaptable items and `NOT_VERIFIED` for non-portable items. Do not claim GP107 oracle support based on nvdriver tools. Build GP107-specific infrastructure from actual GP107 binary evidence.

## 8. Next Engineering Tasks

1. Create GP107 binary baseline (SHA-256 of `nvidia-uvm.ko` from GTX 1050 Ti)
2. Extract GP107 BTF dump and document `uvm_mutex_t`/`uvm_spinlock_irqsave_t` layouts
3. Create GP107 ioctl parity checklist (not CRC-based)
4. Adapt import allowlist for GP107 module (verify 4 WASI syscalls)
5. Define GP107 gate checks (or justify why nvdriver gates are sufficient/not needed)
6. Build GP107 PREEMPT_RT witness (separate from hardening)
7. Update manifest.json evidence levels based on actual GP107 progress

---
*This oracle infrastructure comparison is an external reference layer (NVDRIVER_REFERENCE). It does not modify or replace any gp107-ninja-re evidence. All evidence states remain `NOT_VERIFIED` until GP107-specific oracle infrastructure is built.*