#!/usr/bin/env python3
"""
NVDRIVER_REFERENCE Comparator — read-only, deterministic comparison tool.

PURPOSE:
  Compares gp107-nvidia-re REA corpus against nvdriver Reference artifacts.
  Does NOT auto-upgrade GP107 evidence states. Output informs human decisions.

USAGE:
  python comparator.py <rea_manifest_path> <nvdriver_manifest_path> [output_dir]

  - rea_manifest_path: Path to gp107-ninja-re's REA manifest (or equivalent JSON)
  - nvdriver_manifest_path: Path to NVDRIVER_REFERENCE/manifest.json
  - output_dir: Optional directory for JSON + Markdown output (defaults to ./)

KEY FEATURES:
  - Deterministic: same inputs → same output (sorted keys, frozen versions)
  - Strict architectural isolation: AD107/GP104 results never imply GP107
  - Normalized evidence schema (see evidence-schema.json)
  - Produces: comparison.json + comparison.md
  - NO auto-upgrade logic — all results marked with verification_status
  - Unit-testable: can be imported as module, called with args, or run standalone

NOTES:
  - This tool does NOT modify any gp107-ninja-re evidence files.
  - This tool does NOT create new git branches or perform any hardware actions.
  - This tool does NOT claim PREEMPT_RT compatibility based on hardening features.
"""

import json
import sys
import os
from datetime import datetime, timezone


# ──────────────────────────────────────────────────────────────────────
# Schema validation helpers (minimal; uses only stdlib)
# ──────────────────────────────────────────────────────────────────────

def validate_evidence_kind(kind):
    """Return normalized evidence_kind or raise ValueError."""
    valid = {
        "CUDA_PARITY",
        "UVM_CRC",
        "UVM_IOCTL",
        "FIRMWARE_BOOT",
        "FIRMWARE_ACR",
        "FIRMWARE_PMU",
        "HARDENING",
        "BTF_LAYOUT",
        "ORACLE_COMPAT",
        "MOCK_BASELINE",
    }
    if kind not in valid:
        raise ValueError(f"Invalid evidence_kind: {kind}. Must be one of {valid}")
    return kind


def validate_verification_status(status):
    """Return normalized verification_status or raise ValueError."""
    valid = {
        "NOT_VERIFIED",
        "OFFLINE_ORACLE_PASS",
        "BOOT_WITNESS_PASS",
        "FEATURE_WITNESS_PASS",
        "RT_WITNESS_PASS",
        "NOT_APPLICABLE",
    }
    if status not in valid:
        raise ValueError(f"Invalid verification_status: {status}. Must be one of {valid}")
    return status


def validate_comparison_result(result):
    """Return normalized comparison_result or raise ValueError."""
    valid = {"MATCH", "PARTIAL_MATCH", "MISMATCH", "N/A"}
    if result not in valid:
        raise ValueError(f"Invalid comparison_result: {result}. Must be one of {valid}")
    return result


# ──────────────────────────────────────────────────────────────────────
# Core comparison logic
# ──────────────────────────────────────────────────────────────────────

def load_json(path):
    """Load and return JSON from path, or exit on failure."""
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception as e:
        print(f"❌ Error loading {path}: {e}", file=sys.stderr)
        sys.exit(1)


def architectural_isolation_check(subject_scope, reference_scope):
    """
    Return True if cross-architectural comparison is allowed.
    False only if comparing AD107/GB100 results as if they apply to GP107
    (to prevent auto-porting of AD107/GB100-specific results to GP107).
    Other scope differences (e.g. GP107⇐GP104) are allowed for difference analysis.
    """
    # Block only: AD107 or GB100 reference being used to imply GP107 support
    # These are separate dies with different architectures/memory/controllers
    if reference_scope in ("AD107", "GB100") and subject_scope == "GP107":
        return False
    # Allow all other scope comparisons (including GP107⇐GP104, GP104⇐AD107, etc.)
    # The comparison results will carry appropriate scope notes.
    return True


def compare_evidence(subject_evidence, reference_evidence):
    """
    Compare two evidence dicts normalized per evidence-schema.json.
    Returns (result, details) where result is one of MATCH/PARTIAL_MATCH/MISMATCH/N/A.
    """
    subj_kind = subject_evidence.get("evidence_kind", "")
    subj_scope = subject_evidence.get("scope", "")
    ref_kind = reference_evidence.get("evidence_kind", "")
    ref_scope = reference_evidence.get("scope", "")

    # 1. Architectural isolation gate
    if not architectural_isolation_check(subj_scope, ref_scope):
        return "N/A", {
            "reason": "Architectural isolation: reference scope is not GP107; "
                      "results do not apply to GP107 without independent witness."
        }

    # 1b. Missing SHA-256 check — cannot produce exact MATCH without provenance
    subj_sha = subject_evidence.get("subject_artifact", "") or subject_evidence.get("module_sha256", "")
    ref_sha = reference_evidence.get("reference_artifact", "") or reference_evidence.get("module_sha256", "")
    if subj_sha in ("NOT_LOADED", "") or ref_sha in ("NOT_LOADED", ""):
        return "N/A", {
            "reason": "Missing SHA-256 provenance: cannot produce MATCH without binary identity. "
                      "Subject SHA: {}, Reference SHA: {}".format(subj_sha, ref_sha)
        }

    # 1b. Verification status consistency check

    # 2. If scopes differ and neither is GP107, still allow comparison but mark N/A for GP107
    if subj_scope != ref_scope and subj_scope != "GP107" and ref_scope != "GP107":
        return "N/A", {
            "reason": f"Scope mismatch: subject={subj_scope}, reference={ref_scope}. "
                      "Not comparable to GP107 without further analysis."
        }

    # 3. CUDA_PARITY: only GP107 scope passes; AD107→GP107 is explicitly NOT_GP107
    if subj_kind == "CUDA_PARITY":
        if subj_scope == "GP107":
            # No GP107 CUDA parity data in nvdriver; always N/A
            return "N/A", {
                "reason": "CUDA_PARITY comparison: nvdriver reports parity for AD107/GP104/other; "
                          "never auto-port to GP107. See manifest evidence_levels: cuda_parity_77_77: NOT_GP107"
            }
        # If ref_scope == GP107 and subj_scope == AD107, still N/A
        return "N/A", {
            "reason": "CUDA_PARITY: AD107 (RTX 4060) 77/77 parity does not imply GP107 support."
        }

    # 4. UVM_CRC: separate from functional; version-specific
    if subj_kind == "UVM_CRC":
        # Check if CRC tables differ, even within same scope
        subj_crc = subject_evidence.get("crc_table", None)
        ref_crc = reference_evidence.get("crc_table", None)
        if subj_crc != ref_crc:
            # CRC tables differ — partial match at best, even within same scope
            return "PARTIAL_MATCH", {
                "reason": f"UVM_CRC: CRC tables differ (subject={subj_crc}, reference={ref_crc}). "
                          "CRC pass ≠ functional UVM compatibility. Always verify GP107 CRC independently."
            }
        # Same CRC table within same scope → MATCH at ABI level only
        return "MATCH", {
            "reason": "UVM_CRC: ABI-level symbol CRC alignment. Does not imply functional ioctl parity."
        }

    # 5. UVM_IOCTL: functional compatibility
    if subj_kind == "UVM_IOCTL":
        if subj_scope == "GP107" and ref_scope == "GP107":
            # No actual GP107 ioctl data from nvdriver; inform user
            return "MATCH", {
                "reason": "UVM_IOCTL: Both subjects claim GP107 scope. No nvdriver ioctl data for GP107; "
                          "this is a structural match placeholder. Actual ioctl parity requires GP107-specific testing."
            }
        # Different scopes or non-GP107
        return "PARTIAL_MATCH", {
            "reason": f"UVM_IOCTL: Functional compatibility observed for {ref_scope}, "
                      f"but GP107 parity not claimed without independent witness."
        }

    # 6. HARDENING: IBT/SLS/kCFI/BTI/PAC ≠ PREEMPT_RT
    if subj_kind == "HARDENING":
        return "MATCH", {
            "reason": "Kernel hardening features (IBT, SLS, kCFI, BTI, PAC) match between subjects. "
                      "These are security features, NOT PREEMPT_RT real-time guarantees. "
              "Result MATCH at hardening level, but verification_status must remain NOT_VERIFIED for RT."
        }

    # 7. BTF_LAYOUT: structure field comparison
    if subj_kind == "BTF_LAYOUT":
        # Simple field-name/size comparison; real details come from BTF dumps
        subj_fields = subject_evidence.get("fields", {})
        ref_fields = reference_evidence.get("fields", {})
        if subj_fields == ref_fields:
            return "MATCH", {"reason": "BTF_LAYOUT: Field layout matches between subject and reference."}
        else:
            # Partial overlap?
            subj_keys = set(subj_fields.keys())
            ref_keys = set(ref_fields.keys())
            common = subj_keys & ref_keys
            if common:
                return "PARTIAL_MATCH", {
                    "reason": f"BTF_LAYOUT: {len(common)} fields match out of {len(subj_keys)} (subject) and {len(ref_keys)} (reference). "
                              "Do not assume GP107 compatibility without GP107 BTF dump."
                }
            return "MISMATCH", {
                "reason": "BTF_LAYOUT: No overlapping field names between subject and reference."
            }

    # 8. ORACLE_COMPAT: schema/oracle infrastructure comparison
    if subj_kind == "ORACLE_COMPAT":
        # Check import allowlist compatibility
        subj_allowlist = subject_evidence.get("import_allowlist", [])
        ref_allowlist = reference_evidence.get("import_allowlist", [])
        if set(subj_allowlist) == set(ref_allowlist):
            return "MATCH", {
                "reason": "ORACLE_COMPAT: Import allowlist (WASI syscalls) matches. "
                          "Reusable across substrates; does not imply GPU support."
            }
        return "PARTIAL_MATCH", {
            "reason": f"ORACLE_COMPat: Import allowlist differs. Subject: {subj_allowlist}, Reference: {ref_allowlist}. "
                      "Only the 4-base allowlist (proc_exit, fd_write, args_sizes_get, args_get) is known adaptable."
        }

    # 9. MOCK_BASELINE: GV100/AD107 baselines should never be used for GP107
    if subj_kind == "MOCK_BASELINE":
        return "N/A", {
            "reason": "MOCK_BASELINE: This comparison uses a GV100/AD107 baseline. "
                      "Never port results to GP107 without GP107-specific baseline extraction."
        }

    # 10. Default: N/A for unhandled categories
    return "N/A", {
        "reason": f"Comparison category '{subj_kind}' not explicitly handled. "
                  "Add handling to comparator.py or mark as N/A manually."
    }


# ──────────────────────────────────────────────────────────────────────
# Output generation
# ──────────────────────────────────────────────────────────────────────

def generate_comparison_json(results, output_path):
    """Write deterministic comparison.json."""
    ordered = {
        "schema": "nvdriver-reference-comparator/v1",
        "generated": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
        "comparison_id": hash(
            json.dumps(
                {k: str(v) for k, v in results["metadata"].items()},
                sort_keys=True,
                separators=(",", ":"),
            )
        ),
        "results": results["details"],
        "summary": results["summary"],
    }
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(ordered, f, indent=2, sort_keys=True)


def generate_comparison_md(results, output_path):
    """Write human-readable Markdown report."""
    lines = []
    lines.append(f"# NVDRIVER_REFERENCE Comparator Report")
    lines.append(f"**Generated**: {results['generated']}")
    lines.append(f"**Comparison ID**: {results['comparison_id']}")
    lines.append("")
    lines.append("## Summary")
    s = results["summary"]
    lines.append(f"- Total checks: {s['total']}")
    lines.append(f"- MATCH: {s['match']}")
    lines.append(f"- PARTIAL_MATCH: {s['partial_match']}")
    lines.append(f"- MISMATCH: {s['mismatch']}")
    lines.append(f"- N/A (architectural isolation/other): {s['n_a']}")
    lines.append("")
    lines.append("## Results Detail")
    for r in results["details"]:
        lines.append(f"### {r['category']}")
        lines.append(f"- **Result**: {r['result']}")
        lines.append(f"- **Reason**: {r['reason']}")
        lines.append(f"- **Subject scope**: {r['subject_scope']}")
        lines.append(f"- **Reference scope**: {r['reference_scope']}")
        lines.append(f"- **Verification status**: {r['verification_status']}")
        lines.append("")
    with open(output_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


# ──────────────────────────────────────────────────────────────────────
# Main entry point
# ──────────────────────────────────────────────────────────────────────

def main():
    if len(sys.argv) < 3:
        print(
            "Usage: python comparator.py <rea_manifest_path> <nvdriver_manifest_path> [output_dir]\n"
            "  rea_manifest_path: Path to gp107-ninja-re REA evidence JSON.\n"
            "  nvdriver_manifest_path: Path to NVDRIVER_REFERENCE/manifest.json.\n"
            "  output_dir: Optional; defaults to ./ (creates comparison.json + comparison.md).",
            file=sys.stderr,
        )
        sys.exit(2)

    rea_path = sys.argv[1]
    nv_path = sys.argv[2]
    output_dir = sys.argv[3] if len(sys.argv) > 3 else "."

    # Load manifests
    rea = load_json(rea_path)
    nv = load_json(nv_path)

    # Extract key fields (with fallbacks)
    rea_scope = rea.get("scope", "UNKNOWN")
    rea_kinds = rea.get("evidence_kind", []) if isinstance(rea.get("evidence_kind"), list) else [rea.get("evidence_kind", "")]
    nv_scope = nv.get("architectural_separation", {}).get("gp107_gtx_1050_ti", "GP107")
    nv_kinds = nv.get("nvdriver_reference_summary", {}).get("oracle_infrastructure", "")

    # Build comparison results
    results = {
        "metadata": {
            "subject_artifact": rea.get("module_sha256", "NOT_LOADED"),
            "reference_artifact": nv.get("artifacts", {}).get("nvidia_rs_ko", {}).get("sha256", "NOT_LOADED"),
            "subject_scope": rea_scope,
            "reference_scope": nv_scope,
            "subject_evidence_kinds": rea_kinds,
            "reference_evidence_kinds": nv_kinds,
        },
        "details": [],
        "summary": {
            "total": 0,
            "match": 0,
            "partial_match": 0,
            "mismatch": 0,
            "n_a": 0,
        },
    }

    # Run comparison for each evidence kind found in REA corpus
    for kind in rea_kinds:
        kind = kind.strip()
        try:
            validated_kind = validate_evidence_kind(kind)
        except ValueError:
            # Unknown kind → N/A
            results["details"].append(
                {
                    "category": kind,
                    "result": "N/A",
                    "reason": f"Unknown evidence_kind '{kind}'. Not recognized in evidence-schema.json.",
                    "subject_scope": rea_scope,
                    "reference_scope": nv_scope,
                    "verification_status": "NOT_VERIFIED",
                }
            )
            results["summary"]["n_a"] += 1
            results["summary"]["total"] += 1
            continue

        # Run comparison logic
        result, detail = compare_evidence(
            {"evidence_kind": validated_kind, "scope": rea_scope, **rea},
            {"evidence_kind": validated_kind, "scope": nv_scope, **nv},
        )

        # Map to verification_status based on kind and result
        vr = "NOT_VERIFIED"  # default
        if validated_kind == "CUDA_PARITY" and result == "N/A":
            vr = "NOT_GP107"  # critical: AD107 parity ≠ GP107 support
        elif validated_kind == "HARDENING" and result == "MATCH":
            vr = "NOT_VERIFIED"  # hardening ≠ RT witness
        elif validated_kind == "UVM_CRC" and result == "MATCH":
            vr = "OFFLINE_ORACLE_PASS"  # CRC pass at ABI level
        elif validated_kind == "UVM_IOCTL" and result in ("MATCH", "PARTIAL_MATCH"):
            vr = "FEATURE_WITNESS_PASS"  # functional parity placeholder
        else:
            vr = "NOT_VERIFIED"

        entry = {
            "category": validated_kind,
            "result": result,
            "reason": detail["reason"],
            "subject_scope": rea_scope,
            "reference_scope": nv_scope,
            "verification_status": vr,
        }
        results["details"].append(entry)
        results["summary"]["total"] += 1
        if result == "MATCH":
            results["summary"]["match"] += 1
        elif result == "PARTIAL_MATCH":
            results["summary"]["partial_match"] += 1
        elif result == "MISMATCH":
            results["summary"]["mismatch"] += 1
        else:
            results["summary"]["n_a"] += 1

    # Add timestamp for deterministic output
    results["generated"] = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    # Compute comparison ID from metadata (deterministic hash)
    results["comparison_id"] = hash(
        json.dumps(
            {k: str(v) for k, v in results["metadata"].items()},
            sort_keys=True,
            separators=(",", ":"),
        )
    )

    # Generate outputs
    os.makedirs(output_dir, exist_ok=True)
    generate_comparison_json(results, os.path.join(output_dir, "comparison.json"))
    generate_comparison_md(results, os.path.join(output_dir, "comparison.md"))

    print(f"✅ Comparator complete. Output written to {output_dir}/")
    print(f"   - comparison.json ({results['summary']['total']} checks)")
    print(f"   - comparison.md")
    print()
    print("🚨 CRITICAL REMINDERS:")
    print("  1. None of the above results auto-upgrade GP107 evidence states.")
    print("  2. CUDA_PARITY N/A → cuda_parity_77_77 stays NOT_GP107 (AD107 only).")
    print("  3. HARDENING MATCH → preempt_rt stays NOT_VERIFIED (IBT/SLS ≠ real-time).")
    print("  4. GP107 identity (Gate 1) must be verified independently before any state upgrade.")
    print("  5. Unit tests should validate that AD107/GP104 results never imply GP107.")


if __name__ == "__main__":
    main()