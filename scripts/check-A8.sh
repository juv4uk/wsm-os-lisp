#!/usr/bin/env bash
# A8 — re-evaluate every registered policy against enforcement, witness and CI.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/check-policy-enforcement.py
