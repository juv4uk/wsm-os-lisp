#!/usr/bin/env bash
# A10 — verify definition-capsule identity and explicitly historical provenance.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-definition-capsule.sh
