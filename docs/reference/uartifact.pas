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
  ARTIFACT_SCHEMA_PREFIX = 'wsm-';
  ARTIFACT_SUPPORTED_VERSION = 2;
  ARTIFACT_DIGEST_ALGORITHM = 'sha256';

{ Порожній конверт — усе не задано. }
function EmptyEnvelope: TArtifactEnvelope;

{ Перевіряє конверт проти фактичних дайджестів файлів, пінованого
  target-контракту й пінованої ревізії CML.

  Порожній PinnedCml або PinnedTargetContract означає «пін не заданий» —
  тоді відповідна перевірка пропускається, але це видно з коду виклику,
  а не приховано. }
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

function StartsWith(const S, Prefix: string): Boolean;
begin
  Result := (Length(S) >= Length(Prefix)) and
            (Copy(S, 1, Length(Prefix)) = Prefix);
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

  if not StartsWith(E.Schema, ARTIFACT_SCHEMA_PREFIX) then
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

  { target-контракт: артефакт під інший контракт не приймається. }
  if (PinnedTargetContract <> '') and
     (E.TargetContractDigest <> PinnedTargetContract) then
    Exit(Reject(vcTargetContractMismatch, E.TargetContractDigest));

  { Ревізія продюсера: артефакт від непінованої CML не приймається. }
  if (PinnedCml <> '') and (E.CmlSha <> PinnedCml) then
    Exit(Reject(vcProducerRevisionMismatch, E.CmlSha));

  if E.ExportedCount <= 0 then
    Exit(Reject(vcEmptyExportTable, 'exported'));
  if E.ImportsCount < 0 then
    Exit(Reject(vcBadImportTable, 'imports'));

  Result := Ok;
end;

function ArtifactSelfTest: string;
const
  { Значення взяті з реального артефакту
    artifacts/d0-virtio-identity-fixture-manifest.json і перевірені
    Python-оракулом artifact_envelope_ref.py. }
  REAL_OBJ_DIGEST = '1b35451ee9ce4db304cc2cedc9fa0d275827625a7cb1d7dec5f2c78cf9cbbb27';
  REAL_ASM_DIGEST = '5a1d7399b0cd1f0b257fc379b332d5689745b2ef36114eba7ad541d3f3ea2105';
  REAL_CML_SHA    = '1266c83e26232d69d04ef71ce5bcf0bd8b745353';
  REAL_TARGET     = '0752434756206092dd5e417ceb9a9dab76c47dff734f9990fbe7a454cec3bb97';
var
  E: TArtifactEnvelope;
  V: TVerdict;

  function GoodEnvelope: TArtifactEnvelope;
  begin
    Result := EmptyEnvelope;
    Result.Schema := 'wsm-d0-virtio-identity-fixture-artifact-manifest';
    Result.SchemaVersion := 2;
    Result.DigestAlgorithm := 'sha256';
    Result.CmlSha := REAL_CML_SHA;
    Result.ObjectDigest := REAL_OBJ_DIGEST;
    Result.AssemblyDigest := REAL_ASM_DIGEST;
    Result.TargetContractDigest := REAL_TARGET;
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

  { 1. Реальний конверт із відповідним піном приймається. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, REAL_CML_SHA, REAL_TARGET);
  Check('real_envelope_accepted', V, True, vcOk);

  { 2. Розбіжність дайджесту об'єкта. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, 'deadbeef', REAL_ASM_DIGEST, REAL_CML_SHA, REAL_TARGET);
  Check('object_digest_mismatch', V, False, vcObjectDigestMismatch);

  { 3. Розбіжність дайджесту асемблера. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, 'deadbeef', REAL_CML_SHA, REAL_TARGET);
  Check('assembly_digest_mismatch', V, False, vcAssemblyDigestMismatch);

  { 4. Непідтримувана версія схеми. }
  E := GoodEnvelope; E.SchemaVersion := 99;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, REAL_CML_SHA, REAL_TARGET);
  Check('unsupported_version', V, False, vcUnsupportedVersion);

  { 5. Чужа схема. }
  E := GoodEnvelope; E.Schema := 'other-thing';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, REAL_CML_SHA, REAL_TARGET);
  Check('unknown_schema', V, False, vcUnknownSchema);

  { 6. Чужий алгоритм дайджесту. }
  E := GoodEnvelope; E.DigestAlgorithm := 'md5';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, REAL_CML_SHA, REAL_TARGET);
  Check('unsupported_digest_algorithm', V, False, vcUnsupportedDigestAlgorithm);

  { 7. Відсутнє обов'язкове поле. }
  E := GoodEnvelope; E.TargetContractDigest := '';
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, REAL_CML_SHA, REAL_TARGET);
  Check('missing_field', V, False, vcMissingField);

  { 8. Артефакт від іншої ревізії CML. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST,
    '0000000000000000000000000000000000000000', REAL_TARGET);
  Check('producer_revision_mismatch', V, False, vcProducerRevisionMismatch);

  { 9. Артефакт під інший target-контракт. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, REAL_CML_SHA,
    '1111111111111111111111111111111111111111');
  Check('target_contract_mismatch', V, False, vcTargetContractMismatch);

  { 10. Порожня таблиця експорту. }
  E := GoodEnvelope; E.ExportedCount := 0;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, REAL_CML_SHA, REAL_TARGET);
  Check('empty_export_table', V, False, vcEmptyExportTable);

  { 11. Пін не заданий — перевірка ревізії пропускається, але решта діє. }
  E := GoodEnvelope;
  V := ValidateEnvelope(E, REAL_OBJ_DIGEST, REAL_ASM_DIGEST, '', '');
  Check('no_pin_still_accepts_valid', V, True, vcOk);
end;

end.
