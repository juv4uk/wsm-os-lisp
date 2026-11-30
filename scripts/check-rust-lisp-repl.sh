#!/usr/bin/env bash
# Interactive host REPL witness: feed pinned SENS projections line by line into
# the same WASI core used by check-rust-lisp-machine.sh. This is a host mechanism
# witness; every expected byte still comes from the pinned oracle.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
fail() { printf 'RUST-LISP-REPL-FAIL: %s\n' "$1" >&2; exit 1; }

WASM="target/wasm32-wasip1/release/wsm-core.wasm"
ORACLE="evidence/lazarus-nativeeval-g3-2/witness.json"

command -v cargo >/dev/null || fail "cargo is not available"
command -v python3 >/dev/null || fail "python3 is required to derive expected bytes"
[[ -s "$WASM" ]] || fail "WASI core module is missing; run check-rust-lisp-machine.sh first"
[[ -s "$ORACLE" ]] || fail "pinned oracle is missing"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

python3 - "$ORACLE" "$TMP_DIR/input" "$TMP_DIR/expected.stdout" "$TMP_DIR/expected.stderr" <<'PY'
import json
import sys

oracle_path, input_path, stdout_path, stderr_path = sys.argv[1:]
with open(oracle_path, encoding="utf-8") as handle:
    document = json.load(handle)
records = {record["source_projection"]: record for record in document["records"]}

# Three accepted projections, one pinned rejection, then another accepted
# projection: the REPL must continue after the rejection.
sources = ["()", "так", "(як-є кіт)", "(перше ())", "(сполучити так ())"]
missing = [source for source in sources if source not in records]
if missing:
    raise SystemExit(f"missing pinned records: {missing}")

with open(input_path, "w", encoding="utf-8", newline="\n") as handle:
    for source in sources:
        handle.write(source + "\n")

expected_stdout = "".join(
    records[source]["sens_stdout"]
    for source in sources
    if records[source]["sens_exit"] == 0
)
expected_stderr = "".join(
    records[source]["sens_stderr"]
    for source in sources
    if records[source]["sens_exit"] != 0
)
with open(stdout_path, "wb") as handle:
    handle.write(expected_stdout.encode("utf-8"))
with open(stderr_path, "wb") as handle:
    handle.write(expected_stderr.encode("utf-8"))
PY

HOST_BIN="target/release/wsm-host"
if [[ ! -x "$HOST_BIN" ]]; then
  HOST_BIN="target/release/wsm-host.exe"
fi
[[ -x "$HOST_BIN" ]] || fail "wsm-host binary is missing; run check-rust-lisp-machine.sh first"
"$HOST_BIN" --wasm "$WASM" --repl \
  <"$TMP_DIR/input" >"$TMP_DIR/actual.stdout" 2>"$TMP_DIR/actual.stderr"

if ! cmp -s "$TMP_DIR/expected.stdout" "$TMP_DIR/actual.stdout"; then
  diff -u "$TMP_DIR/expected.stdout" "$TMP_DIR/actual.stdout" || true
  fail "REPL stdout differs from pinned SENS result records"
fi
if ! cmp -s "$TMP_DIR/expected.stderr" "$TMP_DIR/actual.stderr"; then
  diff -u "$TMP_DIR/expected.stderr" "$TMP_DIR/actual.stderr" || true
  fail "REPL stderr differs from pinned SENS rejection record"
fi
[[ -s "$TMP_DIR/actual.stderr" ]] || fail "pinned rejection produced no stderr"

printf 'RUST-LISP-REPL-PASS: 5 lines, 4 accepted + 1 rejection, byte-exact streams\n'
