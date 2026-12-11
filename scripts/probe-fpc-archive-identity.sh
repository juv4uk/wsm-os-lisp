#!/usr/bin/env bash
# A6 step 2 — identify the currently published FPC embedded archive without
# changing the accepted pin. A source/version match plus repeatable bytes is
# required before any pin update is proposed.
set -euo pipefail

BASE_URL="https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-embedded"
ARCHIVE_NAME="fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux.tar.gz"
README_NAME="README-fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux"
EXPECTED_SOURCE_COMMIT="84cd293940dea626e257f3dd0a903d9243fbae2c"
EXPECTED_COMPILER_VERSION="3.3.1-22376-g84cd293940"
OUT="${RUNNER_TEMP:-/tmp}/a6-fpc-archive-identity"
mkdir -p "$OUT"
cd "$OUT"

fail() {
  echo "A6-ARCHIVE-IDENTITY-FAIL: $1" >&2
  exit 1
}
infra() {
  echo "A6-ARCHIVE-IDENTITY-INFRA: $1" >&2
  exit 75
}

echo "A6_ARCHIVE_IDENTITY=START"
echo "ARCHIVE_URL=$BASE_URL/$ARCHIVE_NAME"
echo "EXPECTED_SOURCE_COMMIT=$EXPECTED_SOURCE_COMMIT"
echo "EXPECTED_COMPILER_VERSION=$EXPECTED_COMPILER_VERSION"

if ! timeout 180s curl --fail --location --retry 1 --retry-delay 2 \
  "$BASE_URL/$README_NAME" --output upstream-readme.txt; then
  infra "unable to fetch pinned FPC README after one retry"
fi
echo "README_BYTES=$(wc -c < upstream-readme.txt)"
echo "README_SHA256=$(sha256sum upstream-readme.txt | awk '{print $1}')"
echo "UPSTREAM_README_BEGIN"
cat upstream-readme.txt
echo "UPSTREAM_README_END"
readme_has_full_source=0
readme_has_version=0
grep -Fq "$EXPECTED_SOURCE_COMMIT" upstream-readme.txt && readme_has_full_source=1 || true
grep -Fq "$EXPECTED_COMPILER_VERSION" upstream-readme.txt && readme_has_version=1 || true
echo "README_FULL_SOURCE_COMMIT=$readme_has_full_source"
echo "README_COMPILER_VERSION=$readme_has_version"

for copy in 1 2; do
  archive="archive-$copy.tar.gz"
  if ! timeout 180s curl --fail --location --retry 1 --retry-delay 2 \
    "$BASE_URL/$ARCHIVE_NAME" --output "$archive"; then
    infra "archive download $copy failed after one retry"
  fi
  sha256sum "$archive" | awk '{print $1}' > "archive-$copy.sha256"
  echo "ARCHIVE_$copy_SHA256=$(cat "archive-$copy.sha256")"
done

sha1="$(cat archive-1.sha256)"
sha2="$(cat archive-2.sha256)"
[[ "$sha1" == "$sha2" ]] || fail "two downloads of the same published URL produced different SHA-256 values"
echo "REPEAT_DOWNLOAD_SHA256=PASS"

if ! tar -tzf archive-1.tar.gz > archive-contents.txt; then
  fail "downloaded archive is not a readable gzip tar archive"
fi
echo "ARCHIVE_FILE_COUNT=$(wc -l < archive-contents.txt)"
mkdir -p extracted
if ! tar -xzf archive-1.tar.gz -C extracted; then
  fail "archive extraction failed"
fi
compiler="$(find extracted -type f \( -name ppcrossx64 -o -name ppcx64 \) -print -quit)"
[[ -n "$compiler" ]] || fail "archive contains no x86_64 FPC compiler binary"
chmod +x "$compiler"
if ! "$compiler" -iVDW > compiler-version.txt 2>&1; then
  fail "compiler binary cannot report its version"
fi
echo "COMPILER_BINARY_VERSION_BEGIN"
cat compiler-version.txt
echo "COMPILER_BINARY_VERSION_END"
binary_has_full_source=0
binary_has_version=0
grep -Fq "$EXPECTED_SOURCE_COMMIT" compiler-version.txt && binary_has_full_source=1 || true
grep -Fq "$EXPECTED_COMPILER_VERSION" compiler-version.txt && binary_has_version=1 || true
grep -R -a -F "$EXPECTED_SOURCE_COMMIT" extracted > source-commit-matches.txt 2>/dev/null || true
if [ -s source-commit-matches.txt ]; then
  echo "EXTRACTED_FULL_SOURCE_COMMIT_MATCH=PASS"
  binary_has_full_source=1
else
  echo "EXTRACTED_FULL_SOURCE_COMMIT_MATCH=ABSENT"
fi
echo "BINARY_FULL_SOURCE_COMMIT=$binary_has_full_source"
echo "BINARY_COMPILER_VERSION=$binary_has_version"
[[ "$readme_has_version" -eq 1 || "$binary_has_version" -eq 1 ]] \
  || fail "published README and compiler binary do not identify expected compiler version"
[[ "$readme_has_full_source" -eq 1 || "$binary_has_full_source" -eq 1 ]] \
  || fail "full 40-character source commit is absent from README and extracted compiler payload"
echo "UPSTREAM_SOURCE_AND_VERSION_IDENTITY=PASS"
echo "ARCHIVE_SHA256=$sha1"
echo "COMPILER_PATH=$compiler"

python3 - "$EXPECTED_SOURCE_COMMIT" "$EXPECTED_COMPILER_VERSION" "$sha1" "$compiler" <<'PY'
import json, sys
source, version, archive_sha, compiler = sys.argv[1:]
record = {
    "schema": "wsm-fpc-archive-identity/1",
    "source_commit": source,
    "compiler_version": version,
    "archive_sha256": archive_sha,
    "compiler_path_in_extraction": compiler,
    "repeat_downloads": 2,
    "repeat_sha256_equal": True,
    "archive_listed_and_extracted": True,
    "compiler_binary_version_verified": True,
    "full_source_commit_verified": True,
    "pin_changed": False,
}
with open("a6-archive-identity.json", "w", encoding="utf-8") as f:
    json.dump(record, f, sort_keys=True, separators=(",", ":"))
    f.write("\\n")
PY
echo "A6_ARCHIVE_IDENTITY=PASS"

