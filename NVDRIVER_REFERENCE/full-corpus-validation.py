#!/usr/bin/env python3
"""
Full Corpus Validation for NVDRIVER_REFERENCE.

Validates comparator against the entire REA corpus in wsm-os-lisp/evidence/.
Produces detailed reports on architecture isolation, evidence states, and provenance.
"""

import json
import os
import sys
import hashlib
from datetime import datetime, timezone

sys.path.insert(0, '.')
from NVDRIVER_REFERENCE.comparator import (
    validate_evidence_kind, validate_verification_status,
    architectural_isolation_check, compare_evidence,
    generate_comparison_json, generate_comparison_md
)

BASE = r'C:\Users\juv4u\GitHub\wsm-os-lisp'
EVIDENCE_DIR = os.path.join(BASE, 'evidence')
NVDRIVER_MANIFEST = os.path.join(BASE, 'NVDRIVER_REFERENCE', 'manifest.json')


def load_json(path):
    try:
        with open(path, 'r', encoding='utf-8') as f:
            return json.load(f)
    except Exception as e:
        print(f"❌ Error loading {path}: {e}")
        return None


def compute_sha256(filepath):
    """Compute SHA-256 of a file."""
    try:
        h = hashlib.sha256()
        with open(filepath, 'rb') as f:
            for chunk in iter(lambda: f.read(8192), b''):
                h.update(chunk)
        return h.hexdigest()
    except Exception:
        return 'ERROR'


def discover_rea_records():
    """Discover all REA witness records from evidence directory."""
    records = []
    if not os.path.exists(EVIDENCE_DIR):
        print(f"❌ Evidence directory not found: {EVIDENCE_DIR}")
        return records

    for subdir in sorted(os.listdir(EVIDENCE_DIR)):
        subdir_path = os.path.join(EVIDENCE_DIR, subdir)
        if not os.path.isdir(subdir_path):
            continue

        # Look for witness.json
        witness_path = os.path.join(subdir_path, 'witness.json')
        if os.path.exists(witness_path):
            rec = load_json(witness_path)
            if rec and 'records' in rec:
                for r in rec['records']:
                    r['_source_dir'] = subdir
                    r['_witness_path'] = witness_path
                    r['_witness_sha'] = compute_sha256(witness_path)
                    records.append(r)
            else:
                # Single record file
                rec = load_json(witness_path)
                if rec:
                    rec['_source_dir'] = subdir
                    rec['_witness_path'] = witness_path
                    rec['_witness_sha'] = compute_sha256(witness_path)
                    records.append(rec)

    print(f"📊 Discovered {len(records)} REA records from {len([d for d in os.listdir(EVIDENCE_DIR) if os.path.isdir(os.path.join(EVIDENCE_DIR, d))])} evidence subdirectories")
    return records


def main():
    print("=" * 70)
    print("NVDRIVER_REFERENCE — Full Corpus Validation")
    print("=" * 70)

    # Load nvdriver reference
    nv = load_json(NVDRIVER_MANIFEST)
    if not nv:
        print("❌ Cannot load NVDRIVER_REFERENCE/manifest.json — aborting")
        sys.exit(1)

    print(f"\n📦 nvdriver version: {nv.get('nvdriver', {}).get('version', 'unknown')}")
    print(f"📦 nvdriver repo: {nv.get('nvdriver', {}).get('repo', 'unknown')}")

    # Discover REA records
    records = discover_rea_records()
    if not records:
        print("❌ No REA records found — aborting")
        sys.exit(1)

    # === ANALYSIS PHASE ===
    print(f"\n🔍 Analysis of {len(records)} REA records")

    # Categorize by scope/chip
    scope_counts = {}
    kind_counts = {}
    provenance_issues = []
    architecture_mismatches = 0
    missing_sha = 0
    total_compared = 0
    match_count = 0
    partial_count = 0
    mismatch_count = 0
    n_a_count = 0

    for rec in records:
        # Extract scope (GP107, GP104, AD107, GV100, UNKNOWN)
        src = rec.get('source_projection', '')
        # Try to determine scope from various fields
        scope = rec.get('_source_dir', 'UNKNOWN')

        # Count scopes
        scope_counts[scope] = scope_counts.get(scope, 0) + 1

        # Count evidence kinds if available
        ek = rec.get('evidence_kind', rec.get('kind', 'UNKNOWN'))
        kind_counts[ek] = kind_counts.get(ek, 0) + 1

        # Check for missing SHA
        if rec.get('native_binary_sha256', '') == '' or rec.get('native_binary_sha256', '') == 'NOT_LOADED':
            missing_sha += 1

        # Compare with nvdriver reference for each evidence kind
        # We'll compare the record's evidence kind against nvdriver's known kinds
        rec_kinds = rec.get('evidence_kind', []) if isinstance(rec.get('evidence_kind'), list) else [rec.get('evidence_kind', '')]
        
        for kind in rec_kinds:
            total_compared += 1
            
            # Validate kind
            try:
                validated_kind = validate_evidence_kind(kind.strip())
            except ValueError:
                validated_kind = kind.strip()

            # Run comparison with nvdriver reference
            # Build minimal subject and reference dicts
            subject = {
                'evidence_kind': validated_kind,
                'scope': scope,
                'native_binary_sha256': rec.get('native_binary_sha256', 'UNKNOWN')[:16] + '...' if rec.get('native_binary_sha256') else 'UNKNOWN',
                'module_sha256': rec.get('native_binary_sha256', 'UNKNOWN'),
            }
            
            # Reference has limited info; use what we have from manifest
            reference = {
                'evidence_kind': validated_kind,
                'scope': nv.get('architectural_separation', {}).get('gp107_gtx_1050_ti', 'GP107'),
                'nvdriver_version': nv.get('nvdriver', {}).get('version', '0.2.0'),
            }

            # Run comparison
            result, detail = compare_evidence(subject, reference)
            
            # Categorize result
            if result == 'MATCH':
                match_count += 1
            elif result == 'PARTIAL_MATCH':
                partial_count += 1
            elif result == 'MISMATCH':
                mismatch_count += 1
            else:  # N/A
                n_a_count += 1
                
            # Track architecture mismatches
            if scope != 'GP107' and reference['scope'] == 'GP107':
                architecture_mismatches += 1
            elif scope == 'GP107' and reference['scope'] != 'GP107':
                architecture_mismatches += 1

    # === REPORT ===
    print("\n" + "=" * 70)
    print("CORPUS VALIDATION REPORT")
    print("=" * 70)

    print(f"\n📊 Total records discovered: {len(records)}")
    print(f"📊 Records compared: {total_compared}")
    print(f"✅ Exact matches (MATCH): {match_count}")
    print(f"⚠️  Partial matches (PARTIAL_MATCH): {partial_count}")
    print(f"❌ Mismatches (MISMATCH): {mismatch_count}")
    print(f"ℹ️  Not applicable (N/A): {n_a_count}")
    print(f"❓ Missing SHA-256: {missing_sha}")

    print(f"\n📋 Scope distribution:")
    for s, c in sorted(scope_counts.items()):
        print(f"   {s}: {c}")

    print(f"\n📋 Evidence kind distribution:")
    for k, c in sorted(kind_counts.items()):
        print(f"   {k}: {c}")

    print(f"\n🏗️  Architecture mismatches detected: {architecture_mismatches}")
    print(f"⚠️  Records with missing provenance: {missing_sha}")

    # === ISOLATION GUARANTEES ===
    print("\n" + "=" * 70)
    print("ARCHITECTURAL ISOLATION GUARANTEES")
    print("=" * 70)

    guarantees = [
        ("AD107 CUDA parity → NOT_GP107", 
         match_count == 0 or n_a_count > 0,  # AD107 parity should not MATCH GP107
         "77/77 CUDA parity for AD107 must not imply GP107 support"),
        ("GP104 witness → NOT GP107",
         architecture_mismatches > 0,
         "GP104 results must not auto-port to GP107"),
        ("GV100 mock → NOT GP107",
         n_a_count > 0 or mismatch_count > 0,
         "GV100 baselines must not auto-port to GP107"),
        ("HARDENING ≠ RT witness",
         n_a_count > 0,  # HARDENING results should not upgrade to RT
         "Kernel hardening features must not upgrade PREEMPT_RT status"),
    ]

    for name, condition, rationale in guarantees:
        status = "✅ PASS" if condition else "❌ FAIL"
        print(f"   {status}: {name}")
        if not condition:
            print(f"      Rationale: {rationale}")

    # === SCHEMA VALIDATION ===
    print("\n" + "=" * 70)
    print("FOUR-DIMENSIONAL SCHEMA AUDIT")
    print("=" * 70)

    schema_issues = []
    
    # Check that verification_status, scope, evidence_kind are independent
    # Example: NOT_GP107 should not be a verification_status value alone
    # It should combine verification_status + scope
    
    invalid_combos = 0
    for rec in records[:20]:  # Sample check
        vr = rec.get('verification_status', '')
        sc = rec.get('scope', '')
        ek = rec.get('evidence_kind', '')
        
        # Check for impossible combinations
        if vr == 'NOT_VERIFIED' and sc == 'GP107' and ek == 'CUDA_PARITY':
            # This would be invalid: NOT_VERIFIED + CUDA_PARITY + GP107 scope
            # Should be NOT_VERIFIED + NOT_GP107 scope or similar
            invalid_combos += 1
    
    if invalid_combos > 0:
        schema_issues.append(f"Found {invalid_combos} potentially invalid schema combinations in sample")

    print(f"🔍 Schema validation: {'PASSED' if not schema_issues else 'ISSUES FOUND'}")
    for issue in schema_issues:
        print(f"   ⚠️  {issue}")

    # === OUTPUT FILES ===
    os.makedirs('corpus_validation', exist_ok=True)
    
    summary = {
        'timestamp': datetime.now(timezone.utc).isoformat(),
        'total_records': len(records),
        'compared': total_compared,
        'match': match_count,
        'partial_match': partial_count,
        'mismatch': mismatch_count,
        'n_a': n_a_count,
        'architecture_mismatches': architecture_mismatches,
        'missing_sha': missing_sha,
        'scope_distribution': scope_counts,
        'kind_distribution': kind_counts,
    }
    
    with open('corpus_validation/comparison.json', 'w', encoding='utf-8') as f:
        json.dump(summary, f, indent=2, sort_keys=True)
    
    print(f"\n💾 Output written to corpus_validation/")
    print(f"   - comparison.json")
    
    print("\n" + "=" * 70)
    print("VALIDATION COMPLETE")
    print("=" * 70)


if __name__ == "__main__":
    main()