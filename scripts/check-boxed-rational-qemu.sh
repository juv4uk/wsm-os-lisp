#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
: "$CML_ROOT" "$TARGET_CONTRACT_ROOT"
if [[ -z "$CML_ROOT" || -z "$TARGET_CONTRACT_ROOT" ]]; then
  echo "BOXED-RATIONAL-CML-QEMU-FAIL: CML_ROOT and TARGET_CONTRACT_ROOT are required" >&2
  exit 2
fi

fail() {
  printf 'BOXED-RATIONAL-CML-QEMU-FAIL: %s\n' "$1" >&2
  exit 1
}

CML_PIN="3763d90c23130b112bc9e3eb4a2b12ef64984244"
SENS_PIN="d0787a40fcea36501747732aa61b6de19fe29c70"
CML_TARGET_DEP="a4b6c44f59385dce3b3fdef6e40847fb42798ed1"
WSM_TARGET_ABI_PIN="b2176f95e1965d6c3c425dd42bde95958d5d4469"
OUT_DIR="$ROOT_DIR/target/boxed-rational-cml-qemu"

for required in "$CML_ROOT/.git" "$CML_ROOT/external/sens/.git" "$TARGET_CONTRACT_ROOT/.git"; do
  [[ -e "$required" ]] || fail "missing pinned checkout $required"
done

[[ "$(git -C "$CML_ROOT" rev-parse HEAD)" == "$CML_PIN" ]] || fail "CML candidate SHA mismatch"
[[ "$(git -C "$CML_ROOT/external/sens" rev-parse HEAD)" == "$SENS_PIN" ]] || fail "CML SENS submodule SHA mismatch"
[[ "$(git -C "$TARGET_CONTRACT_ROOT" rev-parse HEAD)" == "$CML_TARGET_DEP" ]] || fail "CML target dependency SHA mismatch"

# The CML dependency commit is a documentation-only child of WSM's pinned v11
# target commit. Verify that the crate and generated ABI projection are exact.
git -C "$TARGET_CONTRACT_ROOT" cat-file -e "$WSM_TARGET_ABI_PIN^{commit}" || fail "pinned ABI v11 parent is absent from the complete target checkout"
TARGET_DEP_PARENT="$(git -C "$TARGET_CONTRACT_ROOT" rev-parse "$CML_TARGET_DEP^")"
[[ "$TARGET_DEP_PARENT" == "$WSM_TARGET_ABI_PIN" ]] || fail "CML target dependency is not a direct child of WSM ABI v11"
git -C "$TARGET_CONTRACT_ROOT" update-ref refs/heads/wsm-abi-v11 "$WSM_TARGET_ABI_PIN"
git -C "$TARGET_CONTRACT_ROOT" update-ref refs/heads/cml-target-a4 "$CML_TARGET_DEP"

changed_target_files="$(git -C "$TARGET_CONTRACT_ROOT" diff --name-only "$WSM_TARGET_ABI_PIN" "$CML_TARGET_DEP")"
[[ "$changed_target_files" == "README.md" ]] || fail "target dependency drift is not README-only: $changed_target_files"
git -C "$TARGET_CONTRACT_ROOT" diff --quiet "$WSM_TARGET_ABI_PIN" "$CML_TARGET_DEP" -- Cargo.toml crates/wsm-os-target target-contract.lisp || fail "CML target crate or ABI projection differs from WSM's v11 pin"

TARGET_PROJECTION_BLOB="$(git -C "$TARGET_CONTRACT_ROOT" rev-parse "$CML_TARGET_DEP:target-contract.lisp")"
PINNED_PROJECTION_BLOB="$(git -C "$TARGET_CONTRACT_ROOT" rev-parse "$WSM_TARGET_ABI_PIN:target-contract.lisp")"
[[ "$TARGET_PROJECTION_BLOB" == "$PINNED_PROJECTION_BLOB" ]] || fail "CML target projection is not byte-identical to WSM ABI v11"

grep -Fq "rev = \"$CML_TARGET_DEP\"" "$CML_ROOT/Cargo.toml" || fail "CML Cargo.toml target dependency revision differs from attested checkout"

# Redirect the candidate's exact Cargo git dependency to the checked-out object.
git config --global url."file://$TARGET_CONTRACT_ROOT".insteadOf "https://github.com/juv4uk/wsm-target-contract.git"
export CARGO_NET_GIT_FETCH_WITH_CLI=true

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR/manifest.json" "$OUT_DIR/cml-generated.s" "$OUT_DIR/cml-generated-renamed.s" \
  "$OUT_DIR/cml-generated.o" "$OUT_DIR/wrapper.s" "$OUT_DIR/fixture.s" "$OUT_DIR/fixture.o" \
  "$OUT_DIR/wsm-os-uefi.img" "$OUT_DIR/expected-transcript.txt" "$OUT_DIR/qemu-serial.txt"

# Cargo searches parent directories for a workspace. Keep the Git checkout
# verified above intact, but compile an exact copy outside the WSM workspace.
: "$RUNNER_TEMP"
CML_CHECKOUT_ROOT="$CML_ROOT"
CML_BUILD_ROOT="$RUNNER_TEMP/cml-rational-isolated"
rm -rf "$CML_BUILD_ROOT"
cp -a "$CML_CHECKOUT_ROOT" "$CML_BUILD_ROOT"
CML_ROOT="$CML_BUILD_ROOT"
[[ "$(git -C "$CML_ROOT" rev-parse HEAD)" == "$CML_PIN" ]] || fail "isolated CML copy SHA mismatch"
[[ "$(git -C "$CML_ROOT/external/sens" rev-parse HEAD)" == "$SENS_PIN" ]] || fail "isolated SENS submodule SHA mismatch"

EXAMPLES_DIR="$CML_ROOT/examples"
EXAMPLE_PATH="$EXAMPLES_DIR/wsm_os_boxed_rational_qemu.rs"
EXAMPLES_DIR_PREEXISTED=1
if [[ ! -d "$EXAMPLES_DIR" ]]; then
  mkdir -p "$EXAMPLES_DIR"
  EXAMPLES_DIR_PREEXISTED=0
fi
[[ ! -e "$EXAMPLE_PATH" ]] || fail "temporary CML example already exists: $EXAMPLE_PATH"

cleanup() {
  rm -f "$EXAMPLE_PATH"
  if [[ "$EXAMPLES_DIR_PREEXISTED" == "0" ]]; then
    rmdir "$EXAMPLES_DIR" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# Run CML's exact-import unit witness on the isolated exact candidate.
cargo test --locked --manifest-path "$CML_ROOT/Cargo.toml" \
  --test x86_freestanding_test \
  x86_rational_literal_uses_only_the_ratified_boxed_constructor -- --exact

cat >"$EXAMPLE_PATH" <<'RS'
use cml::{
    ast::Expr,
    ir::Ir,
    lower,
    parser,
    x86_freestanding::X86FreestandingBackend,
};

fn main() {
    const SOURCE: &str = "7/3";
    let expressions = parser::parse(SOURCE)
        .unwrap_or_else(|error| panic!("CML parser rejected {SOURCE}: {error}"));
    match expressions.as_slice() {
        [Expr::Rational(7, 3)] => {}
        _ => panic!("CML parser did not preserve source 7/3 as Expr::Rational(7, 3)"),
    }

    let program = lower::lower_program(&expressions)
        .unwrap_or_else(|error| panic!("CML lowering rejected 7/3: {error}"));
    match program.as_slice() {
        [Ir::Rational(7, 3)] => {}
        _ => panic!("CML lowering did not produce Ir::Rational(7, 3)"),
    }

    let assembly = X86FreestandingBackend::new()
        .compile_program(&program)
        .unwrap_or_else(|error| panic!("CML x86 backend rejected Rational: {error}"));
    assert_eq!(assembly.matches("call wsm_rational_new").count(), 1);
    assert!(assembly.contains("movabsq $7, %rsi"));
    assert!(assembly.contains("movabsq $3, %rdx"));
    print!("{assembly}");
}
RS

cargo run --locked --quiet --manifest-path "$CML_ROOT/Cargo.toml" \
  --example wsm_os_boxed_rational_qemu >"$OUT_DIR/cml-generated.s"

python3 - "$OUT_DIR/cml-generated.s" "$OUT_DIR/cml-generated-renamed.s" <<'PY'
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text()
if source.count(".globl wsm_entry") != 1 or source.count("wsm_entry:") != 1:
    raise SystemExit("CML assembly must define exactly one wsm_entry")
renamed = source.replace("wsm_entry", "wsm_cml_rational_entry")
if "wsm_entry" in renamed:
    raise SystemExit("CML entry rename was incomplete")
Path(sys.argv[2]).write_text(renamed)
PY

as --64 "$OUT_DIR/cml-generated-renamed.s" -o "$OUT_DIR/cml-generated.o"
cml_imports="$(nm -u "$OUT_DIR/cml-generated.o" | awk 'NF > 1 { print $NF }' | sort -u)"
[[ "$cml_imports" == "wsm_rational_new" ]] || fail "CML-generated runtime imports are not exactly wsm_rational_new: $cml_imports"

cat >"$OUT_DIR/wrapper.s" <<'ASM'
.section .text
.globl wsm_entry
.type wsm_entry, @function
wsm_entry:
    pushq %r12
    subq $16, %rsp
    movq %rdi, %r12

    # This body is emitted by the pinned CML candidate.
    movq %r12, %rdi
    call wsm_cml_rational_entry
    movq %rax, 0(%rsp)

    # Verify exact raw fields via the real ABI v11 accessors.
    movq %r12, %rdi
    movq 0(%rsp), %rsi
    call wsm_rational_numerator
    cmpq $7, %rax
    jne .Lrational_mismatch

    movq %r12, %rdi
    movq 0(%rsp), %rsi
    call wsm_rational_denominator
    cmpq $3, %rax
    jne .Lrational_mismatch

    # The serial printer supports fixnums. 42 is the sentinel for both checks.
    movabsq $339, %rax
    addq $16, %rsp
    popq %r12
    ret

.Lrational_mismatch:
    movq %r12, %rdi
    movl $4, %esi
    movq 0(%rsp), %rdx
    call wsm_fail
    ud2

.size wsm_entry, .-wsm_entry
.section .note.GNU-stack,"",@progbits
ASM

cat "$OUT_DIR/wrapper.s" "$OUT_DIR/cml-generated-renamed.s" >"$OUT_DIR/fixture.s"
as --64 "$OUT_DIR/fixture.s" -o "$OUT_DIR/fixture.o"

export WSM_RATIONAL_CML_PIN="$CML_PIN"
export WSM_RATIONAL_SENS_PIN="$SENS_PIN"
export WSM_RATIONAL_TARGET_DEP="$CML_TARGET_DEP"
export WSM_RATIONAL_TARGET_ABI_PIN="$WSM_TARGET_ABI_PIN"
export WSM_RATIONAL_TARGET_PROJECTION_BLOB="$TARGET_PROJECTION_BLOB"
python3 - "$OUT_DIR" <<'PY'
import hashlib
import json
import os
import sys
from pathlib import Path

out = Path(sys.argv[1])
def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()

manifest = {
    "schema": "wsm-os-boxed-rational-cml-qemu/1",
    "status": "PENDING_QEMU",
    "source": "7/3",
    "source_sha256": hashlib.sha256(b"7/3").hexdigest(),
    "cml_candidate_commit": os.environ["WSM_RATIONAL_CML_PIN"],
    "sens_submodule_commit": os.environ["WSM_RATIONAL_SENS_PIN"],
    "cml_target_dependency_commit": os.environ["WSM_RATIONAL_TARGET_DEP"],
    "wsm_target_abi_pin": os.environ["WSM_RATIONAL_TARGET_ABI_PIN"],
    "target_projection_blob": os.environ["WSM_RATIONAL_TARGET_PROJECTION_BLOB"],
    "cml_generated_assembly_sha256": digest(out / "cml-generated.s"),
    "cml_generated_object_sha256": digest(out / "cml-generated.o"),
    "combined_fixture_object_sha256": digest(out / "fixture.o"),
    "runtime_imports": ["wsm_rational_new"],
    "expected_rational_fields": {"numerator": 7, "denominator": 3},
    "qemu_expected_observation": "WSM-OS RESULT schema=1 value=42 status=ok",
    "scope": "CML parser -> Rational IR -> x86 assembly -> ABI v11 boxed constructor -> WSM accessors -> QEMU",
    "non_claims": [
        "The production contracts/cml.lock pin is unchanged and does not include the Rational x86 emitter.",
        "The candidate SENS submodule predates Contract 12.0; this is not full Contract 12.0 conformance.",
        "No Rational arithmetic, fraction reduction, quoted Rational data, GC reclamation, or physical-hardware execution is claimed."
    ]
}
(out / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
PY

bash "$ROOT_DIR/scripts/build-uefi-image.sh" "$OUT_DIR/fixture.o" "$OUT_DIR/wsm-os-uefi.img"
cat >"$OUT_DIR/expected-transcript.txt" <<'EOF'
WSM-OS BOOT schema=1 arch=x86_64 status=ok
WSM-OS RESULT schema=1 value=42 status=ok
EOF

WSM_QEMU_TRANSCRIPT="$OUT_DIR/expected-transcript.txt" \
WSM_QEMU_RAW_SERIAL_COPY="$OUT_DIR/qemu-serial.txt" \
  bash "$ROOT_DIR/scripts/run-qemu-uefi.sh" "$OUT_DIR/wsm-os-uefi.img"

python3 - "$OUT_DIR/manifest.json" "$OUT_DIR/qemu-serial.txt" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

manifest_path = Path(sys.argv[1])
serial_path = Path(sys.argv[2])
manifest = json.loads(manifest_path.read_text())
serial = serial_path.read_text(errors="replace").replace("\r", "")
expected = manifest["qemu_expected_observation"]
if expected not in serial:
    raise SystemExit("QEMU serial does not contain the expected Rational accessor sentinel")
manifest["status"] = "PASS"
manifest["qemu_serial_sha256"] = hashlib.sha256(serial_path.read_bytes()).hexdigest()
manifest["qemu_observation"] = expected
manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
PY

printf 'BOXED-RATIONAL-CML-QEMU-PASS: CML %s emitted one wsm_rational_new import; WSM accessors verified 7/3; QEMU returned 42.\n' "$CML_PIN"
