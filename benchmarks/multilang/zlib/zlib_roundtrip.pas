{ SPDX-License-Identifier: LicenseRef-VOLNOSTI }
program ZlibRoundtrip;

{$mode objfpc}
{$H+}

uses
  ctypes, SysUtils;

const
  BuildRevision = 0;
  InputSize = 4096;
  BufferSize = 8192;
  ZOk = 0;
  ZStreamError = -2;
  ZDataError = -3;
  ZBufferError = -5;
  ZBestSpeed = 1;

type
  TInputBuffer = array[0..InputSize - 1] of Byte;
  TCompressedBuffer = array[0..BufferSize - 1] of Byte;

function ZlibVersion: PChar; cdecl; external 'z' name 'zlibVersion';
function CompressBound(SourceLen: culong): culong; cdecl;
  external 'z' name 'compressBound';
function Compress2(Dest: PByte; var DestLen: culong; Source: PByte;
  SourceLen: culong; Level: cint): cint; cdecl;
  external 'z' name 'compress2';
function Uncompress(Dest: PByte; var DestLen: culong; Source: PByte;
  SourceLen: culong): cint; cdecl;
  external 'z' name 'uncompress';
function Crc32(Crc: culong; Buffer: PByte; Len: cuint): culong; cdecl;
  external 'z' name 'crc32';

procedure Fail(const MessageText: string);
begin
  WriteLn(StdErr, 'PASCAL-C-ZLIB-FAIL: ', MessageText);
  Halt(1);
end;

var
  Source: TInputBuffer;
  Compressed: TCompressedBuffer;
  Roundtrip: TInputBuffer;
  Corrupted: TCompressedBuffer;
  I: SizeInt;
  Bound: culong;
  CompressedLen: culong;
  OutputLen: culong;
  Checksum: culong;
  ResultCode: cint;

begin
  if (SizeOf(culong) <> 8) or (SizeOf(cuint) <> 4) or
     (SizeOf(Pointer) <> 8) then
    Fail('expected LP64 widths: ulong=8 uint=4 pointer=8');

  if (ZlibVersion = nil) or (ZlibVersion^ = #0) then
    Fail('zlibVersion returned an empty version');

  for I := 0 to High(Source) do
    Source[I] := Byte((I * 29 + 17) and $ff);

  Bound := CompressBound(culong(InputSize));
  if Bound > culong(BufferSize) then
    Fail('compressBound exceeds caller buffer');

  CompressedLen := culong(BufferSize);
  ResultCode := Compress2(@Compressed[0], CompressedLen, @Source[0],
    culong(InputSize), ZBestSpeed);
  if (ResultCode <> ZOk) or (CompressedLen = 0) or
     (CompressedLen > culong(BufferSize)) then
    Fail('compress2 did not produce a bounded output');

  OutputLen := culong(InputSize);
  ResultCode := Uncompress(@Roundtrip[0], OutputLen, @Compressed[0],
    CompressedLen);
  if (ResultCode <> ZOk) or (OutputLen <> culong(InputSize)) then
    Fail('uncompress returned an unexpected status or length');
  for I := 0 to High(Source) do
    if Source[I] <> Roundtrip[I] then
      Fail('uncompress round-trip bytes differ');

  Move(Compressed[0], Corrupted[0], SizeInt(CompressedLen));
  Corrupted[SizeInt(CompressedLen - 1)] :=
    Corrupted[SizeInt(CompressedLen - 1)] xor $ff;
  OutputLen := culong(InputSize);
  ResultCode := Uncompress(@Roundtrip[0], OutputLen, @Corrupted[0],
    CompressedLen);
  if ResultCode <> ZDataError then
    Fail('corrupted checksum was not rejected as Z_DATA_ERROR');

  OutputLen := 1;
  ResultCode := Uncompress(@Roundtrip[0], OutputLen, @Compressed[0],
    CompressedLen);
  if ResultCode <> ZBufferError then
    Fail('undersized output was not rejected as Z_BUF_ERROR');

  OutputLen := culong(BufferSize);
  ResultCode := Compress2(@Compressed[0], OutputLen, @Source[0],
    culong(InputSize), 99);
  if ResultCode <> ZStreamError then
    Fail('invalid compression level was not rejected as Z_STREAM_ERROR');

  Checksum := Crc32(0, @Source[0], cuint(InputSize));
  WriteLn('abi=LP64 sizeof_ulong=', SizeOf(culong),
    ' sizeof_uint=', SizeOf(cuint), ' sizeof_pointer=', SizeOf(Pointer));
  WriteLn('zlib_version=', StrPas(ZlibVersion));
  WriteLn('revision=', BuildRevision);
  WriteLn('roundtrip=PASS bytes=', InputSize);
  WriteLn('crc32=', IntToStr(Int64(Checksum)));
  WriteLn('negative checksum_corruption=Z_DATA_ERROR');
  WriteLn('negative output_too_small=Z_BUF_ERROR');
  WriteLn('negative invalid_compression_level=Z_STREAM_ERROR');
end.
