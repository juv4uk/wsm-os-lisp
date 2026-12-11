#!/usr/bin/env bash
# A9 — 20-run median/p90 measurement of the current eight static evidence gates.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="target/a9-gate-measurement"
mkdir -p "$OUT"
samples="$OUT/suite-ms.tsv"
: > "$samples"
shell_gates=(check-role-authority.sh check-semantic-authority.sh check-language-policy.sh check-shell-safety.sh check-task-dag.sh check-build-variance.sh)
python_gates=(check-policy-enforcement.py check-task-format.py)
for i in $(seq 1 20); do
  start="$(date +%s%N)"
  for gate in "${shell_gates[@]}"; do bash "scripts/$gate" >/dev/null; done
  for gate in "${python_gates[@]}"; do python3 "scripts/$gate" >/dev/null; done
  end="$(date +%s%N)"
  printf '%s\t%d\n' "$i" "$(( (end-start)/1000000 ))" | tee -a "$samples"
done
python3 - "$samples" <<'PY'
import statistics, sys
from pathlib import Path
rows=[int(line.split()[1]) for line in Path(sys.argv[1]).read_text().splitlines()]
ordered=sorted(rows)
p90=ordered[min(len(ordered)-1, round(.9*(len(ordered)-1)))]
print(f"A9-GATE-MEASUREMENT: runs={len(rows)} median_ms={statistics.median(rows):.0f} p90_ms={p90} raw={sys.argv[1]}")
PY
