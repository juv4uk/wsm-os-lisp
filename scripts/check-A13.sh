#!/usr/bin/env bash
# A13 — execute hosted GUI/ULisp Pascal and independent Python reference suites.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
FPC_ROOT="$RUNNER_TEMP/fpc"
mkdir -p "$FPC_ROOT"
if ! timeout 240s curl --fail --location --retry 2 --retry-delay 2 \
  "https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-linux/fpc-3.3.1.x86_64-linux.tar.gz" \
  --output "$RUNNER_TEMP/fpc-host.tar.gz"; then
  echo "A13-INFRA: unable to retrieve hosted FPC 3.3.1 snapshot" >&2
  exit 75
fi
tar -xzf "$RUNNER_TEMP/fpc-host.tar.gz" -C "$FPC_ROOT"
test -x "$FPC_ROOT/bin/fpc"
"$FPC_ROOT/bin/fpcmkcfg" \
  -d "basepath=$FPC_ROOT/lib/fpc/\$fpcversion" \
  -d "sharepath=$FPC_ROOT/share/fpc/\$fpcversion" \
  -o "$HOME/.fpc.cfg"
PPCX64="$(find "$FPC_ROOT/lib" -type f -name ppcx64 -perm /111 -print -quit)"
test -n "$PPCX64"
export PATH="$FPC_ROOT/bin:$(dirname "$PPCX64"):$PATH"
fpc -iV
python3 docs/reference/region_ref.py
python3 docs/reference/menubar_ref.py
python3 docs/reference/heap_ref.py
python3 docs/reference/windows_ref.py
python3 docs/reference/framebuffer_ref.py
python3 docs/reference/compositor_ref.py
python3 docs/reference/viewtree_ref.py
python3 docs/reference/ulisp_core_ref.py
python3 docs/reference/artifact_envelope_ref.py
OUT="$RUNNER_TEMP/gui-tests"
mkdir -p "$OUT"
for test in region_test menubar_test heap_test windows_test framebuffer_test compositor_test viewtree_test artifact_test; do
  fpc -B -Mobjfpc -Sh -vw -FE"$OUT" -FU"$OUT" -Fudocs/reference "docs/reference/$test.pas"
  "$OUT/$test"
done
fpc -B -Mobjfpc -Sh -vw -FE"$OUT" -FU"$OUT" -Fusrc scripts/test-gop-surface.pas
"$OUT/test-gop-surface"
fpc -B -Mobjfpc -Sh -vw -FE"$OUT" -FU"$OUT" -Fusrc tests/fpc/test_ulisp_core.pas
"$OUT/test_ulisp_core"
