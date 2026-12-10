# NVDRIVER_REFERENCE Comparator Framework

**Purpose**: Machine-readable comparison tool between gp107-nvidia-re REA corpus and nvdriver reference artifacts.
**Verification State**: `PENDING` — skeleton design; not yet executable.
**Created**: 2026-12-11

> **Goal**: Provide deterministic comparison output (`MATCH`/`PARTIAL_MATCH`/`MISMATCH`) with evidence provenance, without auto-upgrading GP107 evidence levels.

## 1. Design Principles

| Principle | Description |
|-----------|-------------|
| **Deterministic** | Same inputs → same output. No random ordering, no heuristics that vary per run. |
| **Evidence-first** | Every result must reference provenance: subject artifact, source artifact, SHA-256, version. |
| **No auto-upgrade** | Comparator output MUST NOT be used to升级 GP107 evidence states. Human must review and decide. |
| **Architectural isolation** | Comparisons are per-chip; GP107 results do not transfer from GP104/AD107. |
| **Strict separation** | CRC/ABI comparisons separate from functional/ioctl comparisons. |

## 2. Input Specification

The comparator accepts two structured inputs:

### 2.1 REA Corpus Manifest (`REA MANIFEST`)

A JSON or manifest file describing the gp107-nvidia-re evidence. Must contain at minimum:

- `module_sha256`: SHA-256 of `nvidia.ko` and/or `nvidia-uvm.ko`
- `btf_dump_path`: Path to BTF type layout dump (e.g., `evidence/rea-20261128/btf-uvm-type-layout.txt`)
- `evidence_levels`: Current evidence states (from manifest.json)
- `oracle_baseline`: If available, the pinned witness SHA-256

### 2.2 NVDRIVER_REFERENCE Manifest (`NVDRIVER MANIFEST`)

The `manifest.json` in this directory (already created). Must contain at minimum:

- `nvdriver` repo URL, commit, version, release date
- `artifacts` with SHA-256 (or `NOT_LOADED` placeholder)
- `gpu_identity` with verification status
- `evidence_levels` comparison states
- `architectural_separation` notes

## 3. Output Specification

The comparator produces a JSON output with the following structure:

```json
{
  "schema": "nvdriver-reference-comparator/v1",
  "generated": "2026-12-11T00:00:00Z",
  "comparison_id": "<unique-id, e.g. hash of inputs>",
  "results": [
    {
      "category": "uvm_mutex_t_layout",
      "subject_artifact": "nvidia-uvm.ko (GP107)",
      "reference_artifact": "nvidia_rs.ko (nvdriver 0.2.0)",
      "result": "MATCH | PARTIAL_MATCH | MISMATCH",
      "evidence": {
        "subject_btf_field": "global_lock at +0x00",
        "reference_layout": "global_lock at +0x00 (reported in nvdriver docs)",
        "subject_sha256": "ecd894b53d2d0f4b64480ca004d9c69a5e1d08ed36ecdb5a9f0ade8e935363cc",
        "reference_version": "0.2.0",
        "provenance": {
          "subject_source": "REA BTF dump from gp107-nvidia-re",
          "reference_source": "nvdriver HANDOFF.md / source code"
        }
      },
      "details": "Free-form description of differences/similarities",
      "verification_state": "NOT_VERIFIED | PENDING | CONFIRMED"
    }
    /* ... more results ... */
  ],
  "summary": {
    "total_checks": <number>,
    "match_count": <number>,
    "partial_match_count": <number>,
    "mismatch_count": <number>,
    "not_verified_count": <number>
  }
}
```

### 3.1 Result Values

| Value | Meaning |
|-------|---------|
| `MATCH` | Subject and reference have identical field layout/size/type as documented. |
| `PARTIAL_MATCH` | Some fields match; others differ or are subset/superset. Document which. |
| `MISMATCH` | Key fields differ fundamentally; not compatible without further analysis. |

### 3.2 Verification States

| State | Meaning |
|-------|---------|
| `NOT_VERIFIED` | Comparator could not confirm (e.g., missing BTF dump, SHA mismatch). |
| `PENDING` | Comparison performed but not yet confirmed as MATCH/MISMATCH. |
| `CONFIRMED` | Result verified by independent means (e.g., second source cross-check). |

## 4. Comparison Categories (Initial Set)

| Category | Subject (GP107) | Reference (nvdriver) | Description |
|----------|-----------------|----------------------|-------------|
| `uvm_mutex_t_layout` | From `btf-uvm-type-layout.txt` | Reported in nvdriver source/ docs | Full structure field comparison |
| `uvm_spinlock_irqsave_t_layout` | From `btf-uvm-type-layout.txt` | Reported in nvdriver source/ docs | IRQ-save spinlock layout |
| `exported_symbol_crc` | CRC table from GP107 `.ko` MODVERSIONS | nvdriver 76/76 CRC report | Symbol tag alignment |
| `uvm_gpu_retain_by_uuid` | Function exists in GP107 `.ko` | `mutex_lock @ 0x0801e996` (nvdriver) | Function presence + parameter check |
| `uvm_spinlock_irqsave_gpu_table_lock` | Offset from GP107 BTF | Offset from nvdriver BTF/headers | Specific lock offset comparison |
| `ioctl_behavior_uvm_*` | Not analyzed (TBD) | Not claimed for GP107 | Reserved for functional parity |
| `pre_gsp_boot_sequence` | Not analyzed (TBD) | Waves 6-9 (GV100/GA10x/AD10x) | Reserved for Pre-GSP comparison |

> **Important**: Categories `ioctl_behavior_uvm_*` and `pre_gsp_boot_sequence` are **reserved** and must NOT be auto-populated from nvdriver results for other GPUs.

## 5. Comparison Logic (Algorithm Outline)

```
1. LOAD REA MANIFEST → rea_data
2. LOAD NVDRIVER MANIFEST → nvdata
3. VALIDATE ARCHITECTURAL SEPARATION:
   - If rea_data.chip != nvdriver.target_chip AND not same-family:
       → FLAG: "Cross-chip comparison not supported without GP107 witness"
       → Return NOT_VERIFIED for all categories
4. FOR each comparison category C:
   a. EXTRACT subject layout from rea_data (BTF dump, CRC table, etc.)
   b. EXTRACT reference layout from nvdata (source code, HANDOFF.md, etc.)
   c. COMPARE:
      - If both have same field names, sizes, types → MATCH
      - If some fields match and some differ → PARTIAL_MATCH
      - If key fields differ → MISMATCH
   d. RECORD result[C] with:
      - result[C].result = MATCH/PARTIAL_MATCH/MISMATCH
      - result[C].evidence.* as per output spec
5. COMPUTE summary statistics
6. OUTPUT JSON
```

## 6. Non-Portable Items (Do Not Adapt from nvdriver for GP107)

| Item | Reason | Action |
|------|--------|--------|
| `mock_gv100_diff.py` baseline | GV100-specific binary diff | Create GP107-specific diff from actual GP107 `.ko` |
| `validate_all.sh` gates | GV100/AD107/GP104-specific | Create GP107-specific gate checks |
| `test_gate_cases.py` (18 cases) | nvdriver-specific | Define GP107-specific gate cases or document why not needed |
| `oracle_gmc_*.py` | GMC/NVKV/GMCAPI-specific | Create GP107-specific oracle; do not reuse GMC tables |
| 77/77 CUDA parity | AD107 (RTX 4060) only | Document as AD107-only; do not claim for GP107 |
| 76/76 UVM CRC | Version-specific | Verify GP107 CRC independently; do not reuse |
| PREEMPT_RT hardening | IBT/SLS/BTI/PAC ≠ RT | Create separate RT witness; do not reuse hardening results |
| HANDOFF.md waves 6-9 | GV100/GA10x/AD10x specific | Analyze GP107 Pre-GSP/ACR/PMU independently |

## 7. Determinism Guarantees

To ensure deterministic output:

1. **Sort all comparison keys** alphabetically before output.
2. **Use SHA-256 of artifact paths** as identifiers (not relative paths).
3. **Freeze version identifiers** at startup (do not auto-detect versions from environment).
4. **Do not randomize** any ordering or selection; use fixed category list (section 6).
5. **If any input SHA-256 changes**, the `comparison_id` must change, producing a new result.

## 8. Engineering Implementation Notes

| Aspect | Status |
|--------|--------|
| Comparator language | Python 3.9+ recommended (stdlib only; no external deps) |
| Execution model | One-shot: `python comparator.py <rea_manifest_path> <nvdriver_manifest_path>` |
| Output destination | STDOUT (JSON) + optional `--output <file>` |
| Unit tests | Required: create test manifests with known MATCH/PARTIAL_MATCH/MISMATCH outcomes |
| CI integration | Optional: gate on `summary.match_count >= threshold` but **never** auto-upgrade GP107 evidence levels |

> **Critical**: The comparator is an **observation tool only**. Its output informs human decisions but does not replace independent GP107 witnesses. Do not run CI gates that auto-upgrade `NOT_VERIFIED` → `OFFLINE_ORACLE_PASS` based solely on comparator output.

## 9. Next Engineering Tasks

1. **Implement the comparator script** (Python, using only stdlib or agreed-upon deps).
2. **Create test manifests** with known outcomes to validate MATCH/PARTIAL_MATCH/MISMATCH logic.
3. **Integrate with manifest.json** evidence levels: after comparator runs, human reviews and decides whether to upgrade any state.
4. **Document the comparison categories** further based on actual BTF dump and nvdriver source analysis.
5. **Ensure architectural isolation** — no cross-chip comparisons without explicit GP107 witness.

> **Final**: Comparator framework is `PENDING` for implementation. All evidence states remain `NOT_VERIFIED` until GP107-specific analysis is complete and human-reviewed.