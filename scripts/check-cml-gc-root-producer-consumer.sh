#!/usr/bin/env bash
# Build a real pinned SENS -> CML PairConstruct producer and adapt its proved
# root records to the already-existing WSM GCRM-v1 QEMU consumer.
set -euo pipefail

if [[ $# -ne 4 ]]; then
  echo "usage: $0 <CML_ROOT> <TARGET_CONTRACT_ROOT> <WSM_ROOT> <OUT_DIR>" >&2
  exit 2
fi
CML_ROOT="$(realpath "$1")"
TARGET_ROOT="$(realpath "$2")"
WSM_ROOT="$(realpath "$3")"
OUT_DIR="$(mkdir -p "$4" && realpath "$4")"

CML_PIN="${CML_PIN:-c11f57fe2f08510bb79f8057de345923ebb1877e}"
TARGET_PIN="${TARGET_PIN:-a4b6c44f59385dce3b3fdef6e40847fb42798ed1}"

[[ "$(git -C "$CML_ROOT" rev-parse HEAD)" == "$CML_PIN" ]] || {
  echo "CML checkout does not match pinned revision $CML_PIN" >&2
  exit 1
}
[[ "$(git -C "$TARGET_ROOT" rev-parse HEAD)" == "$TARGET_PIN" ]] || {
  echo "target contract checkout does not match pinned revision $TARGET_PIN" >&2
  exit 1
}
SENS_PIN="${SENS_PIN:-d0787a40fcea36501747732aa61b6de19fe29c70}"
[[ "$(git -C "$CML_ROOT/external/sens" rev-parse HEAD)" == "$SENS_PIN" ]] || {
  echo "CML SENS submodule does not match contracts/cml.lock" >&2
  exit 1
}
grep -Eq '^[[:space:]]*\.[[:space:]]*=[[:space:]]*0x100000[[:space:]]*;' "$WSM_ROOT/src/linker.ld" || {
  echo "WSM linker text base changed; update PC_BASE deliberately" >&2
  exit 1
}

# CML depends on the pinned target contract as a Git dependency. Redirect that
# exact URL to the checked-out immutable commit so the build is reproducible.
git config --global url."file://${TARGET_ROOT}".insteadOf "https://github.com/juv4uk/wsm-target-contract.git"

SENS_EXPORT="$OUT_DIR/pinned-sens-compiler-export.txt"
(
  cd "$CML_ROOT/external/sens"
  cargo run --locked --quiet --manifest-path "$CML_ROOT/external/sens/Cargo.toml" \
    -p xtask -- compiler-export
) > "$SENS_EXPORT"

BUILD="$OUT_DIR/cargo-harness"
mkdir -p "$BUILD/src"
cat > "$BUILD/Cargo.toml" <<EOF
[package]
name = "wsm-cml-gc-root-producer"
version = "0.1.0"
edition = "2024"

[workspace]

[dependencies]
cml = { path = "$CML_ROOT" }
EOF
cp "$WSM_ROOT/scripts/cml-gc-root-producer.rs" "$BUILD/src/main.rs"

export CARGO_TARGET_DIR="$OUT_DIR/cargo-target"
export CARGO_NET_GIT_FETCH_WITH_CLI=true
SENS_COMPILER_EXPORT_FILE="$SENS_EXPORT" \
  cargo run --quiet --manifest-path "$BUILD/Cargo.toml" -- "$OUT_DIR"

CML_SHA="$(git -C "$CML_ROOT" rev-parse HEAD)"
SENS_SHA="$(git -C "$CML_ROOT/external/sens" rev-parse HEAD)"
TARGET_SHA="$(git -C "$TARGET_ROOT" rev-parse HEAD)"
python3 "$WSM_ROOT/scripts/pack-cml-gc-root-wire.py" \
  --manifest "$OUT_DIR/CML_GC_ROOT_MAP_V1.txt" \
  --assembly "$OUT_DIR/cml-generated.s" \
  --wire "$OUT_DIR/cml-gc-root-wire.bin" \
  --combined-assembly "$OUT_DIR/cml-wsm-gc-fixture.s" \
  --metadata "$OUT_DIR/cml-wsm-gc-fixture.json" \
  --cml-sha "$CML_SHA" \
  --sens-sha "$SENS_SHA" \
  --target-sha "$TARGET_SHA"

echo "CML-GC-ROOT-FIXTURE-PASS: $OUT_DIR/cml-wsm-gc-fixture.s"
