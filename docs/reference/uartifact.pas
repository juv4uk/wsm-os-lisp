unit uartifact;
{ Перевірка конверта CML-артефакту на боці runtime (Line B, Issue #125).

  МЕЖА ВІДПОВІДАЛЬНОСТІ. Цей модуль НЕ парсить JSON, НЕ рахує SHA-256 і
  НЕ інтерпретує семантику SENS. Він перевіряє сумісність уже розібраного
  конверта: чи збігаються схема, версія, алгоритм дайджесту, дайджести
  файлів, target-контракт і ревізія продюсера.

  Хто що робить:
    * хост (або Python-оракул) читає JSON і рахує дайджести;
    * цей модуль застосовує політику прийняття — fail-closed;
    * семантика лишається за SENS Contract 12.0, emission — за CML.

  Чому без fpjson і без власного SHA-256: у репозиторії немає жодного
  Pascal-модуля з fpjson, і додавання залежності заради перевірки полів
  збільшило б поверхню збірки без користі. Дайджести приходять рядками.

  Жодного покажчика назовні: усе — записи з рядками й числами. }
{$mode objfpc}{$H+}

interface

type
  { Розібраний конверт. Порожній рядок означає «поля не було». }
  TArtifactEnvelope = record
    Schema: string;
    SchemaVersion: Integer;
    DigestAlgorithm: string;
    CmlSha: string;
    ObjectDigest: string;
    AssemblyDigest: string;
    TargetContractDigest: string;
    ExportedCount: Integer;
    ImportsCount: Integer;
  end;

  { Коди відмови. Кожен — іменований, без «загальної помилки». }
  TVerdictCode = (
    vcOk,
    vcMissingProducerPin,
    vcMissingTargetPin,
    vcInvalidRevisionFormat,
    vcInvalidDigestFormat,
    vcMissingField,
    vcUnknownSchema,
    vcUnsupportedVersion,
    vcUnsupportedDigestAlgorithm,
    vcObjectDigestMismatch,
    vcAssemblyDigestMismatch,
    vcTargetContractMismatch,
    vcProducerRevisionMismatch,
    vcEmptyExportTable,
    vcBadImportTable
  );

  TVerdict = record
    Ok: Boolean;
    Code: TVerdictCode;
    Detail: string;      { ім'я поля або значення, що не збіглося }
  end;

const
  { This prototype recognizes only the existing D0 fixture envelope.
    It is not the canonical SENS compiler artifact format. }
  ARTIFACT_SUPPORTED_SCHEMA = 'wsm-d0-virtio-identity-fixture-artifact-manifest';
  ARTIFACT_SUPPORTED_VERSION = 2;
  ARTIFACT_DIGEST_ALGORITHM = 'sha256';

{ Порожній конверт — усе не задано. }
function EmptyEnvelope: TArtifactEnvelope;

{ Перевіряє конверт проти фактичних дайджестів файлів і ОБОВ'ЯЗКОВИХ
  незалежних pins. Відсутній pin — named fail-closed rejection. }
function ValidateEnvelope(const E: TArtifactEnvelope;
  const ActualObjectDigest, ActualAssemblyDigest: string;
  const PinnedCml, PinnedTargetContract: string): TVerdict;

{ Текстове ім'я коду — для логів і тестів. }
function VerdictCodeName(Code: TVerdictCode): string;

{ Самоперевірка. Порожній рядок означає успіх. }
function ArtifactSelfTest: string;

implementation

uses
  SysUtils;

function EmptyEnvelope: TArtifactEnvelope;
begin
  Result.Schema := '';
  Result.SchemaVersion := 0;
  Result.DigestAlgorithm := '';
  Result.CmlSha := '';
  Result.ObjectDigest := '';
  Result.AssemblyDigest := '';
  Result.TargetContractDigest := '';
  Result.ExportedCount := 0;
  Result.ImportsCount := 0;
end;

function Ok: TVerdict;
begin
  Result.Ok := True;
  Result.Code := vcOk;
  Result.Detail := '';
end;

function Reject(Code: TVerdictCode; const Detail: string): TVerdict;
begin
  Result.Ok := False;
  Result.Code := Code;
  Result.Detail := Detail;
end;

function VerdictCodeName(Code: TVerdictCode): string;
begin
  case Code of
    vcOk: Result := 'ok';
    vcMissingProducerPin: Result := 'missing-producer-pin';
    vcMissingTargetPin: Result := 'missing-target-pin';
    vcInvalidRevisionFormat: Result := 'invalid-revision-format';
    vcInvalidDigestFormat: Result := 'invalid-digest-format';
    vcMissingField: Result := 'missing-field';
    vcUnknownSchema: Result := 'unknown-schema';
    vcUnsupportedVersion: Result := 'unsupported-version';
    vcUnsupportedDigestAlgorithm: Result := 'unsupported-digest-algorithm';
    vcObjectDigestMismatch: Result := 'object-digest-mismatch';
    vcAssemblyDigestMismatch: Result := 'assembly-digest-mismatch';
    vcTargetContractMismatch: Result := 'target-contract-mismatch';
    vcProducerRevisionMismatch: Result := 'producer-revision-mismatch';
    vcEmptyExportTable: Result := 'empty-export-table';
    vcBadImportTable: Result := 'bad-import-table';
  else
    Result := 'unknown';
  end;
end;

function IsLowerHex(const S: string; ExpectedLength: SizeInt): Boolean;
var
  I: SizeInt;
  C: Char;
begin
  if Length(S) <> ExpectedLength then
    Exit(False);
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if not (((C >= '0') and (C <= '9')) or
            ((C >= 'a') and (C <= 'f'))) then
      Exit(False);
  end;
  Result := True;
end;

function ValidateEnvelope(const E: TArtifactEnvelope;
  const ActualObjectDigest, ActualAssemblyDigest: string;
  const PinnedCml, PinnedTargetContract: string): TVerdict;
begin
  { Обов'язкові поля. Перевіряються до будь-яких порівнянь, щоб відмова
    називала саме відсутнє поле. }
  if E.Schema = '' then
    Exit(Reject(vcMissingField, 'schema'));
  if E.SchemaVersion = 0 then
    Exit(Reject(vcMissingField, 'schema_version'));
  if E.DigestAlgorithm = '' then
    Exit(Reject(vcMissingField, 'digest_algorithm'));
  if E.CmlSha = '' then
    Exit(Reject(vcMissingField, 'cml_sha'));
  if E.ObjectDigest = '' then
    Exit(Reject(vcMissingField, 'object_digest'));
  if E.AssemblyDigest = '' then
    Exit(Reject(vcMissingField, 'assembly_digest'));
  if E.TargetContractDigest = '' then
    Exit(Reject(vcMissingField, 'target_contract_digest'));

  { Без незалежного конфігурування обох pins не приймаємо нічого. }
  if PinnedCml = '' then
    Exit(Reject(vcMissingProducerPin, 'contracts/cml.lock'));
  if PinnedTargetContract = '' then
    Exit(Reject(vcMissingTargetPin, 'target-abi-pin.lisp'));

  { Git revision — рівно 40 lowercase hex; усі SHA-256 — рівно 64. }
  if not IsLowerHex(PinnedCml, 40) or not IsLowerHex(E.CmlSha, 40) then
    Exit(Reject(vcInvalidRevisionFormat, 'cml_sha'));
  if not IsLowerHex(PinnedTargetContract, 64) or
     not IsLowerHex(E.TargetContractDigest, 64) or
     not IsLowerHex(E.ObjectDigest, 64) or
     not IsLowerHex(E.AssemblyDigest, 64) or
     not IsLowerHex(ActualObjectDigest, 64) or
     not IsLowerHex(ActualAssemblyDigest, 64) then
    Exit(Reject(vcInvalidDigestFormat, 'sha256 field'));

  { Schema identity is exact; a shared prefix is not admission. }
  if E.Schema <> ARTIFACT_SUPPORTED_SCHEMA then
    Exit(Reject(vcUnknownSchema, E.Schema));

  if E.SchemaVersion <> ARTIFACT_SUPPORTED_VERSION then
    Exit(Reject(vcUnsupportedVersion, IntToStr(E.SchemaVersion)));

  if E.DigestAlgorithm <> ARTIFACT_DIGEST_ALGORITHM then
    Exit(Reject(vcUnsupportedDigestAlgorithm, E.DigestAlgorithm));

  { Дайджести файлів мусять збігатися з тим, що реально лежить на диску.
    Фактичні значення дає хост — цей модуль їх не обчислює. }
  if E.ObjectDigest <> ActualObjectDigest then
    Exit(Reject(vcObjectDigestMismatch, E.ObjectDigest));
  if E.AssemblyDigest <> ActualAssemblyDigest then
    Exit(Reject(vcAssemblyDigestMismatch, E.AssemblyDigest));

  { Спочатку CML producer pin, потім exact target projection digest. }
  if E.CmlSha <> PinnedCml then
    Exit(Reject(vcProducerRevisionMismatch, E.CmlSha));
  if E.TargetContractDigest <> PinnedTargetContract then
    Exit(Reject(vcTargetContractMismatch, E.TargetContractDigest));

  if E.ExportedCount <= 0 then
    Exit(Reject(vcEmptyExportTable, 'exported'));
  if E.ImportsCount < 0 then
    Exit(Reject(vcBadImportTable, 'imports'));

  Result := Ok;
end;

function ArtifactSelfTest: string;
const
  { Actual independent pins from contracts/cml.lock and target-abi-pin.lisp.
    The committed D0 fixture has older, mismatching values and is rejected. }
  PINNED_CML_SHA = '004362ea3dbda8a0d2f73eb69c5b7ae43e07a609';
  PINNED_TARGET_SHA256 = 'ca9eab483faac8a09ff05adfe547b93e03580e1c78ee896c698ea2453e375ed5';
  REAL_OBJ_DIGEST = '1b35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb27';
  REAL_ASM_DIGEST = '5a1d7399b0cd1f0b257fc379b332d5689745b2ef36114eba7ad541d3f3ea2105';
  BAD_SHA256 = '0000000000000000000000000000000000000000000000000000000000000000';
  HISTORICAL_CML_SHA = '1266c83e26232d69d04ef71ce5bcf0bd8b745353';
  HISTORICAL_TARGET_SHA256 = '0752434756206092dd5e417ceb9a9dab76c47dff734f9990fbe7a454cec3bb97';
var
  E: TArtifactEnvelope;
  V: TVerdict;

  function GoodEnvelope: TArtifactEnvelope;
  begin
    Result := EmptyEnvelope;
    Result.Schema := ARTIFACT_SUPPORTED_SCHEMA;
    Result.SchemaVersion := 2;
    Result.DigestAlgorithm := 'sha256';
    Result.CmlSha := PINNED_CML_SHA;
    Result.ObjectDigest := REAL_OBJ_DIGEST;
    Result.AssemblyDigest := REAL_ASM_DIGEST;
    Result.TargetContractDigest := PINNED_TARGET_SHA256;
    Result.ExportedCount := 1;
    Result.ImportsCount := 8;
  end;

  procedure Check(const Name: string; const Got: TVerdict; WantOk: Boolean;
    WantCode: TVerdictCode);
  begin
    if Result <> '' then
      Exit;
    if Got.Ok <> WantOk then
      Result := Name + ': очікували ' + BoolToStr(WantOk, True) +
                ', отримали ' + BoolToStr(Got.Ok, True) +
                ' (' + VerdictCodeName(Got.Code) + ')'
    else if (not WantOk) and (Got.Code <> WantCode) then
      Result := Name + ': очікували код ' + VerdictCodeName(WantCode) +
                ', отримали ' + VerdictCodeName(Got.Code);
  end;

begin
  Result := '';

  { 1. Synthetic policy fixture: complete fields and independent pins match.
       This is NOT evidence that the old on-disk artifact came from this producer. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('complete_matching_policy_fields', V, True, vcOk);

  { 2. The historical D0 manifest's producer revision is not the active pin. }
  E := GoodEnvelope; E.CmlSha := HISTORICAL_CML_SHA;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('historical_producer_rejected', V, False, vcProducerRevisionMismatch);

  { 3. The historical D0 manifest's target projection digest is stale. }
  E := GoodEnvelope; E.TargetContractDigest := HISTORICAL_TARGET_SHA256;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('historical_target_rejected', V, False, vcTargetContractMismatch);

  { 4. Розбіжність дайджесту об'єкта. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, BAD_SHA256, REAL_ASM_DIGEST, PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('object_digest_mismatch', V, False, vcObjectDigestMismatch);

  { 5. Розбіжність дайджесту асемблера. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, BAD_SHA256, PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('assembly_digest_mismatch', V, False, vcAssemblyDigestMismatch);

  { 6. Непідтримувана версія схеми. }
  E := GoodEnvelope; E.SchemaVersion := 99;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('unsupported_version', V, False, vcUnsupportedVersion);

  { 7. Чужа схема, навіть із WSM-префіксом. }
  E := GoodEnvelope; E.Schema := 'wsm-unknown-artifact-v2';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('unknown_schema', V, False, vcUnknownSchema);

  { 8. Чужий алгоритм дайджесту. }
  E := GoodEnvelope; E.DigestAlgorithm := 'md5';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('unsupported_digest_algorithm', V, False, vcUnsupportedDigestAlgorithm);

  { 9. Відсутнє обов'язкове поле. }
  E := GoodEnvelope; E.TargetContractDigest := '';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('missing_field', V, False, vcMissingField);

  { 10. Порожня таблиця експорту. }
  E := GoodEnvelope; E.ExportedCount := 0;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('empty_export_table', V, False, vcEmptyExportTable);

  { 11. Missing producer pin rejects. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, '',
    PINNED_TARGET_SHA256);
  Check('missing_producer_pin_rejected', V, False, vcMissingProducerPin);

  { 12. Missing target pin rejects. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, '');
  Check('missing_target_pin_rejected', V, False, vcMissingTargetPin);

  { 13. Malformed Git commit is rejected before comparison. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    'not-a-commit', PINNED_TARGET_SHA256);
  Check('invalid_revision_format_rejected', V, False, vcInvalidRevisionFormat);

  { 14. Malformed SHA-256 is rejected before comparison. }
  E := GoodEnvelope; E.ObjectDigest := 'xyz';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('invalid_digest_format_rejected', V, False, vcInvalidDigestFormat);

  { 15-20. Хибні hex-входи зі спільних проб ecosystem (scripts/spilne/codec-bad.tsv):
    великі літери, пробіл, префікс 0x, не hex-літера, коротший і довший рядок. }
  E := GoodEnvelope;
  E.ObjectDigest := '1B35451EE9CE4DB304CC2CEDC9FA0D275827625A7CB1D7DEC5F2C78CF9CBBB27';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('invalid_digest_uppercase_rejected', V, False, vcInvalidDigestFormat);

  E := GoodEnvelope;
  E.ObjectDigest := '1b35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb 7';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('invalid_digest_space_rejected', V, False, vcInvalidDigestFormat);

  E := GoodEnvelope;
  E.ObjectDigest := '0x35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb27';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('invalid_digest_prefix_rejected', V, False, vcInvalidDigestFormat);

  E := GoodEnvelope;
  E.ObjectDigest := 'gb35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb27';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('invalid_digest_letter_g_rejected', V, False, vcInvalidDigestFormat);

  E := GoodEnvelope;
  E.ObjectDigest := '1b35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb2';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('invalid_digest_short_rejected', V, False, vcInvalidDigestFormat);

  E := GoodEnvelope;
  E.ObjectDigest := '1b35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb270';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    PINNED_CML_SHA, PINNED_TARGET_SHA256);
  Check('invalid_digest_long_rejected', V, False, vcInvalidDigestFormat);
end;

end.
