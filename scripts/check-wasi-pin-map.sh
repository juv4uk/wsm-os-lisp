#!/usr/bin/env bash
# Verify that the Rust/WASI substrate pin and the cross-repo pin map stay exact.
# Language policy stays open (ADR-009); this gate pins toolchain and provenance,
# never language semantics.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
fail() { printf 'WASI-PIN-MAP-FAIL: %s\n' "$1" >&2; exit 1; }

[[ -s rust-toolchain.toml ]] || fail "missing rust-toolchain.toml"
grep -Fq 'channel = "1.100.1"' rust-toolchain.toml || fail "Rust toolchain channel is not pinned to 1.100.1"
for target in x86_64-pc-windows-msvc x86_64-unknown-none x86_64-unknown-uefi wasm32-wasip1 wasm32-unknown-unknown; do
  grep -Fq "\"$target\"" rust-toolchain.toml || fail "missing Rust target $target"
done

workflow=".github/workflows/sync-my-lisp-contract.yml"
[[ -s "$workflow" ]] || fail "missing $workflow"
grep -Fq 'sync-language-contract.yml@5a25ff3946b1e79d88adb8e9a276f33eb9c7c1a5' "$workflow" || fail "sync workflow is not pinned"
grep -Fq 'verify-language-contract.yml@5a25ff3946b1e79d88adb8e9a276f33eb9c7c1a5' "$workflow" || fail "verify workflow is not pinned"
if grep -Eq '@(main|master)([[:space:]]|$)' "$workflow"; then
  fail "floating @main/@master ref in $workflow"
fi

manifest="refs/wsm-lazarus-pin.lisp"
grep -Fq '(nested-sens-pin . "2c498b35af53c085450eac6f51b87facf7f9aa47")' "$manifest" || fail "Lazarus nested SENS pin changed"
grep -Fq '(nested-sens-contract . "12.0")' "$manifest" || fail "nested SENS contract label is not 12.0"
if grep -Fq '(nested-sens-contract . "9.0")' "$manifest"; then
  fail "old contract label returned in $manifest"
fi

if grep -Fq '48f9b156...' docs/archive/AGENTS-2026-12-29.md; then
  fail "truncated fixture CML SHA in docs/archive/AGENTS-2026-12-29.md"
fi
grep -Fq '48f9b1566f899a48132bbff44ecf33f816e2cbd9' docs/archive/AGENTS-2026-12-29.md || fail "full fixture CML SHA missing from docs/archive/AGENTS-2026-12-29.md"

[[ -s docs/WASI-ECOSYSTEM-PINS.md ]] || fail "missing cross-repo pin map"
grep -Fq 'b2176f95e1965d6c3c425dd42bde95958d5d4469' docs/WASI-ECOSYSTEM-PINS.md || fail "pin map lost target ABI pin"
grep -Fq '004362ea3dbda8a0d2f73eb69c5b7ae43e07a609' docs/WASI-ECOSYSTEM-PINS.md || fail "pin map lost CML pin"
grep -Fq 'NOT' docs/ADR-010-RUST-WASI-SUBSTRATE-WITNESS.md || fail "ADR-010 must keep honest evidence status"

# Owner directive 2026-11-29: the language contract is 12.0 everywhere.
# Older versions may appear only as archived provenance, never as the active
# contract. Pin this in the gate instead of relying on prose discipline.
contract_files=(
  AGENTS.md
  README.md
  docs/TARGET-ABI.md
  docs/ADR-009-OPEN-LANGUAGE-AND-CODE-REUSE.md
  docs/ADR-010-RUST-WASI-SUBSTRATE-WITNESS.md
  docs/LAZARUS-CODE-REUSE.md
  docs/WASI-ECOSYSTEM-PINS.md
  refs/wsm-lazarus-pin.lisp
  contracts/cml.lock
  contracts/my-lisp/language-contract.lisp
  .github/workflows/current-sens-x86-qemu.yml
  scripts/project-qemu-observation-to-sens-conformance.py
)
for path in "${contract_files[@]}"; do
  [[ -s "$path" ]] || fail "missing contract-bearing file $path"
  if grep -Eqi 'Contract (9|10|11)(\.[0-9]+)?|11\.8-era|11\.9-era' "$path"; then
    fail "older language contract version in $path; the active contract is 12.0"
  fi
done
grep -Fq '(major . "12")' contracts/my-lisp/language-contract.lisp || fail "local contract record is not major 12"
grep -Fq '"sens_contract_version": "12.0"' .github/workflows/current-sens-x86-qemu.yml || fail "QEMU witness manifest contract is not 12.0"
grep -Fq '"contract": "12.0"' scripts/project-qemu-observation-to-sens-conformance.py || fail "conformance projector selftest contract is not 12.0"

printf 'WASI-PIN-MAP-PASS: rust=1.100.1, 5 targets, CI sens=%s, nested-sens=Contract 12.0, contract=12 everywhere\n' \
  '5a25ff3946b1e79d88adb8e9a276f33eb9c7c1a5'
