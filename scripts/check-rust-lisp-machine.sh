#!/usr/bin/env bash
# Replay the pinned wsm-lazarus G3.2 result records through the Rust Lisp
# machine on wasm32-wasip1. This is a substrate witness, not a semantic authority.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
fail() { printf 'RUST-LISP-MACHINE-FAIL: %s\n' "$1" >&2; exit 1; }

ORACLE="evidence/lazarus-nativeeval-g3-2/witness.json"
EXPECTED_ORACLE_SHA="b89a7b5d76ab43cdd5091b7294064a3ad196a7995656438a51e3af9679483d78"
WASM="target/wasm32-wasip1/release/wsm-core.wasm"
OUT="evidence/rust-lisp-machine/witness.json"

command -v cargo >/dev/null || fail "cargo is not available"
rustc --version | grep -Fq '1.100.1' || fail "pinned Rust toolchain 1.100.1 is not active"
cargo --version | grep -Eq '^cargo 1\.100\.1 ' || fail "pinned Cargo 1.100.1 is not active"

if command -v sha256sum >/dev/null; then
  ORACLE_SHA="$(sha256sum "$ORACLE" | awk '{print $1}')"
else
  fail "sha256sum is required to verify the pinned oracle"
fi
[[ "$ORACLE_SHA" == "$EXPECTED_ORACLE_SHA" ]] || fail "pinned oracle SHA-256 changed: $ORACLE_SHA"

cargo test --locked -p wsm-core --lib

# Compile the privileged x86 port-I/O backend as a bare-metal target. The
# ordinary host tests above exercise only the mock register transport.
rustup target add x86_64-unknown-none
cargo check --locked --lib -p wsm-core --target x86_64-unknown-none

cargo build --locked --release -p wsm-core --target wasm32-wasip1
[[ -s "$WASM" ]] || fail "WASI module was not produced"
MODULE_SHA="$(sha256sum "$WASM" | awk '{print $1}')"

# The library itself must stay target-neutral: no WASI import lives in `core`.
cargo build --locked --release -p wsm-core --lib --target wasm32-unknown-unknown

# Runtime version is part of the witness: a different Wasmtime is a different
# observation even when the module bytes are identical.
# Capture the tree before grepping: with `pipefail`, an early `grep -q` exit
# can turn cargo's SIGPIPE into a false dependency-pin failure on Linux.
HOST_TREE="$(cargo tree --locked -p wsm-host --depth 1 2>&1)" \
  || fail "cargo tree could not resolve wsm-host dependencies"
grep -Fq 'wasmtime v51.0.0' <<<"$HOST_TREE" \
  || fail "pinned Wasmtime 51.0.0 is not in the dependency graph"

# The linker emits the module with wasi-libc startup; verify the semantic
# surface independently with `wasm-tools`/`wasm-objdump` when available.
if command -v wasm-objdump >/dev/null 2>&1; then
  wasm-objdump -x "$WASM" 2>/dev/null | grep -F 'wasi_snapshot_preview1' >/dev/null \
    || fail "WASI import module name is missing"
fi

cargo build --locked --release -p wsm-host
cargo run --locked --release -p wsm-host -- \
  --wasm "$WASM" \
  --witness "$ORACLE" \
  --module-sha256 "$MODULE_SHA" \
  --oracle-sha256 "$ORACLE_SHA" \
  --out "$OUT"

[[ -s "$OUT" ]] || fail "host witness was not written"
grep -Fq '"status": "PASS"' "$OUT" || fail "host witness did not pass"
grep -Fq '"language_contract": "12.0"' "$OUT" || fail "host witness has no Contract 12.0 label"
grep -Fq "$MODULE_SHA" "$OUT" || fail "host witness does not pin the module SHA-256"
grep -Fq "$ORACLE_SHA" "$OUT" || fail "host witness does not pin the oracle SHA-256"

printf 'RUST-LISP-MACHINE-PASS: oracle=%s module_sha256=%s\n' \
  "$EXPECTED_ORACLE_SHA" "$MODULE_SHA"
