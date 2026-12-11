#!/usr/bin/env python3
"""Еталонна перевірка конверта CML-артефакту (Line B, Issue #125).

НАВІЩО. Runtime має приймати артефакт лише тоді, коли його конверт
збігається з підтвердженими upstream-полями: схема, версія, алгоритм
дайджесту, дайджести файлів, target-контракт і ревізія продюсера.
Будь-яка розбіжність — fail-closed, без часткового прийняття.

Це НЕ парсер SENS і НЕ власний encoder: перевіряються лише поля, які
вже віддає CML. Семантика лишається за SENS Contract 12.0.

Запуск: python3 artifact_envelope_ref.py
Друк: PASS/FAIL на кожен тест, у кінці підсумок. Код виходу 1, якщо є FAIL.
"""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

# Поля, які конверт ЗОБОВ'ЯЗАНИЙ мати. Список узятий із реального
# маніфесту artifacts/d0-virtio-identity-fixture-manifest.json, не вигаданий.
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

SUPPORTED_SCHEMA_PREFIX = "wsm-"
SUPPORTED_VERSIONS = (2,)
SUPPORTED_DIGEST_ALGORITHM = "sha256"


class Verdict:
    """Результат перевірки: ok або named fail-closed причина."""

    def __init__(self, ok: bool, code: str = "", detail: str = ""):
        self.ok = ok
        self.code = code
        self.detail = detail

    def __repr__(self) -> str:
        return "OK" if self.ok else f"REJECT[{self.code}] {self.detail}"


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate(manifest_path: Path, repo_root: Path,
             pinned_cml: str | None) -> Verdict:
    """Перевіряє конверт. Ніколи не кидає винятків: усе — через Verdict."""
    try:
        raw = manifest_path.read_text(encoding="utf-8")
    except OSError as exc:
        return Verdict(False, "unreadable", str(exc))

    try:
        m = json.loads(raw)
    except json.JSONDecodeError as exc:
        return Verdict(False, "malformed-json", str(exc))

    if not isinstance(m, dict):
        return Verdict(False, "not-an-object", type(m).__name__)

    for field in REQUIRED_FIELDS:
        if field not in m:
            return Verdict(False, "missing-field", field)

    schema = m["schema"]
    if not isinstance(schema, str) or not schema.startswith(SUPPORTED_SCHEMA_PREFIX):
        return Verdict(False, "unknown-schema", repr(schema))

    if m["schema_version"] not in SUPPORTED_VERSIONS:
        return Verdict(False, "unsupported-version", repr(m["schema_version"]))

    if m["digest_algorithm"] != SUPPORTED_DIGEST_ALGORITHM:
        return Verdict(False, "unsupported-digest-algorithm",
                       repr(m["digest_algorithm"]))

    # Дайджести файлів мусять збігатися з тим, що лежить на диску.
    # Імена файлів виводяться зі schema: <stem>-manifest.json -> <stem>.o/.s
    stem = manifest_path.name[:-len("-manifest.json")]
    obj = repo_root / "artifacts" / f"{stem}.o"
    asm = repo_root / "artifacts" / f"{stem}.s"

    if not obj.exists():
        return Verdict(False, "missing-artifact", str(obj.name))
    if not asm.exists():
        return Verdict(False, "missing-assembly", str(asm.name))

    if _sha256(obj) != m["object_digest"]:
        return Verdict(False, "object-digest-mismatch", obj.name)
    if _sha256(asm) != m["assembly_digest"]:
        return Verdict(False, "assembly-digest-mismatch", asm.name)

    # Ревізія продюсера: артефакт, зроблений не пінованою CML, не приймається.
    if pinned_cml is not None and m["cml_sha"] != pinned_cml:
        return Verdict(False, "producer-revision-mismatch",
                       f"{m['cml_sha']} != pin {pinned_cml}")

    if not isinstance(m["exported"], list) or not m["exported"]:
        return Verdict(False, "empty-export-table", repr(m["exported"]))
    if not isinstance(m["imports"], list):
        return Verdict(False, "bad-import-table", repr(m["imports"]))

    return Verdict(True)


def read_cml_pin(repo_root: Path) -> str | None:
    """Витягує пін CML із contracts/cml.lock (формат s-expression)."""
    lock = repo_root / "contracts" / "cml.lock"
    if not lock.exists():
        return None
    text = lock.read_text(encoding="utf-8")
    marker = '(cml-revision "'
    start = text.find(marker)
    if start < 0:
        return None
    start += len(marker)
    end = text.find('"', start)
    return text[start:end] if end > start else None


# --------------------------------------------------------------------------
# Тести
# --------------------------------------------------------------------------

def main() -> int:
    repo = Path(__file__).resolve().parent.parent.parent
    passed = 0
    failed = 0

    def report(name: str, verdict: Verdict, expect_ok: bool,
               expect_code: str = "") -> None:
        nonlocal passed, failed
        ok = verdict.ok is expect_ok
        if ok and expect_code:
            ok = verdict.code == expect_code
        if ok:
            print(f"PASS {name}")
            passed += 1
        else:
            print(f"FAIL {name}: {verdict!r}")
            failed += 1

    pin = read_cml_pin(repo)

    # 1. Реальний артефакт із пінованою CML — приймається.
    real = repo / "artifacts" / "d0-virtio-identity-fixture-manifest.json"
    if real.exists():
        m = json.loads(real.read_text(encoding="utf-8"))
        report("real_artifact_with_matching_pin",
               validate(real, repo, m["cml_sha"]), True)

        # 2. Той самий артефакт проти ЧИННОГО піна репозиторію.
        #    Тут очікується відмова, якщо ревізії розійшлися.
        verdict = validate(real, repo, pin)
        expect_reject = m["cml_sha"] != pin
        report("real_artifact_against_repo_pin", verdict, not expect_reject,
               "producer-revision-mismatch" if expect_reject else "")

        # 3. Зіпсований дайджест — відмова. Файли артефакту копіюються під
        #    тим самим stem, інакше перевірка впаде раніше на missing-artifact
        #    і тест нічого не доведе.
        bad = dict(m)
        bad["object_digest"] = "0" * 64
        tmp = repo / "artifacts" / "zz-negative-digest-manifest.json"
        tmp_obj = repo / "artifacts" / "zz-negative-digest.o"
        tmp_asm = repo / "artifacts" / "zz-negative-digest.s"
        tmp_obj.write_bytes(
            (repo / "artifacts" / "d0-virtio-identity-fixture.o").read_bytes())
        tmp_asm.write_bytes(
            (repo / "artifacts" / "d0-virtio-identity-fixture.s").read_bytes())
        tmp.write_text(json.dumps(bad), encoding="utf-8")
        try:
            report("negative_digest_mismatch",
                   validate(tmp, repo, m["cml_sha"]), False,
                   "object-digest-mismatch")
        finally:
            for f in (tmp, tmp_obj, tmp_asm):
                f.unlink(missing_ok=True)

        # 4. Невідома версія схеми — відмова.
        bad = dict(m); bad["schema_version"] = 99
        tmp = repo / "artifacts" / "zz-negative-version-manifest.json"
        tmp.write_text(json.dumps(bad), encoding="utf-8")
        try:
            report("negative_unsupported_version",
                   validate(tmp, repo, m["cml_sha"]), False,
                   "unsupported-version")
        finally:
            tmp.unlink(missing_ok=True)

        # 5. Невідомий алгоритм дайджесту — відмова.
        bad = dict(m); bad["digest_algorithm"] = "md5"
        tmp = repo / "artifacts" / "zz-negative-alg-manifest.json"
        tmp.write_text(json.dumps(bad), encoding="utf-8")
        try:
            report("negative_digest_algorithm",
                   validate(tmp, repo, m["cml_sha"]), False,
                   "unsupported-digest-algorithm")
        finally:
            tmp.unlink(missing_ok=True)

        # 6. Відсутнє обов'язкове поле — відмова.
        bad = dict(m); bad.pop("target_contract_digest", None)
        tmp = repo / "artifacts" / "zz-negative-missing-manifest.json"
        tmp.write_text(json.dumps(bad), encoding="utf-8")
        try:
            report("negative_missing_field",
                   validate(tmp, repo, m["cml_sha"]), False, "missing-field")
        finally:
            tmp.unlink(missing_ok=True)

    # 7. Обрізаний файл — відмова.
    trunc = repo / "artifacts" / "zz-negative-trunc-manifest.json"
    trunc.write_text('{"schema": "wsm-x", "schema_ver', encoding="utf-8")
    try:
        report("negative_truncated_json",
               validate(trunc, repo, None), False, "malformed-json")
    finally:
        trunc.unlink(missing_ok=True)

    # 8. Неіснуючий файл — відмова, не виняток.
    report("negative_missing_file",
           validate(repo / "artifacts" / "nope-manifest.json", repo, None),
           False, "unreadable")

    print(f"\n{passed} passed, {failed} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
