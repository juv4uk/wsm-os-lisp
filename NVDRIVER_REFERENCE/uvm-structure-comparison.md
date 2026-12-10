# UVM Structure Comparison: nvdriver vs GP107 REA Corpus

**Purpose**: External reference comparison only. Does not imply GP107 support or functional compatibility.
**Created**: 2026-12-11
**Verification State**: See manifest.json evidence_levels

## 1. ABI/CRC Compatibility vs Functional Compatibility

### A. CRC/Symbol Consistency (ABI-level)

| Check | nvdriver Report | Interpretation | GP107 REA Status |
|-------|-----------------|----------------|-----------------|
| 76/76 CONFIG_MODVERSIONS CRC match | Reported for nvdriver 0.2.0 | **CRC pass ≠ functional UVM compatibility** | `OFFLINE_ORACLE_PASS: PENDING` (with version locks) |
| Exported symbol CRC alignment | Version-specific | Requires exact binary match | `PENDING` — needs GP107 CRC verification |
| Module tag alignment | nvdriver 0.2.0 | Different baseline = different CRC space | `NOT_VERIFIED` for GP107 |

> **Critical**: 76/76 CRC tests passing in nvdriver does **not** mean 76/76 UVM ioctl calls work on GP107. These are separate evidence streams.

### B. Functional UVM Compatibility (ioctl-level)

| Check | nvdriver Status | GP107 REA Status | Notes |
|-------|-----------------|------------------|-------|
| uvm_gpu_retain_by_uuid | mutex_lock @ 0x0801e996 (nvdriver) | `FEATURE_WITNESS_PASS: PENDING` | Function exists; params/locks may differ per chip |
| mutex_init_generic | in init paths (nvdriver) | `PENDING` | Layout/size/fields version-specific |
| uvm_mutex_t full layout | uvm_global+0x28 = parent_gpus[32] (BTF) | `PENDING` | BTF layout from GP107 `.ko` not nvdriver's |
| uvem_spinlock_irqsave_t | gpu_table_lock at offset +0x08 (BTF) | `PENDING` | Requires GP107 BTF dump analysis |
| UVM ioctl parity | Not claimed for GP107 | `NOT_VERIFIED` | CRC ≠ functional; must test actual ioctls |
| CONFIG_MODVERSIONS alignment | 76/76 symbols | `OFFLINE_ORACLE_PASS: PENDING` | **Separate from** 73/73 ioctl checks |

### C. Evidence State Separation

| Evidence Type | nvdriver Claim | GP107 REA Correct State |
|--------------|----------------|------------------------|
| 76/76 CRC match | "UVM compatible" (misleading) | `OFFLINE_ORACLE_PASS: PENDING` (ABI only) |
| 73/73 UVM ioctl checks | Not separately reported | `FEATURE_WITNESS_PASS: PENDING` (functional) |
| CONFIG_MODVERSIONS CRC | Reported as "76/76 UVM" | **Incorrect**; should say "76/76 CRC symbols" |
| Functional UVM parity | Not claimed for GP107 | `NOT_VERIFIED` (requires GP107 ioctl testing) |

> **Key Distinction**: 
> - **CRC/ABI compatibility**: Symbol export consistency, CONFIG_MODVERSIONS tags
> - **Functional compatibility**: Actual ioctl behavior, object lifecycle, synchronization, error handling
> - **Never conflate**: "76/76 CRC pass" ≠ "76/76 UVM functional pass"

## 2. uvm_mutex_t Structure Comparison

| Field | nvdriver (reported) | GP107 REA Required | Status |
|-------|--------------------|-------------------|--------|
| Type size | 24 bytes (typical) | From GP107 `.ko` BTF | `PENDING` |
| Alignment | `__aligned__(64)` (at offset 190784) | From GP107 `.ko` BTF | `PENDING` |
| global_lock field | at +0x00 (first field) | From GP107 `.ko` BTF | `PENDING` |
| gpu_table_lock | `uvm_spinlock_irqsave_t` at +0x19f8 | From GP107 `.ko` BTF | `PENDING` |
| access_counters_enablement_lock | at +0x19f8 or similar | From GP107 `.ko` BTF | `PENDING` |
| access_counters_clear_tracker_lock | at +0x19e8 or similar | From GP107 `.ko` BTF | `PENDING` |
| instance_ptr_table_lock | `uvm_spinlock_t` at +0x19f8 | From GP107 `.ko` BTF | `PENDING` |
| smmu_lock | `uvm_mutex_t` at +0x19f8 | From GP107 `.ko` BTF | `PENDING` |
| device_p2p_lock | `__aligned__(64)` at +0x19f8 | From GP107 `.ko` BTF | `PENDING` |

> **Critical**: nvdriver's `uvm_mutex_t` layout is for specific driver version and GPU family. GP107's layout must be derived from **actual GP107 `.ko` BTF dump**, not assumed from nvdriver.

## 3. uvm_spinlock_irqsave_t Structure Comparison

| Field | nvdriver (reported) | GP107 REA Required | Status |
|-------|--------------------|-------------------|--------|
| Type size | 16 bytes (typical) | From GP107 `.ko` BTF | `PENDING` |
| gpu_table_lock | at offset +0x08 (from `btf-uvm-type-layout.txt`) | From GP107 `.ko` BTF; verify against our `b305ddcf...` or `ecd894b5...` SHA | `PENDING` |
| IRQ context | `irqsave` in type name | Expected in IRQ context | `PENDING` |
| Alignment | May have padding | From GP107 `.ko` BTF | `PENDING` |

> **Critical**: The BTF layout dump `evidence/rea-20261128/btf-uvm-type-layout.txt` (SHA: `ecd894b53d2d0f4b64480ca004d9c69a5e1d08ed36ecdb5a9f0ade8e935363cc` in current checkout, or `b305ddcf413cdf60c7675364dfde3b7c6c18d7231ee37b20ccfef5fe90008e51` referenced in docs/35) contains the authoritative layout. Do not assume nvdriver's layout matches.

## 4. UVM Ioctl Parity Comparison

| Ioctl | nvdriver Status | GP107 REA Required | Status |
|-------|-----------------|-------------------|--------|
| UVM interface registration | Class constructors (`0xb06f`, `0xc06f`, etc.) | From GP107 `.ko` exported symbols | `PENDING` |
| UVM event registration | `RegisterUvmEvents/DeRegisterUvmEvents` | From GP107 `.ko` | `PENDING` |
| L2 cache eviction | `uvm_gpu_retain_by_uuid` path | From GP107 `.ko` | `PENDING` |
| TLB fault handling | `PRI_FIFO_EMPTY` (#611) | From GP107 `.ko` | `PENDING` |
| GPU attachment tracking | `GPU_IS_IN_USE` / `attached_files` | From GP107 `.ko` | `PENDING` |
| Memory pool management | `system_memory_pool_retain_mb` | From GP107 `.ko` params | `PENDING` |
| Page pool trimming | `nv_rs_rmapi_trim_page_pools_on_client_close()` | From GP107 `.ko` exit path | `PENDING` |

> **Critical**: Each ioctl's behavior is GPU-family-specific. nvdriver's implementations are for specific chips (GV100, GA10x, AD10x). GP107 ioctl parity requires GP107-specific analysis.

## 5. Version-Specific Differences

| Differentiator | nvdriver 0.2.0 | GP107 REA Required | Impact |
|---------------|-----------------|-------------------|--------|
| Driver version | 0.2.0 | Exact version of GP107 `.ko` | `PENDING` — different versions have different layouts |
| Kernel version | Not pinned | Exact kernel version for GP107 | `PENDING` — syscall/kernel ABI affects ioctls |
| GPU chip | Various (GV100, GA10x, AD10x, GP107) | **GP107 only** | `CRITICAL` — do not mix chips |
| BTF layout | Per-family | Per-GP107-instance | `CRITICAL` — even within Pascal, layouts may differ |
| CONFIG_MODVERSIONS | 76/76 symbols | GP107-specific CRC table | `REQUIRED` — must verify GP107 CRC independently |
| UVM routes | Per-family | GP107-specific routes | `REQUIRED` — do not reuse from other families |

> **Critical**: Even within Pascal, GP107 (GTX 1050 Ti) may have different UVM structure than GP104 (GTX 1070) or GP102 (GTX 1080 Ti). Do not reuse layouts.

## 6. Evidence State Summary

| Category | State | Justification |
|----------|-------|---------------|
| uvm_mutex_t layout | `PENDING` | Must derive from GP107 `.ko` BTF; nvdriver layout is for other chips |
| uvm_spinlock_irqsave_t layout | `PENDING` | Must derive from GP107 `.ko` BTF; verify against our evidence SHA |
| Functional ioctl parity | `NOT_VERIFIED` | CRC ≠ ioctl; requires GP107-specific ioctl testing |
| CRC/ABI compatibility | `OFFLINE_ORACLE_PASS: PENDING` | Symbol CRC verification possible, but separate from functional |
| Version-specific alignment | `PENDING` | Must verify GP107 `.ko` version, not assume nvdriver's |
| Cross-chip reuse | `NOT_VERIFIED` | Do not reuse nvdriver layouts for GP107 without independent verification |

## 7. Engineering Recommendations

1. **Extract GP107 `.ko` BTF dump** — use REA tools to get authoritative `uvm_mutex_t` and `uvm_spinlock_irqsave_t` layouts
2. **Verify CRC table for GP107** — separate from nvdriver's 76/76; compute GP107's MODVERSIONS CRC table
3. **Document GP107 UVM ioctls** — list actual ioctl numbers, names, and expected behaviors from GP107 binary
4. **Create GP107 UVM ioctl parity tests** — based on actual GP107 behavior, not nvdriver templates
5. **Keep CRC and functional separate** — never report "76/76 UVM" when only CRC symbols are verified
6. **Maintain evidence separation** — CRC/ABI in one category, functional ioctl in another
7. **Keep NVDRIVER_REFERENCE as reference only** — do not upgrade GP107 evidence levels based on nvdriver structures for other chips

> **Final**: All UVM structure states remain `PENDING` until derived from actual GP107 binary evidence. Do not auto-port nvdriver layouts. Keep CRC and functional compatibility strictly separated in all documentation and gate checks.