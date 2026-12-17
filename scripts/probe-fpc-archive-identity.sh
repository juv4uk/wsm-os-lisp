#!/usr/bin/env bash
# A6 step 2 — independently identify the published FPC embedded archive.
# This gate proves the snapshot's identity; it does not update the old repository pin.
set -euo pipefail

BASE_URL="https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-embedded"
ARCHIVE_NAME="fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux.tar.gz"
README_NAME="README-fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux"
PINNED_SOURCE_COMMIT="b3851abdac1dc94b755f2b8a165dae56033bf9b3"
PINNED_BUILD_COMMIT="712d9f81225c1da6d5e5feb3922d71f18df33778"
PINNED_ARCHIVE_SHA256="b576c3bf7a61eb127ca1765dfc97ca50e06849e25f2387e97c1cf8a107062e86"
PINNED_COMPILER_VERSION="3.3.1-22600-gb3851abdac"
OUT="${RUNNER_TEMP:-/tmp}/a6-fpc-archive-identity"
mkdir -p "$OUT"
cd "$OUT"

fail() { echo "A6-ARCHIVE-IDENTITY-FAIL: $1" >&2; exit 1; }
infra() { echo "A6-ARCHIVE-IDENTITY-INFRA: $1" >&2; exit 75; }

echo "A6_ARCHIVE_IDENTITY=START"
echo "ARCHIVE_URL=$BASE_URL/$ARCHIVE_NAME"
echo "PINNED_SOURCE_COMMIT=$PINNED_SOURCE_COMMIT"
echo "PINNED_BUILD_COMMIT=$PINNED_BUILD_COMMIT"
echo "PINNED_COMPILER_VERSION=$PINNED_COMPILER_VERSION"
echo "PINNED_ARCHIVE_SHA256=$PINNED_ARCHIVE_SHA256"

if ! timeout 180s curl --fail --location --retry 1 --retry-delay 2 \
  "$BASE_URL/$README_NAME" --output upstream-readme.txt; then
  infra "unable to fetch FPC README after one retry"
fi
echo "README_BYTES=$(wc -c < upstream-readme.txt)"
echo "README_SHA256=$(sha256sum upstream-readme.txt | awk '{print $1}')"
echo "UPSTREAM_README_BEGIN"
cat upstream-readme.txt
echo "UPSTREAM_README_END"

source_commit="$(awk '/^fpcsrc git config is / {want=1; next} want && /^commit / {print $2; exit}' upstream-readme.txt)"
build_commit="$(awk '/git config is https:.*fpc\/build\.git/ {want=1; next} want && /^commit / {print $2; exit}' upstream-readme.txt)"
readme_version="$(sed -n 's/^ppcrossx64 -iVDW output is: //p' upstream-readme.txt | head -1 | awk '{print $NF}')"
[[ "$source_commit" =~ ^[0-9a-f]{40}$ ]] || fail "README does not publish a full 40-character fpcsrc commit"
[[ "$build_commit" =~ ^[0-9a-f]{40}$ ]] || fail "README does not publish a full 40-character fpc/build commit"
if [[ "$readme_version" =~ ^3\.3\.1-[0-9]+-g([0-9a-f]{10})(-unpushed)?$ ]]; then
  version_source_prefix="${BASH_REMATCH[1]}"
  version_unpushed="${BASH_REMATCH[2]:-}"
else
  fail "README does not publish a recognizable compiler build identity"
fi
[[ "$version_source_prefix" == "${source_commit:0:10}" ]] || fail "README compiler build suffix does not match fpcsrc commit prefix"
source_published=true
if [[ -n "$version_unpushed" ]] || grep -Eq "^Your branch is ahead of 'origin/main' by [1-9][0-9]* commits?\." upstream-readme.txt; then
  source_published=false
fi
echo "PUBLISHED_SOURCE_COMMIT=$source_commit"
echo "PUBLISHED_BUILD_COMMIT=$build_commit"
echo "PUBLISHED_COMPILER_VERSION=$readme_version"
echo "README_SOURCE_VERSION_COHERENCE=PASS"

for copy in 1 2; do
  archive="archive-$copy.tar.gz"
  if ! timeout 180s curl --fail --location --retry 1 --retry-delay 2 \
    "$BASE_URL/$ARCHIVE_NAME" --output "$archive"; then
    infra "archive download $copy failed after one retry"
  fi
  sha256sum "$archive" | awk '{print $1}' > "archive-$copy.sha256"
  echo "ARCHIVE_${copy}_SHA256=$(cat "archive-$copy.sha256")"
done
archive_sha="$(cat archive-1.sha256)"
[[ "$archive_sha" == "$(cat archive-2.sha256)" ]] || fail "two downloads of the same URL produced different SHA-256 values"
echo "REPEAT_DOWNLOAD_SHA256=PASS"

tar -tzf archive-1.tar.gz > archive-contents.txt || fail "archive is not a readable gzip tar"
echo "ARCHIVE_FILE_COUNT=$(wc -l < archive-contents.txt)"
mkdir -p extracted
tar -xzf archive-1.tar.gz -C extracted || fail "archive extraction failed"
compiler="$(find extracted -type f \( -name ppcrossx64 -o -name ppcx64 \) -print -quit)"
[[ -n "$compiler" ]] || fail "archive contains no x86_64 FPC compiler binary"
chmod +x "$compiler"
"$compiler" -iVDW > compiler-version.txt 2>&1 || fail "compiler binary cannot report its version"
echo "COMPILER_BINARY_VERSION_BEGIN"
cat compiler-version.txt
echo "COMPILER_BINARY_VERSION_END"
binary_version="$(grep -Eo '3\.3\.1-[0-9]+-g[0-9a-f]{10}(-unpushed)?' compiler-version.txt | tail -1 || true)"
[[ "$binary_version" == "$readme_version" ]] || fail "compiler binary version does not match published README"
echo "BINARY_README_VERSION_MATCH=PASS"

source_fetch_verified=false
if [[ "$source_published" == true ]]; then
  git init source-check >/dev/null
  git -C source-check remote add origin https://gitlab.com/freepascal.org/fpc/source.git
  if ! timeout 180s git -C source-check fetch --depth=1 origin "$source_commit"; then
    infra "unable to fetch the advertised public fpcsrc commit after one retry"
  fi
  fetched_commit="$(git -C source-check rev-parse FETCH_HEAD)"
  [[ "$fetched_commit" == "$source_commit" ]] || fail "public fpcsrc fetch resolved to a different commit"
  source_fetch_verified=true
  echo "UPSTREAM_SOURCE_COMMIT_FETCH=PASS"
else
  echo "UPSTREAM_SOURCE_COMMIT_FETCH=BLOCKED_UNPUSHED"
fi

pin_compatible=true
if [[ "$source_commit" != "$PINNED_SOURCE_COMMIT" || "$build_commit" != "$PINNED_BUILD_COMMIT" || "$readme_version" != "$PINNED_COMPILER_VERSION" || "$archive_sha" != "$PINNED_ARCHIVE_SHA256" ]]; then
  pin_compatible=false
  echo "PIN_COMPATIBILITY=FAIL"
  echo "PIN_EXPECTED_SOURCE=$PINNED_SOURCE_COMMIT"
  echo "PIN_ACTUAL_SOURCE=$source_commit"
  echo "PIN_EXPECTED_BUILD=$PINNED_BUILD_COMMIT"
  echo "PIN_ACTUAL_BUILD=$build_commit"
  echo "PIN_EXPECTED_VERSION=$PINNED_COMPILER_VERSION"
  echo "PIN_ACTUAL_VERSION=$readme_version"
  echo "PIN_EXPECTED_ARCHIVE_SHA256=$PINNED_ARCHIVE_SHA256"
  echo "PIN_ACTUAL_ARCHIVE_SHA256=$archive_sha"
else
  echo "PIN_COMPATIBILITY=PASS"
fi

python3 - "$source_commit" "$build_commit" "$readme_version" "$archive_sha" "$compiler" "$PINNED_SOURCE_COMMIT" "$PINNED_BUILD_COMMIT" "$PINNED_COMPILER_VERSION" "$PINNED_ARCHIVE_SHA256" "$pin_compatible" "$source_published" "$source_fetch_verified" <<'PY'
import json, sys
(source, build, version, archive_sha, compiler,
 pinned_source, pinned_build, pinned_version, pinned_archive, pinned_source, pinned_build, pinned_version, pinned_archive,
 pin_compatible, source_published, source_fetch_verified) = sys.argv[1:]
record = {
    "schema": "wsm-fpc-archive-identity/4",
    "published_fpcsrc_commit": source,
    "published_build_commit": build,
    "published_compiler_version": version,
    "archive_sha256": archive_sha,
    "compiler_path_in_extraction": compiler,
    "repeat_downloads": 2,
    "repeat_sha256_equal": True,
    "archive_listed_and_extracted": True,
    "compiler_binary_matches_readme": True,
    "source_claimed_published": source_published == "true",
    "public_fpcsrc_commit_fetch_verified": source_fetch_verified == "true",
    "pinned_source_commit": pinned_source,
    "pinned_build_commit": pinned_build,
    "pinned_compiler_version": pinned_version,
    "pinned_archive_sha256": pinned_archive,
    "current_pin_matches_published_snapshot": pin_compatible == "true",
    "pin_changed": False,
}
with open("a6-archive-identity.json", "w", encoding="utf-8") as f:
    json.dump(record, f, sort_keys=True, separators=(",", ":"))
    f.write("\n")
PY
if [[ "$source_published" != true ]]; then
  echo "A6_ARCHIVE_IDENTITY=BLOCKED_UNPUSHED_SOURCE"
  exit 1
fi
if [[ "$pin_compatible" != true ]]; then
  echo "A6_ARCHIVE_IDENTITY=PIN_MISMATCH"
  exit 1
fi
echo "A6_ARCHIVE_IDENTITY=PASS"
