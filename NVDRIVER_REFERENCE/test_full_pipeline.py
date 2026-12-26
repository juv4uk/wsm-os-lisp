#!/usr/bin/env python3
"""Test the full comparator pipeline: JSON + Markdown output."""

import json
import sys
import os
import shutil

sys.path.insert(0, '.')
from NVDRIVER_REFERENCE.comparator import main


def test_full_pipeline():
    """Test the comparator produces both JSON and Markdown output."""
    
    # Create synthetic REA evidence structure (what the comparator expects)
    synthetic_rea = {
        "module_sha256": "b854ee7b1a3ea7c1c0ea20908ffe544fd3a72e764d1a7a82c768f66331c29135",
        "scope": "GP107",
        "evidence_kind": ["CUDA_PARITY", "UVM_CRC", "HARDENING"],
        "native_binary_sha256": "75f801b72a327072b50f77f17c6783401ba5dc48cebabd521b3f7d5193482e66"
    }
    
    # Create nvdriver reference structure
    synthetic_nv = {
        "artifacts": {
            "nvidia_rs_ko": {
                "sha256": "NOT_LOADED",
                "note": "SHA-256 must be loaded from actual built module"
            }
        },
        "architectural_separation": {
            "gp107_gtx_1050_ti": "PASCAL-GP107 - target of this investigation"
        },
        "nvdriver_reference_summary": {
            "oracle_infrastructure": "tools/oracle_*.py, validate_all.sh, check_kernel_module.py - nvdriver-specific; adapted as external reference only."
        }
    }
    
    # Write synthetic manifests
    with open("synthetic_rea_manifest.json", "w", encoding="utf-8") as f:
        json.dump(synthetic_rea, f, indent=2)
    
    with open("synthetic_nv_manifest.json", "w", encoding="utf-8") as f:
        json.dump(synthetic_nv, f, indent=2)
    
    # Run comparator
    main("synthetic_rea_manifest.json", "synthetic_nv_manifest.json", "./synthetic_output")
    
    # Verify outputs exist
    json_path = "./synthetic_output/comparison.json"
    md_path = "./synthetic_output/comparison.md"
    
    assert os.path.exists(json_path), f"Missing {json_path}"
    assert os.path.exists(md_path), f"Missing {md_path}"
    
    # Verify JSON is valid
    with open(json_path, encoding="utf-8") as f:
        results = json.load(f)
    assert "schema" in results
    assert "results" in results
    assert "summary" in results
    print(f"✓ JSON output valid: {results['summary']['total']} checks")
    
    # Verify Markdown has key sections
    with open(md_path, encoding="utf-8") as f:
        md_content = f.read()
    assert "NVDRIVER_REFERENCE Comparator Report" in md_content
    assert "Summary" in md_content
    print("✓ Markdown output valid: has report header and summary section")
    
    # Cleanup
    os.remove("synthetic_rea_manifest.json")
    os.remove("synthetic_nv_manifest.json")
    shutil.rmtree("./synthetic_output")
    
    print("\n✅ Full pipeline test PASSED")


if __name__ == "__main__":
    test_full_pipeline()