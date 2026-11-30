#!/usr/bin/env bash
# Cross-substrate parity over the same pinned wsm-lazarus G3.2 record set:
# Rust/WASI byte-exact outcomes and the frozen FPC native outcomes are both
# checked against the same SENS result records. This does not claim a fresh FPC
# compile and does not advance any frozen pin.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
fail() { printf 'RUST-LISP-FPC-PARITY-FAIL: %s\n' "$1" >&2; exit 1; }

ORACLE="evidence/lazarus-nativeeval-g3-2/witness.json"
RUST_WITNESS="evidence/rust-lisp-machine/witness.json"
OUT="evidence/rust-lisp-fpc-parity/witness.json"
EXPECTED_ORACLE_SHA="b89a7b5d76ab43cdd5091b7294064a3ad196a7995656438a51e3af9679483d78"

command -v python3 >/dev/null || fail "python3 is required to compare pinned records"
[[ -s "$ORACLE" ]] || fail "pinned FPC witness is missing"
[[ -s "$RUST_WITNESS" ]] || fail "Rust/WASI witness is missing; run check-rust-lisp-machine.sh first"
command -v sha256sum >/dev/null || fail "sha256sum is required to verify the pinned oracle"
ORACLE_SHA="$(sha256sum "$ORACLE" | awk '{print $1}')"
[[ "$ORACLE_SHA" == "$EXPECTED_ORACLE_SHA" ]] || fail "pinned oracle SHA-256 changed: $ORACLE_SHA"

mkdir -p "$(dirname "$OUT")"
python3 - "$ORACLE" "$RUST_WITNESS" "$OUT" "$ORACLE_SHA" <<'PY'
import json
import sys

oracle_path, rust_path, out_path, oracle_sha = sys.argv[1:]

with open(oracle_path, encoding="utf-8") as handle:
    oracle = json.load(handle)
with open(rust_path, encoding="utf-8") as handle:
    rust = json.load(handle)

if oracle.get("schema") != "lazarus-native-d3-physical-witness/v1":
    raise SystemExit("unexpected frozen FPC witness schema")
if rust.get("status") != "PASS" or rust.get("language_contract") != "12.0":
    raise SystemExit("Rust/WASI witness is not a passing Contract 12.0 witness")
if rust.get("oracle", {}).get("sha256", "").lower() != oracle_sha:
    raise SystemExit("Rust/WASI witness pins a different oracle")

records = oracle.get("records", [])
cases = rust.get("cases", [])
if len(records) != 24 or len(cases) != 24:
    raise SystemExit(f"record count mismatch: FPC={len(records)} Rust={len(cases)}")
by_source = {record["source_projection"]: record for record in records}
if len(by_source) != len(records):
    raise SystemExit("duplicate source_projection in frozen FPC witness")

parity = []
positive = 0
negative = 0
for case in cases:
    source = case["source_projection"]
    record = by_source.get(source)
    if record is None:
        raise SystemExit(f"Rust case has no frozen FPC record: {source}")

    rust_ok = (
        case.get("matched") is True
        and case["actual_stdout"] == record["sens_stdout"]
        and case["actual_stderr"] == record["sens_stderr"]
        and case["actual_exit"] == record["sens_exit"]
    )
    if record["positive"]:
        positive += 1
        fpc_ok = (
            record["sens_exit"] == 0
            and record["native_exit"] == 0
            and record["native_stdout"] == record["sens_stdout"]
        )
    else:
        negative += 1
        fpc_ok = (
            record["sens_exit"] != 0
            and record["native_exit"] != 0
            and record["native_stdout"] == ""
            and "NATIVEEVAL-ERROR line=" in record["native_stderr"]
            and record["expected_error_fragment"] in record["sens_stderr"]
        )
    parity.append({
        "source_projection": source,
        "positive": record["positive"],
        "rust_byte_exact": rust_ok,
        "fpc_record_consistent": fpc_ok,
        "matched": rust_ok and fpc_ok,
    })
    if not (rust_ok and fpc_ok):
        raise SystemExit(f"cross-substrate parity failed for {source}")

if positive != 19 or negative != 5:
    raise SystemExit(f"unexpected parity split: positive={positive} negative={negative}")

document = {
    "schema": "wsm-rust-fpc-pinned-parity/1",
    "status": "PASS",
    "language_contract": "12.0",
    "comparison": (
        "frozen FPC native outcomes and Rust/WASI byte-exact outcomes against "
        "the same pinned SENS result records"
    ),
    "oracle": {
        "path": oracle_path,
        "sha256": oracle_sha,
        "schema": oracle["schema"],
        "sens_pin": oracle["sens_pin"],
    },
    "rust": {
        "path": rust_path,
        "host": rust["host"],
        "module_sha256": rust["module_sha256"],
        "import_allowlist": rust["import_allowlist"],
    },
    "fpc": {
        "path": oracle_path,
        "kind": "frozen record from wsm-lazarus pin",
        "fresh_fpc_compile": False,
    },
    "counts": {"records": 24, "positive": positive, "negative": negative},
    "cases": parity,
    "rust_only_fail_closed": rust["negative_unadmitted"],
}
with open(out_path, "w", encoding="utf-8", newline="\n") as handle:
    handle.write(json.dumps(document, ensure_ascii=False, indent=2) + "\n")
print(f"PARITY-RECORDS positive={positive} negative={negative} total={len(parity)}")
PY

grep -Fq '"status": "PASS"' "$OUT" || fail "parity witness did not pass"
grep -Fq '"schema": "wsm-rust-fpc-pinned-parity/1"' "$OUT" || fail "parity witness schema is missing"
grep -Fq '"language_contract": "12.0"' "$OUT" || fail "parity witness has no Contract 12.0 label"
grep -Fq "$ORACLE_SHA" "$OUT" || fail "parity witness does not pin the oracle SHA-256"

printf 'RUST-LISP-FPC-PARITY-PASS: 24 records (19 positive + 5 negative), oracle=%s\n' "$ORACLE_SHA"
