#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PIN_FILE="$ROOT/target-abi-pin.lisp"
RUNTIME="$ROOT/src/runtime.s"

PIN=$(sed -n 's/.*(commit \. "\([0-9a-f]\{40\}\)").*/\1/p' "$PIN_FILE")
SCHEMA=$(sed -n 's/.*(schema \. "\([^"]*\)").*/\1/p' "$PIN_FILE")
VERSION=$(sed -n 's/.*(version \. \([0-9][0-9]*\)).*/\1/p' "$PIN_FILE")
EXPECTED_SHA=$(sed -n 's/.*(projection-sha256 \. "\([0-9a-f]\{64\}\)").*/\1/p' "$PIN_FILE")

[ -n "$PIN" ] && [ -n "$SCHEMA" ] && [ -n "$VERSION" ] && [ -n "$EXPECTED_SHA" ] || {
  echo "target ABI pin is incomplete" >&2
  exit 1
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

git -C "$TMP" init -q
git -C "$TMP" remote add origin https://github.com/juv4uk/wsm-target-contract.git
git -C "$TMP" fetch -q --depth 1 origin "$PIN"
git -C "$TMP" checkout -q FETCH_HEAD
ACTUAL=$(git -C "$TMP" rev-parse HEAD)
[ "$ACTUAL" = "$PIN" ] || {
  echo "target ABI pin mismatch: expected=$PIN actual=$ACTUAL" >&2
  exit 1
}

PROJECTION="$TMP/target-contract.lisp"
TARGET_SOURCE="$TMP/wsm-os-target/src/lib.rs"
ACTUAL_SHA=$(sha256sum "$PROJECTION" | awk '{print $1}')
[ "$ACTUAL_SHA" = "$EXPECTED_SHA" ] || {
  echo "target ABI projection digest mismatch" >&2
  echo "expected=$EXPECTED_SHA" >&2
  echo "actual=$ACTUAL_SHA" >&2
  exit 1
}

grep -Fq "(schema . \"$SCHEMA\")" "$PROJECTION"
grep -Fq "(version . $VERSION)" "$PROJECTION"
grep -Fq "(semantics . sens-contract-12)" "$PROJECTION"
grep -Fq 'juv4uk/sens:contracts/language-contract-12.lisp' "$PROJECTION"
grep -Fq "(kinds-defined-so-far . (string game-handle rational predicate-bit))" "$PROJECTION"
grep -Fq "(current-predicate-operations . ((atom-import . wsm_atom_predicate_bit) (eq-import . wsm_eq_predicate_bit)" "$PROJECTION"
grep -Fq "wsm_atom_predicate_bit" "$PROJECTION"
grep -Fq "wsm_eq_predicate_bit" "$PROJECTION"
if grep -Fq "wsm_atom " "$PROJECTION" || grep -Fq "wsm_eq " "$PROJECTION"; then
  echo "legacy truth-valued atom/eq imports remain in active target ABI" >&2
  exit 1
fi
grep -Fq "wsm_predicate_bit_0" "$PROJECTION"
grep -Fq "wsm_predicate_bit_1" "$PROJECTION"
grep -Fq "wsm_predicate_bit_bits" "$PROJECTION"
for import in wsm_rational_new wsm_rational_numerator wsm_rational_denominator; do
  grep -Fq "$import" "$PROJECTION" || {
    echo "pinned target projection omitted Rational import: $import" >&2
    exit 1
  }
done

# Wire tag and boxed-kind numeric discriminant are taken from the pinned target source.
grep -Fq "(boxed . 7)" "$PROJECTION"
grep -Fq "Boxed = 7," "$TARGET_SOURCE"
grep -Fq "Rational = 3," "$TARGET_SOURCE"
grep -Eq '^[[:space:]]*\.set WSM_TAG_BOXED,[[:space:]]*7([[:space:]]|$)' "$RUNTIME"
grep -Eq '^[[:space:]]*\.set WSM_BOXED_KIND_RATIONAL,[[:space:]]*3([[:space:]]|$)' "$RUNTIME"
for symbol in wsm_rational_new wsm_rational_numerator wsm_rational_denominator; do
  grep -Fq ".globl $symbol" "$RUNTIME" || {
    echo "runtime does not export pinned Rational import: $symbol" >&2
    exit 1
  }
done

if grep -Eiq 'sid8|sens8|function8|wsm_sid8_' "$PROJECTION"; then
  echo "retired flat-eight identity leaked into active target projection" >&2
  exit 1
fi

# Contract 12 D1 machine imports must return exact runtime-owned PredicateBits.
grep -Fq ".globl wsm_atom_predicate_bit" "$RUNTIME"
grep -Fq ".globl wsm_eq_predicate_bit" "$RUNTIME"
grep -Fq "jmp wsm_predicate_bit_1" "$RUNTIME"
grep -Fq "jmp wsm_predicate_bit_0" "$RUNTIME"
grep -Fq "movl \$ERR_TYPE, %esi" "$RUNTIME"

echo "TARGET-ABI-V${VERSION}-CONTRACT12-PASS pin=$PIN schema=$SCHEMA version=$VERSION sha256=$ACTUAL_SHA"
