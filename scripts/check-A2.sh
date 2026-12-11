#!/usr/bin/env bash
# A2 — fail closed while the pinned CML SENS snapshot predates Contract 12.0.
set -euo pipefail
cd "$(dirname "$0")/.."
lock="contracts/cml.lock"
expected_cml="004362ea3dbda8a0d2f73eb69c5b7ae43e07a609"
expected_sens="d0787a40fcea36501747732aa61b6de19fe29c70"
grep -Fq "(cml-revision \"$expected_cml\")" "$lock" || { echo "A2-PIN-FAIL: unexpected CML revision; check provenance" >&2; exit 1; }
grep -Fq "(sens-submodule-revision \"$expected_sens\")" "$lock" || { echo "A2-PIN-FAIL: unexpected SENS revision; require upstream handoff" >&2; exit 1; }
grep -Fq "snapshot predating Contract 12.0" "$lock" || { echo "A2-PIN-FAIL: lock no longer states SENS contract status" >&2; exit 1; }
echo "A2-CML-MIGRATION-FAIL: CML $expected_cml still pins pre-Contract-12 SENS $expected_sens; no root AST/IR migration witness is admitted."
exit 1
