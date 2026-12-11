#!/usr/bin/env python3
"""Fail-closed policy checks for the historical WSM D0 manifest envelope.

This is deliberately NOT a SENS reader, a CML encoder, or the canonical
SENS compiler-artifact consumer required by issue #125. It verifies only
the currently pinned D0 manifest shape and its file/provenance fields.
A green result is policy evidence, not artifact execution or Contract 12
conformance.

Run: python3 docs/reference/artifact_envelope_ref.py
"""

from __future__ import annotations

import hashlib
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path
from typing import Any

SUPPORTED_SCHEMA = "wsm-d0-virtio-identity-fixture-artifact-manifest"
SUPPORTED_VERSION = 2
SUPPORTED_DIGEST_ALGORITHM = "sha256"
CML_REVISION_LENGTH = 40
SHA256_LENGTH = 64
REQUIRED_FIELDS = (
    "schema",
    "schema_version",
    "digest_algorithm",
    "cml_sha",
    "object_digest",
    "assembly_digest",
    "target_contract_digest",
    "exported",
    "imports",
)


class Verdict:
    """Named result from the fail-closed envelope policy."""

    def __init__(self, ok: bool, code: str = "", detail: str = ""):
        self.ok = ok
        self.code = code
        self.detail = detail

    def __repr__(self) -> str:
        return "OK" if self.ok else f"REJECT[{self.code}] {self.detail}"


def _is_lower_hex(value: Any, expected_length: int) -> bool:
    return (
        isinstance(value, str)
        and len(value) == expected_length
        and re.fullmatch(r"[0-9a-f]+", value) is not None
    )


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate(
    manifest_path: Path,
    repo_root: Path,
    pinned_cml: str | None,
    pinned_target_contract: str | None,
) -> Verdict:
    """Validate one manifest against independent, mandatory repository pins."""
    try:
        raw = manifest_path.read_text(encoding="utf-8")
    except OSError as exc:
        return Verdict(False, "unreadable", str(exc))

    try:
        manifest = json.loads(raw)
    except json.JSONDecodeError as exc:
        return Verdict(False, "malformed-json", str(exc))

    if not isinstance(manifest, dict):
        return Verdict(False, "not-an-object", type(manifest).__name__)

    for field in REQUIRED_FIELDS:
        if field not in manifest:
            return Verdict(False, "missing-field", field)
        if field in {
            "schema", "digest_algorithm", "cml_sha", "object_digest",
            "assembly_digest", "target_contract_digest",
        } and (not isinstance(manifest[field], str) or not manifest[field]):
            return Verdict(False, "missing-field", field)

    # The trust configuration is mandatory. Empty/unknown pins never disable
    # a check and are not replaceable by values declared by the artifact.
    if not isinstance(pinned_cml, str) or not pinned_cml:
        return Verdict(False, "missing-producer-pin", "contracts/cml.lock")
    if not isinstance(pinned_target_contract, str) or not pinned_target_contract:
        return Verdict(False, "missing-target-pin", "target-abi-pin.lisp")

    if not _is_lower_hex(pinned_cml, CML_REVISION_LENGTH) or not _is_lower_hex(
        manifest["cml_sha"], CML_REVISION_LENGTH
    ):
        return Verdict(False, "invalid-revision-format", "cml_sha/pin")

    digest_values = (
        ("target_contract_digest", manifest["target_contract_digest"]),
        ("object_digest", manifest["object_digest"]),
        ("assembly_digest", manifest["assembly_digest"]),
        ("pinned_target_contract", pinned_target_contract),
    )
    for name, value in digest_values:
        if not _is_lower_hex(value, SHA256_LENGTH):
            return Verdict(False, "invalid-digest-format", name)

    schema = manifest["schema"]
    if schema != SUPPORTED_SCHEMA:
        return Verdict(False, "unknown-schema", repr(schema))

    version = manifest["schema_version"]
    if type(version) is not int or version != SUPPORTED_VERSION:
        return Verdict(False, "unsupported-version", repr(version))

    if manifest["digest_algorithm"] != SUPPORTED_DIGEST_ALGORITHM:
        return Verdict(
            False, "unsupported-digest-algorithm", repr(manifest["digest_algorithm"])
        )

    if not isinstance(manifest["exported"], list) or not manifest["exported"]:
        return Verdict(False, "empty-export-table", repr(manifest["exported"]))
    if not all(isinstance(item, str) and item for item in manifest["exported"]):
        return Verdict(False, "bad-export-table", repr(manifest["exported"]))
    if not isinstance(manifest["imports"], list) or not all(
        isinstance(item, str) and item for item in manifest["imports"]
    ):
        return Verdict(False, "bad-import-table", repr(manifest["imports"]))

    suffix = "-manifest.json"
    if not manifest_path.name.endswith(suffix):
        return Verdict(False, "bad-manifest-name", manifest_path.name)
    stem = manifest_path.name[: -len(suffix)]
    artifact_dir = repo_root / "artifacts"
    obj = artifact_dir / f"{stem}.o"
    asm = artifact_dir / f"{stem}.s"

    if not obj.is_file():
        return Verdict(False, "missing-artifact", obj.name)
    if not asm.is_file():
        return Verdict(False, "missing-assembly", asm.name)

    try:
        if _sha256(obj) != manifest["object_digest"]:
            return Verdict(False, "object-digest-mismatch", obj.name)
        if _sha256(asm) != manifest["assembly_digest"]:
            return Verdict(False, "assembly-digest-mismatch", asm.name)
    except OSError as exc:
        return Verdict(False, "unreadable-artifact", str(exc))

    # Compare only to independently loaded pins; never trust a manifest's
    # own producer or target fields as the expected value.
    if manifest["cml_sha"] != pinned_cml:
        return Verdict(
            False,
            "producer-revision-mismatch",
            f"{manifest['cml_sha']} != pin {pinned_cml}",
        )
    if manifest["target_contract_digest"] != pinned_target_contract:
        return Verdict(
            False,
            "target-contract-mismatch",
            f"{manifest['target_contract_digest']} != pin {pinned_target_contract}",
        )

    return Verdict(True)


def _read_pin(path: Path, pattern: str) -> str | None:
    """Return one exact lowercase pin; missing, malformed or duplicate is BLOCK."""
    try:
        source = path.read_text(encoding="utf-8")
    except OSError:
        return None
    matches = re.findall(pattern, source, flags=re.MULTILINE)
    return matches[0] if len(matches) == 1 else None


def read_cml_pin(repo_root: Path) -> str | None:
    """Read the exact CML producer revision from contracts/cml.lock."""
    return _read_pin(
        repo_root / "contracts" / "cml.lock",
        r'^\(cml-revision "([0-9a-f]{40})"\)$',
    )


def read_target_contract_pin(repo_root: Path) -> str | None:
    """Read SHA-256 of the pinned neutral target projection."""
    path = repo_root / "target-abi-pin.lisp"
    try:
        source = path.read_text(encoding="utf-8")
    except OSError:
        return None

    matches: list[str] = []
    for line in source.splitlines():
        if "(projection-sha256" not in line:
            continue
        _, first_quote, rest = line.partition('"')
        value, second_quote, tail = rest.partition('"')
        if not first_quote or not second_quote or tail.strip() != "))":
            return None
        if not _is_lower_hex(value, SHA256_LENGTH):
            return None
        matches.append(value)
    return matches[0] if len(matches) == 1 else None


def _stage_case(
    root: Path,
    source_obj: Path,
    source_asm: Path,
    name: str,
    manifest: dict[str, Any],
) -> Path:
    artifact_dir = root / "artifacts"
    artifact_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source_obj, artifact_dir / f"{name}.o")
    shutil.copyfile(source_asm, artifact_dir / f"{name}.s")
    path = artifact_dir / f"{name}-manifest.json"
    path.write_text(json.dumps(manifest), encoding="utf-8")
    return path


def main() -> int:
    repo = Path(__file__).resolve().parents[2]
    original_path = repo / "artifacts" / "d0-virtio-identity-fixture-manifest.json"
    source_obj = repo / "artifacts" / "d0-virtio-identity-fixture.o"
    source_asm = repo / "artifacts" / "d0-virtio-identity-fixture.s"

    try:
        original = json.loads(original_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"FAIL cannot load committed D0 fixture: {exc}")
        return 1

    cml_pin = read_cml_pin(repo)
    target_pin = read_target_contract_pin(repo)
    passed = 0
    failed = 0

    def report(name: str, verdict: Verdict, expected_code: str | None) -> None:
        nonlocal passed, failed
        if (expected_code is None and verdict.ok) or (
            expected_code is not None and not verdict.ok and verdict.code == expected_code
        ):
            print(f"PASS {name}: {verdict!r}")
            passed += 1
        else:
            print(f"FAIL {name}: expected={expected_code or 'OK'} actual={verdict!r}")
            failed += 1

    # Current fixture is deliberately old. It must be rejected against the
    # repository's independent CML pin, not accepted using its self-declared SHA.
    report(
        "historical_fixture_rejected_by_current_producer_pin",
        validate(original_path, repo, cml_pin, target_pin),
        "producer-revision-mismatch",
    )

    report(
        "missing_producer_pin_rejected",
        validate(original_path, repo, None, target_pin),
        "missing-producer-pin",
    )
    report(
        "missing_target_pin_rejected",
        validate(original_path, repo, cml_pin, None),
        "missing-target-pin",
    )

    # A synthetic policy-only positive case checks the matching-fields branch.
    # It does not claim these bytes were emitted by the pinned CML revision.
    with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
        root = Path(temp)
        synthetic = dict(original)
        synthetic["cml_sha"] = cml_pin
        synthetic["target_contract_digest"] = target_pin
        path = _stage_case(root, source_obj, source_asm, "matching", synthetic)
        report(
            "synthetic_matching_policy_fields",
            validate(path, root, cml_pin, target_pin),
            None,
        )

    def run_mutated_case(name: str, change: dict[str, Any], expected: str) -> None:
        with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
            root = Path(temp)
            mutated = dict(original)
            mutated.update(change)
            path = _stage_case(root, source_obj, source_asm, name, mutated)
            report(name, validate(path, root, cml_pin, target_pin), expected)

    run_mutated_case(
        "unknown_wsm_prefixed_schema_rejected",
        {"schema": "wsm-unknown-artifact-v2"},
        "unknown-schema",
    )
    run_mutated_case(
        "old_target_digest_rejected",
        {"cml_sha": cml_pin},
        "target-contract-mismatch",
    )
    run_mutated_case(
        "invalid_revision_format_rejected",
        {"cml_sha": "not-a-commit"},
        "invalid-revision-format",
    )
    run_mutated_case(
        "invalid_digest_format_rejected",
        {"object_digest": "xyz"},
        "invalid-digest-format",
    )
    run_mutated_case(
        "object_digest_mismatch_rejected",
        {"object_digest": "0" * SHA256_LENGTH, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "object-digest-mismatch",
    )
    run_mutated_case(
        "unsupported_version_rejected",
        {"schema_version": 99, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-version",
    )
    run_mutated_case(
        "unsupported_digest_algorithm_rejected",
        {"digest_algorithm": "md5", "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-digest-algorithm",
    )
    run_mutated_case(
        "missing_field_rejected",
        {"target_contract_digest": ""},
        "missing-field",
    )

    print(f"\n{passed} passed, {failed} failed")
    print(
        "Pins: "
        f"cml={'present' if cml_pin else 'MISSING'}; "
        f"target-projection-sha256={'present' if target_pin else 'MISSING'}"
    )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
,
    )


def _stage_case(
    root: Path,
    source_obj: Path,
    source_asm: Path,
    name: str,
    manifest: dict[str, Any],
) -> Path:
    artifact_dir = root / "artifacts"
    artifact_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source_obj, artifact_dir / f"{name}.o")
    shutil.copyfile(source_asm, artifact_dir / f"{name}.s")
    path = artifact_dir / f"{name}-manifest.json"
    path.write_text(json.dumps(manifest), encoding="utf-8")
    return path


def main() -> int:
    repo = Path(__file__).resolve().parents[2]
    original_path = repo / "artifacts" / "d0-virtio-identity-fixture-manifest.json"
    source_obj = repo / "artifacts" / "d0-virtio-identity-fixture.o"
    source_asm = repo / "artifacts" / "d0-virtio-identity-fixture.s"

    try:
        original = json.loads(original_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"FAIL cannot load committed D0 fixture: {exc}")
        return 1

    cml_pin = read_cml_pin(repo)
    target_pin = read_target_contract_pin(repo)
    passed = 0
    failed = 0

    def report(name: str, verdict: Verdict, expected_code: str | None) -> None:
        nonlocal passed, failed
        if (expected_code is None and verdict.ok) or (
            expected_code is not None and not verdict.ok and verdict.code == expected_code
        ):
            print(f"PASS {name}: {verdict!r}")
            passed += 1
        else:
            print(f"FAIL {name}: expected={expected_code or 'OK'} actual={verdict!r}")
            failed += 1

    # Current fixture is deliberately old. It must be rejected against the
    # repository's independent CML pin, not accepted using its self-declared SHA.
    report(
        "historical_fixture_rejected_by_current_producer_pin",
        validate(original_path, repo, cml_pin, target_pin),
        "producer-revision-mismatch",
    )

    report(
        "missing_producer_pin_rejected",
        validate(original_path, repo, None, target_pin),
        "missing-producer-pin",
    )
    report(
        "missing_target_pin_rejected",
        validate(original_path, repo, cml_pin, None),
        "missing-target-pin",
    )

    # A synthetic policy-only positive case checks the matching-fields branch.
    # It does not claim these bytes were emitted by the pinned CML revision.
    with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
        root = Path(temp)
        synthetic = dict(original)
        synthetic["cml_sha"] = cml_pin
        synthetic["target_contract_digest"] = target_pin
        path = _stage_case(root, source_obj, source_asm, "matching", synthetic)
        report(
            "synthetic_matching_policy_fields",
            validate(path, root, cml_pin, target_pin),
            None,
        )

    def run_mutated_case(name: str, change: dict[str, Any], expected: str) -> None:
        with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
            root = Path(temp)
            mutated = dict(original)
            mutated.update(change)
            path = _stage_case(root, source_obj, source_asm, name, mutated)
            report(name, validate(path, root, cml_pin, target_pin), expected)

    run_mutated_case(
        "unknown_wsm_prefixed_schema_rejected",
        {"schema": "wsm-unknown-artifact-v2"},
        "unknown-schema",
    )
    run_mutated_case(
        "old_target_digest_rejected",
        {"cml_sha": cml_pin},
        "target-contract-mismatch",
    )
    run_mutated_case(
        "invalid_revision_format_rejected",
        {"cml_sha": "not-a-commit"},
        "invalid-revision-format",
    )
    run_mutated_case(
        "invalid_digest_format_rejected",
        {"object_digest": "xyz"},
        "invalid-digest-format",
    )
    run_mutated_case(
        "object_digest_mismatch_rejected",
        {"object_digest": "0" * SHA256_LENGTH, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "object-digest-mismatch",
    )
    run_mutated_case(
        "unsupported_version_rejected",
        {"schema_version": 99, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-version",
    )
    run_mutated_case(
        "unsupported_digest_algorithm_rejected",
        {"digest_algorithm": "md5", "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-digest-algorithm",
    )
    run_mutated_case(
        "missing_field_rejected",
        {"target_contract_digest": ""},
        "invalid-digest-format",
    )

    print(f"\n{passed} passed, {failed} failed")
    print(
        "Pins: "
        f"cml={'present' if cml_pin else 'MISSING'}; "
        f"target-projection-sha256={'present' if target_pin else 'MISSING'}"
    )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
,
    )


def _stage_case(
    root: Path,
    source_obj: Path,
    source_asm: Path,
    name: str,
    manifest: dict[str, Any],
) -> Path:
    artifact_dir = root / "artifacts"
    artifact_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source_obj, artifact_dir / f"{name}.o")
    shutil.copyfile(source_asm, artifact_dir / f"{name}.s")
    path = artifact_dir / f"{name}-manifest.json"
    path.write_text(json.dumps(manifest), encoding="utf-8")
    return path


def main() -> int:
    repo = Path(__file__).resolve().parents[2]
    original_path = repo / "artifacts" / "d0-virtio-identity-fixture-manifest.json"
    source_obj = repo / "artifacts" / "d0-virtio-identity-fixture.o"
    source_asm = repo / "artifacts" / "d0-virtio-identity-fixture.s"

    try:
        original = json.loads(original_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"FAIL cannot load committed D0 fixture: {exc}")
        return 1

    cml_pin = read_cml_pin(repo)
    target_pin = read_target_contract_pin(repo)
    passed = 0
    failed = 0

    def report(name: str, verdict: Verdict, expected_code: str | None) -> None:
        nonlocal passed, failed
        if (expected_code is None and verdict.ok) or (
            expected_code is not None and not verdict.ok and verdict.code == expected_code
        ):
            print(f"PASS {name}: {verdict!r}")
            passed += 1
        else:
            print(f"FAIL {name}: expected={expected_code or 'OK'} actual={verdict!r}")
            failed += 1

    # Current fixture is deliberately old. It must be rejected against the
    # repository's independent CML pin, not accepted using its self-declared SHA.
    report(
        "historical_fixture_rejected_by_current_producer_pin",
        validate(original_path, repo, cml_pin, target_pin),
        "producer-revision-mismatch",
    )

    report(
        "missing_producer_pin_rejected",
        validate(original_path, repo, None, target_pin),
        "missing-producer-pin",
    )
    report(
        "missing_target_pin_rejected",
        validate(original_path, repo, cml_pin, None),
        "missing-target-pin",
    )

    # A synthetic policy-only positive case checks the matching-fields branch.
    # It does not claim these bytes were emitted by the pinned CML revision.
    with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
        root = Path(temp)
        synthetic = dict(original)
        synthetic["cml_sha"] = cml_pin
        synthetic["target_contract_digest"] = target_pin
        path = _stage_case(root, source_obj, source_asm, "matching", synthetic)
        report(
            "synthetic_matching_policy_fields",
            validate(path, root, cml_pin, target_pin),
            None,
        )

    def run_mutated_case(name: str, change: dict[str, Any], expected: str) -> None:
        with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
            root = Path(temp)
            mutated = dict(original)
            mutated.update(change)
            path = _stage_case(root, source_obj, source_asm, name, mutated)
            report(name, validate(path, root, cml_pin, target_pin), expected)

    run_mutated_case(
        "unknown_wsm_prefixed_schema_rejected",
        {"schema": "wsm-unknown-artifact-v2"},
        "unknown-schema",
    )
    run_mutated_case(
        "old_target_digest_rejected",
        {"cml_sha": cml_pin},
        "target-contract-mismatch",
    )
    run_mutated_case(
        "invalid_revision_format_rejected",
        {"cml_sha": "not-a-commit"},
        "invalid-revision-format",
    )
    run_mutated_case(
        "invalid_digest_format_rejected",
        {"object_digest": "xyz"},
        "invalid-digest-format",
    )
    run_mutated_case(
        "object_digest_mismatch_rejected",
        {"object_digest": "0" * SHA256_LENGTH, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "object-digest-mismatch",
    )
    run_mutated_case(
        "unsupported_version_rejected",
        {"schema_version": 99, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-version",
    )
    run_mutated_case(
        "unsupported_digest_algorithm_rejected",
        {"digest_algorithm": "md5", "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-digest-algorithm",
    )
    run_mutated_case(
        "missing_field_rejected",
        {"target_contract_digest": ""},
        "missing-field",
    )

    print(f"\n{passed} passed, {failed} failed")
    print(
        "Pins: "
        f"cml={'present' if cml_pin else 'MISSING'}; "
        f"target-projection-sha256={'present' if target_pin else 'MISSING'}"
    )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
,
    )


def _stage_case(
    root: Path,
    source_obj: Path,
    source_asm: Path,
    name: str,
    manifest: dict[str, Any],
) -> Path:
    artifact_dir = root / "artifacts"
    artifact_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source_obj, artifact_dir / f"{name}.o")
    shutil.copyfile(source_asm, artifact_dir / f"{name}.s")
    path = artifact_dir / f"{name}-manifest.json"
    path.write_text(json.dumps(manifest), encoding="utf-8")
    return path


def main() -> int:
    repo = Path(__file__).resolve().parents[2]
    original_path = repo / "artifacts" / "d0-virtio-identity-fixture-manifest.json"
    source_obj = repo / "artifacts" / "d0-virtio-identity-fixture.o"
    source_asm = repo / "artifacts" / "d0-virtio-identity-fixture.s"

    try:
        original = json.loads(original_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"FAIL cannot load committed D0 fixture: {exc}")
        return 1

    cml_pin = read_cml_pin(repo)
    target_pin = read_target_contract_pin(repo)
    passed = 0
    failed = 0

    def report(name: str, verdict: Verdict, expected_code: str | None) -> None:
        nonlocal passed, failed
        if (expected_code is None and verdict.ok) or (
            expected_code is not None and not verdict.ok and verdict.code == expected_code
        ):
            print(f"PASS {name}: {verdict!r}")
            passed += 1
        else:
            print(f"FAIL {name}: expected={expected_code or 'OK'} actual={verdict!r}")
            failed += 1

    # Current fixture is deliberately old. It must be rejected against the
    # repository's independent CML pin, not accepted using its self-declared SHA.
    report(
        "historical_fixture_rejected_by_current_producer_pin",
        validate(original_path, repo, cml_pin, target_pin),
        "producer-revision-mismatch",
    )

    report(
        "missing_producer_pin_rejected",
        validate(original_path, repo, None, target_pin),
        "missing-producer-pin",
    )
    report(
        "missing_target_pin_rejected",
        validate(original_path, repo, cml_pin, None),
        "missing-target-pin",
    )

    # A synthetic policy-only positive case checks the matching-fields branch.
    # It does not claim these bytes were emitted by the pinned CML revision.
    with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
        root = Path(temp)
        synthetic = dict(original)
        synthetic["cml_sha"] = cml_pin
        synthetic["target_contract_digest"] = target_pin
        path = _stage_case(root, source_obj, source_asm, "matching", synthetic)
        report(
            "synthetic_matching_policy_fields",
            validate(path, root, cml_pin, target_pin),
            None,
        )

    def run_mutated_case(name: str, change: dict[str, Any], expected: str) -> None:
        with tempfile.TemporaryDirectory(prefix="wsm-artifact-policy-") as temp:
            root = Path(temp)
            mutated = dict(original)
            mutated.update(change)
            path = _stage_case(root, source_obj, source_asm, name, mutated)
            report(name, validate(path, root, cml_pin, target_pin), expected)

    run_mutated_case(
        "unknown_wsm_prefixed_schema_rejected",
        {"schema": "wsm-unknown-artifact-v2"},
        "unknown-schema",
    )
    run_mutated_case(
        "old_target_digest_rejected",
        {"cml_sha": cml_pin},
        "target-contract-mismatch",
    )
    run_mutated_case(
        "invalid_revision_format_rejected",
        {"cml_sha": "not-a-commit"},
        "invalid-revision-format",
    )
    run_mutated_case(
        "invalid_digest_format_rejected",
        {"object_digest": "xyz"},
        "invalid-digest-format",
    )
    run_mutated_case(
        "object_digest_mismatch_rejected",
        {"object_digest": "0" * SHA256_LENGTH, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "object-digest-mismatch",
    )
    run_mutated_case(
        "unsupported_version_rejected",
        {"schema_version": 99, "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-version",
    )
    run_mutated_case(
        "unsupported_digest_algorithm_rejected",
        {"digest_algorithm": "md5", "cml_sha": cml_pin,
         "target_contract_digest": target_pin},
        "unsupported-digest-algorithm",
    )
    run_mutated_case(
        "missing_field_rejected",
        {"target_contract_digest": ""},
        "invalid-digest-format",
    )

    print(f"\n{passed} passed, {failed} failed")
    print(
        "Pins: "
        f"cml={'present' if cml_pin else 'MISSING'}; "
        f"target-projection-sha256={'present' if target_pin else 'MISSING'}"
    )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
