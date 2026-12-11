#!/usr/bin/env bash
# A14 — validate NVDRIVER comparator's negative architectural-separation cases.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 NVDRIVER_REFERENCE/test_comparator.py
