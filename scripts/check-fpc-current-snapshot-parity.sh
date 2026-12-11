#!/usr/bin/env bash
# A6 step 6 — current published FPC snapshot, exact source identity, and
# three-repeat embedded Pascal/QEMU parity. This is an isolated test profile;
# official repository toolchain pins are intentionally not modified.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BASE="$ROOT/target/fpc-embedded-probe"
PARITY_OUT="$ROOT/target/fpc-embedded-parity-current"
README_URL="https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-embedded/README-fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux"
ARCHIVE_URL="https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-embedded/fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux.tar.gz"

EXPECTED_SOURCE_COMMIT="b3851abdac1dc94b755f2b8a165dae56033bf9b3"
EXPECTED_BUILD_COMMIT="712d9f81225c1da6d5e5feb3922d71f18df33778"
EXPECTED_COMPILER_VERSION="3.3.1-22600-gb3851abdac"
EXPECTED_ARCHIVE_SHA256="b576c3bf7a61eb127ca1765dfc97ca50e06849e25f2387e97c1cf8a107062e86"

fail() { echo "A6-CURRENT-FPC-FAIL: $1" >&2; exit 1; }
infra() { echo "A6-CURRENT-FPC-INFRA: $1" >&2; exit 75; }

echo "A6_CURRENT_SNAPSHOT_PARITY=START"
echo "SOURCE_COMMIT=$EXPECTED_SOURCE_COMMIT"
echo "BUILD_COMMIT=$EXPECTED_BUILD_COMMIT"
echo "COMPILER_VERSION=$EXPECTED_COMPILER_VERSION"
echo "ARCHIVE_SHA256_EXPECTED=$EXPECTED_ARCHIVE_SHA256"

if ! command -v qemu-system-x86_64 >/dev/null || ! compgen -G '/usr/share/OVMF/OVMF_CODE*.fd' >/dev/null; then
  if ! sudo apt-get update || ! sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends     qemu-system-x86 ovmf mtools dosfstools gdisk binutils file curl git; then
    infra "unable to install bounded QEMU/OVMF/FPC image dependencies"
  fi
fi

mkdir -p "$BASE/install" "$BASE/units" "$BASE/bin"
if ! timeout 180s curl --fail --location --retry 1 --retry-delay 2 "$README_URL" -o "$BASE/current-readme.txt"; then
  infra "unable to retrieve current FPC snapshot README after retry"
fi

source_commit="$(awk '/^fpcsrc git config is / {want=1; next} want && /^commit / {print $2; exit}' "$BASE/current-readme.txt")"
build_commit="$(awk '/git config is https:.*fpc\/build\.git/ {want=1; next} want && /^commit / {print $2; exit}' "$BASE/current-readme.txt")"
compiler_version="$(sed -n 's/^ppcrossx64 -iVDW output is: //p' "$BASE/current-readme.txt" | head -1 | awk '{print $NF}')"
[[ "$source_commit" == "$EXPECTED_SOURCE_COMMIT" ]] || fail "published fpcsrc commit changed: $source_commit"
[[ "$build_commit" == "$EXPECTED_BUILD_COMMIT" ]] || fail "published FPC build commit changed: $build_commit"
[[ "$compiler_version" == "$EXPECTED_COMPILER_VERSION" ]] || fail "published compiler version changed: $compiler_version"
[[ "${compiler_version##*-g}" == "${source_commit:0:10}" ]] || fail "compiler version suffix does not match source commit"
echo "README_SOURCE_VERSION_IDENTITY=PASS"

if ! timeout 180s curl --fail --location --retry 1 --retry-delay 2 "$ARCHIVE_URL" -o "$BASE/current-fpc.tar.gz"; then
  infra "unable to download current FPC snapshot archive after retry"
fi
archive_sha="$(sha256sum "$BASE/current-fpc.tar.gz" | awk '{print $1}')"
[[ "$archive_sha" == "$EXPECTED_ARCHIVE_SHA256" ]] || fail "current FPC archive digest changed: $archive_sha"
echo "ARCHIVE_SHA256=$archive_sha"
echo "ARCHIVE_DIGEST=PASS"

tar -tzf "$BASE/current-fpc.tar.gz" > "$BASE/current-archive-contents.txt" || fail "current FPC archive is not a valid gzip tar"
tar -xzf "$BASE/current-fpc.tar.gz" -C "$BASE/install" || fail "current FPC archive extraction failed"

COMPILER="$BASE/install/bin/x86_64-linux/ppcrossx64"
RTL_DIR="$BASE/install/units/x86_64-embedded/rtl"
[[ -x "$COMPILER" ]] || fail "expected x86_64-embedded compiler path missing"
[[ -s "$RTL_DIR/system.ppu" ]] || fail "expected embedded RTL system.ppu missing"
"$COMPILER" -iVDW > "$BASE/current-compiler-version.txt" 2>&1 || fail "current embedded compiler cannot report identity"
grep -Fq "$EXPECTED_COMPILER_VERSION" "$BASE/current-compiler-version.txt" || fail "compiler binary does not match current source/version pin"
echo "COMPILER_BINARY_IDENTITY=PASS"

git init "$BASE/fpc-source-verification" >/dev/null
git -C "$BASE/fpc-source-verification" remote add origin https://gitlab.com/freepascal.org/fpc/source.git
if ! timeout 180s git -C "$BASE/fpc-source-verification" fetch --depth=1 origin "$EXPECTED_SOURCE_COMMIT"; then
  infra "cannot fetch advertised FPC source commit after one attempt"
fi
[[ "$(git -C "$BASE/fpc-source-verification" rev-parse FETCH_HEAD)" == "$EXPECTED_SOURCE_COMMIT" ]] || fail "public source commit verification mismatch"
echo "SOURCE_COMMIT_FETCH=PASS"

python3 - "$BASE/current-snapshot-identity.json" "$EXPECTED_SOURCE_COMMIT" "$EXPECTED_BUILD_COMMIT" "$EXPECTED_COMPILER_VERSION" "$archive_sha" <<'PY'
import json, sys
path, source, build, version, archive = sys.argv[1:]
record = {
  "schema": "wsm-fpc-current-snapshot-profile/1",
  "source_commit": source,
  "build_commit": build,
  "compiler_version": version,
  "archive_sha256": archive,
  "source_commit_fetch_verified": True,
  "compiler_binary_matches_readme": True,
  "official_repository_pin_changed": False,
  "parity_gate": "scripts/check-fpc-embedded-parity.sh",
  "repeats": 3,
}
with open(path, "w", encoding="utf-8") as f:
  json.dump(record, f, sort_keys=True, separators=(",", ":"))
  f.write("\n")
PY

export WSM_P2_REPEATS=3
export WSM_P2_OUT_DIR="$PARITY_OUT"
echo "P2_REPEATS=3"
if ! bash scripts/check-fpc-embedded-parity.sh; then
  fail "three-repeat embedded Pascal/ASM QEMU parity gate returned nonzero"
fi
echo "A6_CURRENT_SNAPSHOT_PARITY=PASS"
