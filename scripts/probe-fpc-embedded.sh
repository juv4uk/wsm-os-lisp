#!/usr/bin/env bash
# Research-only FPC x86_64-embedded probe. A green result proves this bounded
# compile/link and static ABI-codegen slice, not full RTL or UEFI acceptance.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="${WSM_FPC_EMBEDDED_OUT:-$ROOT/target/fpc-embedded-probe}"
ARCHIVE_NAME="fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux.tar.gz"
BASE_URL="https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-embedded"
ARCHIVE_URL="$BASE_URL/$ARCHIVE_NAME"
README_URL="$BASE_URL/README-fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux"
EXPECTED_SOURCE_COMMIT="b3851abdac1dc94b755f2b8a165dae56033bf9b3"
EXPECTED_BUILD_COMMIT="712d9f81225c1da6d5e5feb3922d71f18df33778"
EXPECTED_ARCHIVE_SHA256="b576c3bf7a61eb127ca1765dfc97ca50e06849e25f2387e97c1cf8a107062e86"
EXPECTED_COMPILER_VERSION="3.3.1-22600-gb3851abdac"

mkdir -p "$OUT/install" "$OUT/units" "$OUT/bin"
cd "$ROOT"
exec > >(tee "$OUT/probe.log") 2>&1

echo "FPC_EMBEDDED_PROBE=START"
echo "ARCHIVE_URL=$ARCHIVE_URL"
echo "EXPECTED_SOURCE_COMMIT=$EXPECTED_SOURCE_COMMIT"
echo "EXPECTED_BUILD_COMMIT=$EXPECTED_BUILD_COMMIT"
echo "P0_SCOPE=BOUNDED_UNIT_ONLY"

timeout 60s curl --fail --location --retry 2 \
  "$README_URL" -o "$OUT/upstream-readme.txt"
SOURCE_COMMIT="$(awk '/^fpcsrc git config is / {want=1; next} want && /^commit / {print $2; exit}' "$OUT/upstream-readme.txt")"
BUILD_COMMIT="$(awk '/git config is https:.*fpc\/build\.git/ {want=1; next} want && /^commit / {print $2; exit}' "$OUT/upstream-readme.txt")"
COMPILER_VERSION="$(sed -n 's/^ppcrossx64 -iVDW output is: //p' "$OUT/upstream-readme.txt" | head -1 | awk '{print $NF}')"
echo "UPSTREAM_SOURCE_COMMIT=$SOURCE_COMMIT"
echo "UPSTREAM_BUILD_COMMIT=$BUILD_COMMIT"
echo "UPSTREAM_COMPILER_VERSION=$COMPILER_VERSION"
if [[ "$COMPILER_VERSION" == *-unpushed ]] || grep -Eq "^Your branch is ahead of 'origin/main' by [1-9][0-9]* commits?\\." "$OUT/upstream-readme.txt"; then
  echo "UPSTREAM_SOURCE_PUBLICATION=UNPUSHED"
  echo "PROBE_FATAL=upstream_source_unpublished"
  exit 21
fi
echo "UPSTREAM_SOURCE_PUBLICATION=PUBLISHED"
[[ "$SOURCE_COMMIT" == "$EXPECTED_SOURCE_COMMIT" ]] || {
  echo "PROBE_FATAL=source_commit_mismatch"
  exit 5
}
[[ "$BUILD_COMMIT" == "$EXPECTED_BUILD_COMMIT" ]] || {
  echo "PROBE_FATAL=build_commit_mismatch"
  exit 19
}
[[ "$COMPILER_VERSION" == "$EXPECTED_COMPILER_VERSION" ]] || {
  echo "PROBE_FATAL=compiler_version_mismatch"
  exit 6
}
echo "SOURCE_COMMIT_CHECK=PASS"
echo "BUILD_COMMIT_CHECK=PASS"
echo "COMPILER_VERSION_PIN=PASS"

timeout 180s curl --fail --location --retry 3 --retry-delay 2 \
  "$ARCHIVE_URL" -o "$OUT/$ARCHIVE_NAME"
ACTUAL_ARCHIVE_SHA256=$(sha256sum "$OUT/$ARCHIVE_NAME" | awk '{print $1}')
echo "$ACTUAL_ARCHIVE_SHA256  $ARCHIVE_NAME" | tee "$OUT/archive.sha256"
[[ "$ACTUAL_ARCHIVE_SHA256" == "$EXPECTED_ARCHIVE_SHA256" ]] || {
  echo "PROBE_FATAL=archive_checksum_mismatch"
  exit 4
}
stat -c 'ARCHIVE_BYTES=%s' "$OUT/$ARCHIVE_NAME" | tee "$OUT/archive.size"
echo "ARCHIVE_CHECKSUM=PASS"
tar -xzf "$OUT/$ARCHIVE_NAME" -C "$OUT/install"
tar -tzf "$OUT/$ARCHIVE_NAME" > "$OUT/archive-contents.txt"
COMPILER=$(find "$OUT/install" -type f \( -name ppcrossx64 -o -name ppcx64 \) -print -quit)
[[ -n "$COMPILER" ]] || {
  find "$OUT/install" -maxdepth 5 -type f | sort > "$OUT/install-files.txt"
  echo "PROBE_FATAL=compiler_binary_not_found"
  exit 7
}
chmod +x "$COMPILER"
echo "COMPILER_PATH=$COMPILER"
"$COMPILER" -iVDW 2>&1 | tee "$OUT/compiler-version.txt"
grep -Fq "$EXPECTED_COMPILER_VERSION" "$OUT/compiler-version.txt" || {
  echo "PROBE_FATAL=compiler_binary_version_mismatch"
  exit 20
}
echo "COMPILER_BINARY_VERSION=PASS"
RTL_DIR=$(find "$OUT/install" -type f -name system.ppu -print -quit | xargs -r dirname)
[[ -n "$RTL_DIR" ]] || {
  find "$OUT/install" -type f -name '*.ppu' | head -200 > "$OUT/ppu-files.txt"
  echo "PROBE_FATAL=embedded_system_ppu_not_found"
  exit 8
}
echo "EMBEDDED_RTL_DIR=$RTL_DIR"

"$COMPILER" -Tembedded -Px86_64 -n -Fu"$RTL_DIR" \
  -FU"$OUT/units" -FE"$OUT/bin" -Cn -O- -al \
  "$ROOT/tests/fpc_embedded_probe.pas" > "$OUT/compile.txt" 2>&1
OBJ="$OUT/units/fpc_embedded_probe.o"
[[ -s "$OBJ" ]] || {
  echo "PROBE_FATAL=object_missing"
  exit 9
}
file "$OBJ" | tee "$OUT/object-format.txt"
nm -g "$OBJ" > "$OUT/object-global-symbols.txt"
nm -u "$OBJ" > "$OUT/object-undefined-symbols.txt" 2>&1 || true
objdump -h "$OBJ" > "$OUT/object-sections.txt"
objdump -r "$OBJ" > "$OUT/object-relocations.txt"
size "$OBJ" > "$OUT/object-size.txt"
echo "EMBEDDED_COMPILE=PASS"

# A Pascal PROGRAM exercises startup/initialization/finalization/threadvar
# hooks separately from the kernel-oriented UNIT path. Never stub these hooks.
PROGRAM_OUT="$OUT/program-probe"
mkdir -p "$PROGRAM_OUT/units" "$PROGRAM_OUT/bin"
"$COMPILER" -Tembedded -Px86_64 -n -Fu"$RTL_DIR" \
  -FU"$PROGRAM_OUT/units" -FE"$PROGRAM_OUT/bin" -Cn -O- -al \
  "$ROOT/tests/fpc_embedded_minimal_program.pas" > "$PROGRAM_OUT/compile.txt" 2>&1
PROGRAM_OBJ="$PROGRAM_OUT/units/fpc_embedded_minimal_program.o"
[[ -s "$PROGRAM_OBJ" ]] || {
  echo "PROBE_FATAL=program_probe_object_missing"
  exit 14
}
nm -u "$PROGRAM_OBJ" > "$PROGRAM_OUT/undefined-symbols.txt" 2>&1 || true
for symbol in 'FINALIZE$_$OBJPAS' 'INIT$_$SYSTEM' \
  'THREADVARLIST_$SYSTEM$indirect' 'fpc_do_exit' 'fpc_initializeunits' 'wsm_cons'; do
  grep -Fq "$symbol" "$PROGRAM_OUT/undefined-symbols.txt" || {
    echo "PROGRAM_HOOK_MISSING=$symbol"
    exit 15
  }
done
echo "PROGRAM_STARTUP_HOOKS=5"
echo "PROGRAM_UNDEFINED_SYMBOLS=$(wc -l < "$PROGRAM_OUT/undefined-symbols.txt")"

FEATURE_OUT="$OUT/program-features-probe"
mkdir -p "$FEATURE_OUT/units" "$FEATURE_OUT/bin"
"$COMPILER" -Tembedded -Px86_64 -n -Fu"$RTL_DIR" \
  -FU"$FEATURE_OUT/units" -FE"$FEATURE_OUT/bin" -Cn -O- -al \
  "$ROOT/tests/fpc_embedded_program_features.pas" > "$FEATURE_OUT/compile.txt" 2>&1
FEATURE_OBJ="$FEATURE_OUT/units/fpc_embedded_program_features.o"
[[ -s "$FEATURE_OBJ" ]] || {
  echo "PROBE_FATAL=program_features_object_missing"
  exit 16
}
nm -u "$FEATURE_OBJ" > "$FEATURE_OUT/undefined-symbols.txt" 2>&1 || true
for symbol in 'FPC_THREADVAR_RELOCATE' 'THREADVARLIST_$SYSTEM$indirect' \
  'fpc_raiseexception' 'fpc_catches' 'fpc_setjmp' 'fpc_raise_nested' \
  'fpc_pushexceptaddr' 'fpc_popaddrstack' 'fpc_doneexception'; do
  grep -Fq "$symbol" "$FEATURE_OUT/undefined-symbols.txt" || {
    echo "PROGRAM_FEATURE_HOOK_MISSING=$symbol"
    exit 17
  }
done
echo "PROGRAM_EXCEPTION_THREADVAR_HOOKS=CLASSIFIED"
echo "PROGRAM_FEATURE_UNDEFINED_SYMBOLS=$(wc -l < "$FEATURE_OUT/undefined-symbols.txt")"

FPC_ASM="$OUT/units/fpc_embedded_probe.s"
[[ -s "$FPC_ASM" ]] || {
  echo "PROBE_FATAL=generated_assembly_missing"
  exit 10
}
cp "$FPC_ASM" "$OUT/fpc-generated-assembly.s"
require_abi_pattern() {
  local pattern="$1"
  if ! grep -Eq "$pattern" "$FPC_ASM"; then
    echo "MS_ABI_PATTERN_MISSING=$pattern"
    exit 12
  fi
}
require_abi_pattern 'movq[[:space:]]+[$]4,%r9'
require_abi_pattern 'movq[[:space:]]+[$]3,%r8'
require_abi_pattern 'movq[[:space:]]+[$]2,%rdx'
require_abi_pattern 'movq[[:space:]]+[$]1,%rcx'
require_abi_pattern 'call[[:space:]]+[*]'
require_abi_pattern 'movq[[:space:]]+%rcx,-8[(]%rbp[)]'
require_abi_pattern 'movq[[:space:]]+%rdx,-16[(]%rbp[)]'
require_abi_pattern 'leaq[[:space:]]+-80[(]%rsp[)],%rsp'
echo "MS_ABI_DISASSEMBLY=PASS"

as --64 "$ROOT/tests/fpc_embedded_entry.s" -o "$OUT/units/fpc_embedded_entry.o"
ld --gc-sections -T "$ROOT/src/linker.ld" -Map="$OUT/embedded-link.map" \
  -o "$OUT/embedded-link.elf" "$OUT/units/fpc_embedded_entry.o" "$OBJ"
file "$OUT/embedded-link.elf" > "$OUT/final-format.txt"
nm -u "$OUT/embedded-link.elf" > "$OUT/final-undefined-symbols.txt" 2>&1 || true
nm -g "$OUT/embedded-link.elf" > "$OUT/final-global-symbols.txt"
objdump -d "$OUT/embedded-link.elf" > "$OUT/final-disassembly.txt"
size "$OUT/embedded-link.elf" > "$OUT/final-size.txt"
[[ ! -s "$OUT/final-undefined-symbols.txt" ]] || {
  cat "$OUT/final-undefined-symbols.txt"
  echo "PROBE_FATAL=final_undefined_symbols"
  exit 13
}
echo "FREESTANDING_LINK=PASS"
echo "FINAL_UNDEFINED_SYMBOLS=NONE"
echo "QEMU_WITNESS=DEFERRED_TO_KERNEL_PROBE"
echo "P0_SCOPE=BOUNDED_UNIT_ONLY"
echo "FPC_EMBEDDED_PROBE=PASS"
