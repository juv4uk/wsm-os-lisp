#!/usr/bin/env bash
# A1 — verify the active SENS authority boundary at the WSM mechanism seam.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-semantic-authority.sh
