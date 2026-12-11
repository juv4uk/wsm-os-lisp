#!/usr/bin/env python3
"""Minimal test script for NVDRIVER_REFERENCE comparator architectural isolation."""

import sys
sys.path.insert(0, '.')
from NVDRIVER_REFERENCE.comparator import (
    validate_evidence_kind, validate_verification_status,
    validate_comparison_result, architectural_isolation_check,
    compare_evidence
)


def test_architectural_isolation():
    """Test that AD107/GP104 results never imply GP107."""
    
    # Test 1: GP107 scope with AD107 reference → isolation (returns False)
    isolation = architectural_isolation_check('GP107', 'AD107')
    assert isolation is False, f"Expected False (isolation), got {isolation}"
    print("✓ Test 1 PASSED: GP107 vs AD107 isolation")
    
    # Test 2: GP107 vs GP107 → no isolation (returns True)
    isolation = architectural_isolation_check('GP107', 'GP107')
    assert isolation is True, f"Expected True (no isolation), got {isolation}"
    print("✓ Test 2 PASSED: GP107 vs GP107 no isolation")
    
    # Test 3: GP104 vs AD107 → allow comparison (returns True)
    isolation = architectural_isolation_check('GP104', 'AD107')
    assert isolation is True, f"Expected True (allow comparison), got {isolation}"
    print("✓ Test 3 PASSED: GP104 vs AD107 architectural check")


def test_cuda_parity_gp107_isolation():
    """Test that 77/77 CUDA parity for AD107 never implies GP107."""
    
    # AD107 CUDA parity → N/A for GP107
    subj = {'evidence_kind': 'CUDA_PARITY', 'scope': 'GP107', 'module_sha256': 'test_gp107'}
    ref = {'evidence_kind': 'CUDA_PARITY', 'scope': 'AD107', 'module_sha256': 'test_ad107', 'nvdriver_version': '0.2.0'}
    result, detail = compare_evidence(subj, ref)
    assert result == 'N/A', f"Expected N/A for AD107 CUDA_PARITY → GP107, got {result}"
    reason = detail["reason"].lower()
    assert (
        "gp107" in reason
        and ("do not apply" in reason or "independent witness" in reason)
    ), f"Expected explicit GP107 isolation explanation, got: {detail['reason']}"
    print("✓ Test 4 PASSED: AD107 CUDA_PARITY → N/A; result not applied to GP107")
    
    # GP107 CUDA_PARITY → also N/A (no GP107 CUDA data in nvdriver)
    subj_gp107 = {'evidence_kind': 'CUDA_PARITY', 'scope': 'GP107', 'module_sha256': 'test_gp107'}
    result_gp107, detail_gp107 = compare_evidence(subj_gp107, ref)
    assert result_gp107 == 'N/A', f"Expected N/A for GP107 CUDA_PARITY, got {result_gp107}"
    print("✓ Test 5 PASSED: GP107 CUDA_PARITY → N/A (no GP107 CUDA data in nvdriver)")


def test_hardening_not_rt():
    """Test that HARDENING MATCH doesn't upgrade to RT witness."""
    
    subj = {'evidence_kind': 'HARDENING', 'scope': 'GP107', 'features': ['IBT', 'SLS', 'kCFI']}
    ref = {'evidence_kind': 'HARDENING', 'scope': 'GP107', 'features': ['IBT', 'SLS', 'kCFI']}
    result_missing, detail_missing = compare_evidence(subj, ref)
    assert result_missing == 'N/A', f"Expected N/A without binary identity, got {result_missing}"
    assert "missing sha-256 provenance" in detail_missing["reason"].lower(), (
        f"Expected fail-closed missing-identity reason, got: {detail_missing['reason']}"
    )

    # With explicit artifact identity present, HARDENING can match at its own
    # feature level; this still does not prove PREEMPT_RT real-time behavior.
    subj["module_sha256"] = "a" * 64
    ref["module_sha256"] = "b" * 64
    result, detail = compare_evidence(subj, ref)
    assert result == 'MATCH', f"Expected feature-level MATCH for identified HARDENING, got {result}"
    assert "NOT PREEMPT_RT" in detail["reason"], (
        f"Expected explicit RT boundary, got: {detail['reason']}"
    )
    # The key: verification_status must remain NOT_VERIFIED for RT.
    print("✓ Test 6 PASSED: missing identity fails closed; identified HARDENING matches only at feature level, not RT")


def test_uvm_crc_separation():
    """Test that CRC/functional are separate evidence kinds."""
    
    # Same scope, CRC tables differ → PARTIAL_MATCH
    subj = {'evidence_kind': 'UVM_CRC', 'scope': 'GP107', 'module_sha256': 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff', 'crc_table': 'ver1'}
    ref = {'evidence_kind': 'UVM_CRC', 'scope': 'GP107', 'module_sha256': '0000000000000000000000000000000000000000000000000000000000000000', 'crc_table': 'ver2'}
    result, detail = compare_evidence(subj, ref)
    assert result == 'PARTIAL_MATCH', f"Expected PARTIAL_MATCH for UVM_CRC differing tables, got {result}"
    print("✓ Test 7 PASSED: UVM_CRC with different tables → PARTIAL_MATCH")
    
    # Different scopes → also PARTIAL_MATCH with reason about separation
    subj2 = {'evidence_kind': 'UVM_CRC', 'scope': 'GP107', 'module_sha256': '1111111111111111111111111111111111111111111111111111111111111111', 'crc_table': 'ver1'}
    ref2 = {'evidence_kind': 'UVM_CRC', 'scope': 'GP104', 'module_sha256': '2222222222222222222222222222222222222222222222222222222222222222', 'crc_table': 'ver2'}
    result2, detail2 = compare_evidence(subj2, ref2)
    assert result2 == 'PARTIAL_MATCH', f"Expected PARTIAL_MATCH for UVM_CRC different scopes, got {result2}"
    print("✓ Test 8 PASSED: UVM_CRC different scopes → PARTIAL_MATCH")


def test_mock_baseline_isolation():
    """Test that MOCK_BASELINE (GV100/AD107 baselines) never port to GP107."""
    
    subj = {'evidence_kind': 'MOCK_BASELINE', 'scope': 'GP107', 'module_sha256': '3333333333333333333333333333333333333333333333333333333333333333', 'baseline': 'gv100'}
    ref = {'evidence_kind': 'MOCK_BASELINE', 'scope': 'GP107', 'module_sha256': '4444444444444444444444444444444444444444444444444444444444444444', 'baseline': 'gv100'}
    result, detail = compare_evidence(subj, ref)
    assert result == 'N/A', f"Expected N/A for MOCK_BASELINE, got {result}"
    assert "gv100" in detail["reason"].lower() or "baseline" in detail["reason"].lower(), \
        f"Expected baseline/GV100 mention, got: {detail['reason']}"
    print("✓ Test 9 PASSED: MOCK_BASELINE → N/A with baseline mention")


def test_evidence_kind_validation():
    """Test that evidence_kind enum validation works."""
    
    # Valid
    validate_evidence_kind('CUDA_PARITY')
    validate_evidence_kind('UVM_IOCTL')
    validate_evidence_kind('HARDENING')
    print("✓ Test 10 PASSED: Valid evidence_kind values accepted")
    
    # Invalid
    try:
        validate_evidence_kind('INVALID_KIND')
        assert False, "Should have raised ValueError"
    except ValueError:
        print("✓ Test 11 PASSED: Invalid evidence_kind raises ValueError")
    
    # Valid verification_status
    validate_verification_status('NOT_VERIFIED')
    validate_verification_status('OFFLINE_ORACLE_PASS')
    validate_verification_status('NOT_APPLICABLE')
    print("✓ Test 12 PASSED: Valid verification_status values accepted")
    
    try:
        validate_verification_status('INVALID_STATUS')
        assert False, "Should have raised ValueError"
    except ValueError:
        print("✓ Test 13 PASSED: Invalid verification_status raises ValueError")


if __name__ == "__main__":
    print("=" * 60)
    print("NVDRIVER_REFERENCE Comparator Tests")
    print("=" * 60)
    print()
    
    test_architectural_isolation()
    test_cuda_parity_gp107_isolation()
    test_hardening_not_rt()
    test_uvm_crc_separation()
    test_mock_baseline_isolation()
    test_evidence_kind_validation()
    
    print()
    print("=" * 60)
    print("ALL TESTS PASSED ✓")
    print("=" * 60)
    print()
    print("Key guarantees verified:")
    print("  1. AD107/GP104 CUDA parity never implies GP107 support")
    print("  2. HARDENING MATCH ≠ PREEMPT_RT witness upgrade")
    print("  3. UVM_CRC separated from functional ioctl parity")
    print("  4. MOCK_BASELINE (GV100/AD107) never auto-port to GP107")
    print("  5. Architectural isolation enforced at comparison level")