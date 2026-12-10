# NVDRIVER_REFERENCE — Observation Layer

**Repository**: `wsm-os-lisp`  
**Directory**: `NVDRIVER_REFERENCE/`  
**Purpose**: External reference layer documenting nvdriver findings without implying GP107 support or compatibility.

> **Do not use** this directory as proof of GP107 driver support. All GP107 evidence states remain `NOT_VERIFIED` until independent GP107 witnesses are produced.

---

## Mission Statement

This observation layer systematically documents nvdriver (https://github.com/nvdriver/nvdriver) findings as an external reference for the `gp107-nvidia-re` project. It:

- Records exact nvdriver versions, commits, and artifact identities
- Documents architectural separation between GP107 and other GPU families (GP104, GP102, AD107)
- Creates comparative analysis between nvdriver and the gp107-nvidia-re REA corpus
- Maintains strict evidence state boundaries (`NOT_VERIFIED`, `OFFLINE_ORACLE_PASS`, etc.)
- Provides a framework for GP107-specific oracle and comparator tooling
- Ensures no cross-contamination of SHA values, versions, or conclusions

**Key Philosophy**: `NVDRIVER_REFERENCE` is an observation layer, not a provenance source. It answers "what does nvdriver claim?" but never "gp107 supports X because nvdriver says so."

---

## Current Contents

| File | Description | Verification State |
|------|-------------|-------------------|
| `manifest.json` | Central manifest with nvdriver metadata, artifact list, GP107 identity, evidence levels | `PENDING` — metadata loaded; artifact SHA-256 must be loaded from actual modules |
| `nvdriver-vs-gp107-comparison.md` | Comprehensive comparison of nvdriver vs GP107 across all domains | `PENDING` — all states `NOT_VERIFIED`/`PENDING` per evidence levels |
| `pre-gsp-acr-pmu-comparison.md` | Pre-GSP/ACR/PMU comparison nvdriver vs GP107 | `PENDING` — HBM2 params NOT APPLICABLE to GP107 GDDR5 |
| `uvm-structure-comparison.md` | UVM structure comparison (mutex, spinlock, ioctl) nvdriver vs GP107 REA | `PENDING` — layouts from actual GP107 .ko BTF not yet extracted |
| `oracle-infrastructure-comparison.md` | Oracle tools comparison (what adapts, what doesn't) | `PENDING` — import allowlist adaptable; most items NOT portable |
| `pre-gsp-acr-pmu-results-table.md` | Results table with explicit PENDING/NOT_APPLICABLE states | `PENDING` — all states pending GP107-specific analysis |
| `gp107-identity-verification.md` | GP107 identity verification document (PCI IDs, VBIOS, etc.) | `NOT_VERIFIED` — requires actual hardware readout |
| `comparator-framework.md` | Comparator tool design (MATCH/PARTIAL_MATCH/MISMATCH output) | `PENDING` — skeleton not yet implemented as executable script |
| `acceptance-gates.md` | 8 acceptance gates for NVDRIVER_REFERENCE integration | `PASS` (gates 2,3,8) / `NOT_STARTED` (others) |
| `README.md` | This file — overview of the entire observation layer | `PASS` |

---

## Evidence Levels (from manifest.json)

| Level | State | Justification |
|-------|-------|---------------|
| `nvdriver_gp107` | `NOT_VERIFIED` | No GP107-specific hardware witness |
| `offline_oracle_pass` | `PENDING` | Comparison possible but not GP107-verified |
| `boot_witness_pass` | `NOT_APPLICABLE` | No GP107 hardware booted |
| `feature_witness_pass` | `PENDING` | Structure comparison pending |
| `rt_witness_pass` | `NOT_VERIFIED` | No PREEMPT_RT testing performed |
| `cuda_parity_77_77` | `NOT_GP107` | AD107 (RTX 4060) results only |
| `uvm_76_76_crc` | `NOT_FUNCTIONAL` | CRC ≠ ioctl parity |
| `validate_all_119_119` | `MOCK_GV100_DIFF` | GV100-specific, not GP107 |
| `preempt_rt` | `HARDENING != REALTIME` | IBT/SLS/BTI/PAC ≠ PREEMPT_RT witness |

---

## Architectural Separation (Critical)

| Target | Chip | Architecture | Evidence State |
|--------|------|-------------|----------------|
| **GTX 1050 Ti (this investigation)** | GP107 | Pascal | `NOT_VERIFIED` |
| AD107 (RTX 4060) | AD107 | Ada Lovelace | ❌ Not GP107; 77/77 CUDA parity is AD107-only |
| GP104 (GTX 1070/1080 Ti) | GP104 | Pascal | Separate die; results NOT applicable to GP107 |

> **Key**: Do not conflate GP107 with GP104 or AD107. Each is a separate die with different silicon, memory controllers, and firmware interfaces.

---

## What This Layer Provides

### 1. Exact nvdriver Metadata
- Repository URL: `https://github.com/nvdriver/nvdriver`
- Version: `0.2.0`
- Release date: `2026-12-01`
- License: `MIT`
- DKMS config with all 4 primary modules + 2 bridge modules
- All artifact SHA-256 set to `NOT_LOADED` with justification (must be loaded from actual built modules)

### 2. Architectural Isolation
- Explicit separation of GP107 (GTX 1050 Ti) from GP104 (GTX 1070/1080 Ti) and AD107 (RTX 4060)
- Documentation that 77/77 CUDA parity is AD107-only, not GP107
- Documentation that 76/76 UVM CRC is version-specific, not functional

### 3. Comparative Analysis
- Side-by-side comparison of nvdriver claims vs gp107-ninja-re REA corpus
- Evidence state tracking for each comparison category
- Clear documentation of what adapts and what doesn't

### 4. Comparator Framework Design
- Planned tool that reads REA corpus + nvdriver manifest
- Produces deterministic `MATCH`/`PARTIAL_MATCH`/`MISMATCH` output
- Maintains evidence provenance in every result
- **Never** auto-upgrades GP107 evidence states

### 5. Acceptance Gates
- 8 gates that must pass before any GP107 state upgrade
- Gates 2 (provenance) and 3 (REA evidence) already pass
- Gates 1 (identity), 4 (firmware), 5 (UVM), 7 (automation) need work
- Gate 8 (integrity) passes — no cross-contamination

### 6. What This Layer Does NOT Do

- ❌ Imply GP107 driver support or compatibility
- ❌ Auto-port nvdriver results to GP107
- ❌ Upgrade GP107 evidence states without independent witnesses
- ❌ Conflate GPU families (GP107 ≠ GP104 ≠ AD107)
- ❌ Claim PREEMPT_RT compatibility based on hardening features
- ❌ Provide functional UVM parity for GP107 (CRC only)
- ❌ Replace independent gp107-ninja-re oracle infrastructure

---

## Integration with gp107-ninja-re

The `NVDRIVER_REFERENCE` layer is designed to work **alongside** (not replace) the gp107-ninja-re project:

1. **REA corpus remains independent** — all gp107-ninja-re evidence stays in its own directory
2. **Comparator enables analysis** — human uses comparator output to inform decisions, not auto-upgrade
3. **Gates provide guardrails** — 8 gates ensure proper integration without cross-contamination
4. **Evidence states tracked separately** — gp107-ninja-re has its own `NOT_VERIFIED`/`PENDING` states; NVDRIVER_REFERENCE has its own
5. **Human in the loop** — all evidence level upgrades require human review after gate passage

---

## Next Engineering Tasks (from acceptance-gates.md)

| Priority | Task | Gate |
|----------|------|------|
| High | Verify GP107 actual GPU identity (PCI ID, VBIOS) from hardware | Gate 1 |
| High | Extract GP107 BTF dump and document `uvm_mutex_t`/`uvm_spinlock_irqsave_t` layouts | Gate 5 |
| Medium | Implement comparator Python script with unit tests | Gate 7 |
| Medium | Document GP107 firmware extraction method from stock 580.178.04 | Gate 4 |
| Medium | Map all adaptable/non-adaptable nvdriver oracle items for GP107 | Gate 6 |
| Low | Create GP107-specific oracle baseline (import allowlist, CRC table) | Gate 6 |
| Low | Build GP107 PREEMPT_RT witness (separate from hardening) | Not in gates (separate project) |

---

## License

The `NVDRIVER_REFERENCE` directory is distributed under the same terms as the parent repository (`wsm-os-lisp`). The nvdriver references are for observation only; see https://github.com/nvdriver/nvdriver for license terms.

> **Do not** use this directory to claim GP107 driver support. All GP107 evidence states are `NOT_VERIFIED` until independent witnesses are produced.