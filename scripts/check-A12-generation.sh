#!/usr/bin/env bash
# A12 hosted witness: canonical heap generation guard + executable stale-handle tests.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="evidence"
BUILD="${RUNNER_TEMP:-/tmp}/wsm-a12-fpc-build"
FPC_ROOT="${RUNNER_TEMP:-/tmp}/wsm-a12-fpc"
mkdir -p "$OUT" "$BUILD" "$FPC_ROOT"

# Use the same hosted FPC 3.3.1 distribution as the repository's GUI Pascal gate.
ARCHIVE="$FPC_ROOT/fpc-3.3.1.x86_64-linux.tar.gz"
if [ ! -s "$ARCHIVE" ]; then
  timeout 240s curl --fail --location --retry 3 --retry-delay 2 \
    "https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-linux/fpc-3.3.1.x86_64-linux.tar.gz" \
    --output "$ARCHIVE"
fi
ARCHIVE_SHA256="$(sha256sum "$ARCHIVE" | awk '{print $1}')"
printf '%s  %s\n' "$ARCHIVE_SHA256" "$ARCHIVE" > "$OUT/A12-fpc-archive.sha256"

if [ ! -x "$FPC_ROOT/bin/fpc" ]; then
  tar -xzf "$ARCHIVE" -C "$FPC_ROOT"
fi
test -x "$FPC_ROOT/bin/fpc"
"$FPC_ROOT/bin/fpcmkcfg" \
  -d "basepath=$FPC_ROOT/lib/fpc/\$fpcversion" \
  -d "sharepath=$FPC_ROOT/share/fpc/\$fpcversion" \
  -o "$FPC_ROOT/fpc.cfg"

PPCX64="$(find "$FPC_ROOT/lib" -type f -name ppcx64 -perm /111 -print -quit)"
test -n "$PPCX64"
PPC_DIR="$(dirname "$PPCX64")"
export PATH="$FPC_ROOT/bin:$PPC_DIR:$PATH"
export PPC_CONFIG_PATH="$FPC_ROOT/fpc.cfg"
FPC_VERSION="$(fpc -iV)"
case "$FPC_VERSION" in
  3.3.1*) ;;
  *) echo "A12-FAIL: expected hosted FPC 3.3.1, got $FPC_VERSION" >&2; exit 1 ;;
esac

# Check the production source exposes the non-wrapping slot/generation guard.
grep -Fq "HEAP_HANDLE_MAX_GENERATION" src/uheap.pas
grep -Fq "Retired" src/uheap.pas
grep -Fq "GenerationOf" src/uheap.pas
grep -Fq "heap_slot_retires_before_generation_wrap" tests/fpc/test_ulisp_core.pas

# Compile and execute the canonical ULisp core, which imports src/uheap.pas.
fpc -B -Mobjfpc -Sh -vw -FE"$BUILD" -FU"$BUILD" -Fusrc \
  tests/fpc/test_ulisp_core.pas > "$OUT/A12-fpc-compile.log" 2>&1
"$BUILD/test_ulisp_core" 2>&1 | tee "$OUT/A12-ulisp-core.log"

for case in \
  stale_handlebuf_rejected_after_slot_reuse \
  heap_reuse_changes_handle_generation \
  heap_reuse_rejects_stale_read \
  heap_reuse_rejects_stale_release \
  heap_stale_access_does_not_damage_new_block \
  heap_slot_retires_before_generation_wrap \
  heap_all_previous_generations_remain_invalid; do
  grep -Fq "PASS $case" "$OUT/A12-ulisp-core.log" || {
    echo "A12-FAIL: missing executed assertion $case" >&2
    exit 1
  }
done
grep -Eq '[0-9]+ tests passed' "$OUT/A12-ulisp-core.log"

python3 docs/reference/ulisp_core_ref.py > "$OUT/A12-python-reference.log" 2>&1

{
  echo "schema=wsm-os-lisp/a12-heap-generation/1"
  echo "commit=$(git rev-parse HEAD)"
  echo "fpc_version=$FPC_VERSION"
  echo "fpc_archive_sha256=$ARCHIVE_SHA256"
  echo "src_uheap_sha256=$(sha256sum src/uheap.pas | awk '{print $1}')"
  echo "test_source_sha256=$(sha256sum tests/fpc/test_ulisp_core.pas | awk '{print $1}')"
  echo "pascal_test_log_sha256=$(sha256sum "$OUT/A12-ulisp-core.log" | awk '{print $1}')"
  echo "compile_log_sha256=$(sha256sum "$OUT/A12-fpc-compile.log" | awk '{print $1}')"
  echo "python_reference_log_sha256=$(sha256sum "$OUT/A12-python-reference.log" | awk '{print $1}')"
  echo "generation_guard=PASS"
  echo "stale_handle_reuse=PASS"
  echo "generation_exhaustion_retirement=PASS"
} > "$OUT/A12-generation.txt"
sha256sum "$OUT/A12-generation.txt" | awk '{print $1}' > "$OUT/A12-generation.digest"
cat "$OUT/A12-generation.txt"
echo "RESULT: PASS"
