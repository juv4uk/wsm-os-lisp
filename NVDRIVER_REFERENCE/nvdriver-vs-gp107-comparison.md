# NVDRIVER vs GP107 Comparative Analysis

**Purpose**: External reference comparison only. Does not imply GP107 support or compatibility.
**Created**: 2026-12-11
**Verification State**: See manifest.json evidence_levels

## 1. GPU Identity Separation

| Target | Chip | Architecture | Notes |
|--------|------|-------------|-------|
| **GP107 (GTX 1050 Ti)** | GP107 | Pascal | **Primary investigation target** |
| AD107 (RTX 4060) | AD107 | Ada Lovelace | Results NOT applicable to GP107 |
| GP104 (GTX 1070/1080 Ti) | GP104 | Pascal | Separate die; results NOT applicable to GP107 |

> **Critical**: 77/77 CUDA parity reported by nvdriver is for **AD107 (RTX 4060)**, not GP107 (GTX 1050 Ti). Do not conflate.

## 2. CUDA Parity Results

| Metric | nvdriver Report | Applicable GPU | GP107 Status |
|--------|-----------------|----------------|--------------|
| 77/77 CUDA Parity Suite | RTX 4060 (AD107) | AD107 | ❌ NOT GP107 |
| 73/73 UVM ioctl checks | Version-specific | Version-specific | ❓ PENDING GP107 |
| 76/76 CRC symbol checks | CONFIG_MODVERSIONS | Version-specific | ❌ NOT functional (CRC ≠ ioctl) |

## 3. UVM Structure Comparison

### A. ABI/CRC Compatibility

| Check | nvdriver | GP107 REA Status | Notes |
|-------|----------|-----------------|-------|
| CONFIG_MODVERSIONS CRC match | 76/76 reported | PENDING verification | CRC pass ≠ functional UVM compatibility |
| Exported symbol consistency | Version-specific | PENDING | Requires GP107-specific analysis |
| Module version tag alignment | nvdriver 0.2.0 | PENDING | Different binary baseline |

### B. Functional Compatibility

| Check | nvdriver | GP107 REA Status | Notes |
|-------|----------|-----------------|-------|
| uvm_gpu_retain_by_uuid | mutex_lock @ 0x0801e996 | PENDING GP107 analysis | Function exists in both, params may differ |
| mutex_init_generic | present in init paths | PENDING | Layout/size may differ per version |
| uvm_mutex_t fields | uvm_global+0x28 = parent_gpus[32] | PENDING | BTF layout version-specific |
| uvem_spinlock_irqsave_t | gpu_table_lock at +0x08 | PENDING | Requires GP107 BTF dump |

### C. Evidence States

| Evidence Type | nvdriver Claim | GP107 REA State |
|--------------|----------------|-----------------|
| UVM functional parity | Not claimed for GP107 | `FEATURE_WITNESS_PASS: PENDING` |
| CRC/ABI compatibility | 76/76 symbols | `OFFLINE_ORACLE_PASS: PENDING` (with version locks) |
| ioctl behavior parity | Not claimed | `NOT_VERIFIED` |

## 4. Pre-GSP / ACR / PMU Research

| Topic | nvdriver Status | GP107 REA Status | Porting Notes |
|-------|-----------------|------------------|---------------|
| Pre-GSP initialization | Waves 6-9 documented in HANDOFF.md | PENDING GP107-specific analysis | Do not auto-port; analyze GP107 firmware independently |
| ACR (Async Copy Rectangle) | documented per-gen | PENDING | GP107-specific ACR algorithm may differ |
| PMU (Power Management Unit) | per-family implementations | PENDING | Do not reuse GV100/AD107 PMU code for GP107 |
| Falcon firmware | mentioned in HANDOFF | PENDING | Requires GP107 firmware extraction independently |
| VRAM sizing | Maxwell/Pascal/Ada per-chunk | PENDING | GP107 VRAM layout must be derived from GP107 binary |

## 5. Oracle Infrastructure Comparison

| nvdriver Tool | GP107 Adaptation | Status |
|--------------|------------------|--------|
| `tools/oracle_gmc_*.py` | nvkv/GMC-specific; requires GP107 oracle | External reference only |
| `validate_all.sh` | GV100/AD107/GP104-specific gates | Not portable to GP107 without rewrite |
| `check_kernel_module.py` | IBT/SLS/BTI/PAC checks | Security features ≠ GP107 validation gates |
| `mock_gv100_diff.py` | GV100 comparison only | ❌ NOT GP107 |
| `test_gate_cases.py` | 18/18 cases for nvdriver | nvdriver-specific; not GP107 gates |
| `oracle_live_runtime_wiring.py` | Live runtime wiring for GV100 | ❌ NOT GP107 |

## 6. Validation Gates Comparison

| Gate | nvdriver | GP107 REA Required |
|------|----------|------------------|
| `18/18 test_gate_cases.py` | Passes (nvdriver) | ❓ PENDING GP107 gate definition |
| `30/30 validate_all.sh` | Passes (nvdriver, mock_gv100_diff) | ❌ NOT GP107 (uses mock_gv100_diff.py) |
| `119/119` core tests | Passes (nvdriver workspace) | ❓ PENDING GP107 equivalent |
| `76/76` UVM tests | Passes (nvdriver) | ❓ PENDING GP107 UVM gate |
| `1/1` modeset | Passes (nvdriver) | ❓ PENDING GP107 modeset gate |
| `10/10` kernel ABI | Passes (largest_stack: 1000/1016) | ❓ PENDING GP107 ABI gate |

## 7. PREEMPT_RT and Kernel Hardening

| Feature | nvdriver | GP107 REA Status |
|---------|----------|-----------------|
| IBT (Indirect Branch Tracking) | Enabled via `-C jump-tables=no` | Kernel hardening ≠ PREEMPT_RT |
| SLS (Stack Light Switch) | Enabled | ❌ Not PREEMPT_RT witness |
| kCFI (Control Flow Integrity) | Enabled | ❌ Not PREEMPT_RT witness |
| BTI (Branch Target Identification) | Enabled (ARM64) | ❌ Not PREEMPT_RT witness |
| PAC (Pointer Authentication) | Enabled (ARM64) | ❌ Not PREEMPT_RT witness |
| FUNCTION_ALIGNMENT_16B | Enforced | ❌ Not PREEMPT_RT witness |
| `largest_stack: 1000/1016` | Measured | ❌ Stack size ≠ real-time latency |
| Worst-case latency measurement | Not reported | `RT_WITNESS_PASS: NOT_VERIFIED` |
| PREEMPT_RT patch testing | Not performed | `RT_WITNESS_PASS: NOT_VERIFIED` |

> **Key**: Kernel hardening (IBT/SLS/BTI/PAC) improves security but does **not** guarantee PREEMPT_RT real-time behavior. Measured stack frames ≠ worst-case latency.

## 8. Summary of Evidence States

| Category | State | Justification |
|----------|-------|---------------|
| GP107 Support | `NOT_VERIFIED` | No GP107-specific hardware witness |
| Offline Oracle | `PENDING` | Comparison possible but not GP107-verified |
| Boot Witness | `NOT_APPLICABLE` | No GP107 hardware booted |
| Feature Witness | `PENDING` | Structure comparison pending |
| RT Witness | `NOT_VERIFIED` | No PREEMPT_RT testing performed |
| CUDA 77/77 | `NOT_GP107` | AD107 results only |
| UVM 76/76 CRC | `NOT_FUNCTIONAL` | CRC ≠ ioctl parity |
| Validate All 119/119 | `MOCK_GV100_DIFF` | GV100-specific, not GP107 |
| PREEMPT_RT | `NOT_VERIFIED` | Hardening ≠ realtime |

## 9. Recommendations for gp107-nvidia-re

1. **Do not auto-port nvdriver results** to GP107 without independent GP107 witnesses
2. **Create GP107-specific oracle checks** based on actual GP107 binary analysis
3. **Separate architectural levels** in all documentation and evidence
4. **Document CRC vs functional** UVM compatibility distinctly
5. **Treat PREEMPT_RT hardening** as security features, not real-time guarantees
6. **Use NVDRIVER_REFERENCE** as external reference layer only, not as proof of GP107 support
7. **Build GP107-specific evidence** before upgrading any evidence level

## 10. Next Engineering Tasks (gp107-nvidia-re)

1. Verify actual GPU chip (PCI ID `10de:1c80` or `10de:1c82` or other)
2. Extract and analyze GP107 BTF dump (`uvm_mutex_t`, `uvm_spinlock_irqsave_t` fields)
3. Create GP107-specific UVM ioctl parity checks (not CRC)
4. Document GP107 Pre-GSP/ACR/PMU from actual hardware/firmware
5. Create GP107 PREEMPT_RT witness (separate from nvdriver hardening)
6. Upgrade evidence levels only after Gates 1-7 are passed

---
*This comparison table is an external reference layer (NVDRIVER_REFERENCE). It does not modify or replace any gp107-nvidia-re evidence. All evidence states remain `NOT_VERIFIED` until GP107-specific witnesses are produced.*