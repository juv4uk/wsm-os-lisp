#!/usr/bin/env bash
# A15 — verify the implementation ledger remains a valid acyclic task graph.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-task-dag.sh
