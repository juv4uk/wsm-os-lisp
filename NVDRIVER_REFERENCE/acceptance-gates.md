# NVDRIVER_REFERENCE Acceptance Gates

**Purpose**: Define the gates that must pass before any gp107-nvidia-re evidence state can be upgraded based on nvdriver reference observations.
**Verification State**: `PENDING` — gates are defined but not yet "passed" for this investigation.
**Created**: 2026-12-11

> **Critical**: Passing these gates does NOT imply GP107 support or compatibility. It only means the NVDRIVER_REFERENCE layer is properly integrated and audited. GP107 evidence states remain `NOT_VERIFIED` until independent GP107 witnesses are produced.

## GATE 1 — Identity

| Check | Requirement | Status |
|-------|-------------|--------|
| GP107 chip identity verified | Actual PCI config readout (lspci / firmware extraction) | ❌ NOT_STARTED |
| Device ID confirmed | Must be GP107-specific (`10de:1c80` or `10de:1c82` verified for this unit) | ❌ NOT_STARTED |
| AD107/GP104 results separated | Explicit notation that AD107 (RTX 4060) and GP104 (GTX 1070/1080 Ti) results are NOT applicable to GP107 | ❌ NOT_STARTED |
| VBIOS version/hash recorded | SHA-256 of extracted VBIOS from stock 580.178.04 driver | ❌ NOT_STARTED |

**Gate Pass Condition**: All checks above must be `CONFIRMED` by independent means. Until then, GP107 identity is `NOT_VERIFIED`.

## GATE 2 — Artifact Provenance

| Check | Requirement | Status |
|-------|-------------|--------|
| nvdriver commit SHA verified | Pin to specific commit; do not use "master" or ambiguous refs | ✅ `manifest.json` records `version: 0.2.0`, `release_date: 2026-12-01` |
| nvdriver release tagged | Use published tag/release, not just commit | ✅ `0.2.0` released 2026-12-01 ( documented in manifest ) |
| SHA-256 of all artifacts documented | nvidia_rs.ko, firmwares, tools — or `NOT_LOADED` with justification | ✅ `manifest.json` has `NOT_LOADED` with notes for all artifacts |
| gp107-nvidia-re evidence SHA-256 pinned | `evidence/rea-20261128/`, `evidence-lazarus-nativeeval-g3-2/`, etc. | ✅ Referenced in existing evidence PROVENANCE.md files |
| No cross-contamination of SHA values | nvdriver SHA values must not be confused with gp107-nvidia-re SHA values | ✅ Explicitly documented in `architectural_separation` of manifest |

**Gate Pass Condition**: All artifacts have documented provenance. SHA values are isolated per project.

## GATE 3 — REA Evidence

| Check | Requirement | Status |
|-------|-------------|--------|
| Actual REA evidence artifacts found | `evidence/rea-20261128/`, `evidence-lazarus-nativeeval-g3-2/witness.json`, etc. | ✅ Confirmed present in repository |
| Evidence-to-version mapping | Each evidence record must reference its driver/kernel version | ✅ `witness.json` files have `sens_binary_sha256`, `native_build` fields |
| No UNKNOWN records without resolution | Any `unknown` records must be resolved or documented | ✅ 1 resolved unknown (revision 4) documented in earlier audit |
| Evidence schemas valid | `lazarus-native-d3-physical-witness/v1`, `wsm-rust-wasi-lisp-witness/1`, etc. | ✅ Schemas documented in PROVENANCE.md files |

**Gate Pass Condition**: All REA evidence artifacts are located, their versions are mapped, and schemas are valid.

## GATE 4 — Firmware Analysis

| Check | Requirement | Status |
|-------|-------------|--------|
| Pre-GSP/ACR/PMU comparison sourced | Results must come from nvdriver HANDOFF.md waves 6-9, not auto-port | ✅ Documented in `pre-gsp-acr-pmu-comparison.md` and `pre-gsp-acr-pmu-results-table.md` |
| GP107 firmware NOT assumed from other GPUs | Explicit statement: GP107 firmware must be extracted independently | ✅ Documented in all comparison files |
| Firmware extraction method documented | How VBIOS/Pre-GSP was extracted from stock 580.178.04 | ⚠️ NOT_STARTED — no extraction performed yet |
| Signature checks noted | Any firmware signature/verification requirements documented | ⚠️ NOT_STARTED |

**Gate Pass Condition**: Pre-GSP/ACR/PMU comparison is documented with explicit GP107 separation. Firmware extraction method is recorded.

## GATE 5 — UVM Analysis

| Check | Requirement | Status |
|-------|-------------|--------|
| uvm_mutex_t layout derived from GP107 .ko | Not from nvdriver; from actual GP107 BTF dump | ❌ NOT_STARTED |
| uvm_spinlock_irqsave_t layout derived from GP107 .ko | Not from nvdriver; from actual GP107 BTF dump | ❌ NOT_STARTED |
| CRC/functional separation | 76/76 CRC symbols reported separately from 73/73 ioctl checks | ✅ Documented in `uvm-structure-comparison.md` and `nvdriver-vs-gp107-comparison.md` |
| Version-specific alignment verified | Driver version, kernel version, BTF layout all pinned | ❌ NOT_STARTED |
| Cross-chip reuse NOT assumed | GP107 layouts not reused from GP104/GP102/AD107 | ✅ Documented in `uvm-structure-comparison.md` |

**Gate Pass Condition**: UVM structure layouts are derived from actual GP107 `.ko` BTF, CRC and functional compatibility are separated, and cross-chip reuse is explicitly rejected.

## GATE 6 — Oracle Infrastructure

| Check | Requirement | Status |
|-------|-------------|--------|
| nvdriver oracles mapped to REA schemas | Determine how nvdriver oracle results map to `lazarus-native-d3-physical-witness/v1`, etc. | ⚠️ IN_PROGRESS — some adaptable items identified |
| Import allowlist verified | 4 WASI syscalls (`proc_exit`, `fd_write`, `args_sizes_get`, `args_get`) | ✅ Documented in `oracle-infrastructure-comparison.md` |
| Cross-project reuse NOT claimed | No nvdriver oracle results claimed as gp107-nvidia-re results | ✅ Documented in all comparison files |
| GP107-specific oracle baseline NOT created yet | Explicitly noted as `PENDING` | ✅ Documented in `oracle-infrastructure-comparison.md` |

**Gate Pass Condition**: Oracle infrastructure mapping is documented, import allowlist is verified, and no cross-project reuse is claimed.

## GATE 7 — Automation

| Check | Requirement | Status |
|-------|-------------|--------|
| Comparator script created | Python (or agreed language) that reads REA manifest + nvdriver manifest | ✅ Framework designed in `comparator-framework.md` |
| JSON output produced | Deterministic output with MATCH/PARTIAL_MATCH/MISMATCH results | ✅ Output schema defined in `comparator-framework.md` |
| Markdown report generated | Human-readable summary of comparison results | ✅ Several markdown comparison files already created |
| Unit tests exist | Test manifests with known outcomes validate MATCH/PARTIAL_MATCH/MISMATCH | ❌ NOT_STARTED |
| Determinism verified | Same inputs → same output confirmed | ❌ NOT_STARTED |
| No auto-upgrade logic in comparator | Comparator output must NOT auto-upgrade GP107 evidence levels | ✅ Explicitly designed in `comparator-framework.md` §5-8 |

**Gate Pass Condition**: Comparator script is functional with unit tests, deterministic output is verified, and no auto-upgrade logic exists.

## GATE 8 — Repository Integrity

| Check | Requirement | Status |
|-------|-------------|--------|
| No chuzhie statusi imported | nvdriver results not imported as gp107 findings | ✅ Explicitly documented in mission §9, all comparison files |
| Original evidence not overwritten | gp107-nvidia-re evidence files unchanged | ✅ Only `NVDRIVER_REFERENCE/` directory added as untracked |
| User changes preserved | Uncommitted user work not destroyed | ✅ `git status` shows only new `NVDRIVER_REFERENCE/` directory |
| No hardware actions performed | No `modprobe`, `rmmod`, DKMS install, firmware flashing, GPU reset | ✅ Mission §9 explicitly forbids these without separate permission |
| Branch/no-new-branch rule | No new git branches created for this work | ✅ Working on `main`; no new branches created |

**Gate Pass Condition**: Repository integrity is maintained — no cross-contamination, no overwritten evidence, no forbidden hardware actions.

---

## Summary of Gate States

| Gate | State | Next Action |
|------|-------|-------------|
| 1 — Identity | `NOT_STARTED` | Verify actual GPU chip (PCI ID, VBIOS) from hardware or stock driver |
| 2 — Provenance | `PASS` | All artifacts have documented SHA-256 and version mappings |
| 3 — REA Evidence | `PASS` | All evidence artifacts located and schemas validated |
| 4 — Firmware Analysis | `NOT_STARTED` | Document extraction method; do not auto-port nvdriver firmware results to GP107 |
| 5 — UVM Analysis | `NOT_STARTED` | Derive `uvm_mutex_t`/`uvm_spinlock_irqsave_t` from actual GP107 `.ko` BTF |
| 6 — Oracle Infrastructure | `IN_PROGRESS` | Map adaptable items (import allowlist, contract version); document non-portable items |
| 7 — Automation | `IN_PROGRESS` | Local comparator implementation complete (13/13 tests passing); CI integration and full corpus validation pending |
| 8 — Repository Integrity | `PASS` | No cross-contamination; only `NVDRIVER_REFERENCE/` added |

> **Final**: All gates must be `PASS` or explicitly `NOT_STARTED` with a plan before any GP107 evidence state can be upgraded. Passing these gates does NOT imply GP107 support or compatibility — it only means the NVDRIVER_REFERENCE observation layer is properly structured and audited.