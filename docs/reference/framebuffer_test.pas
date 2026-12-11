program framebuffer_test;

{$mode objfpc}{$H+}

{
  Hosted CI compiles and executes this suite with FPC 3.3.1. The embedded
  UEFI ABI/QEMU framebuffer path remains a separate NOT_VERIFIED gate.
  Local: fpc -Mobjfpc framebuffer_test.pas && ./framebuffer_test

  Кожен тест друкує "PASS <назва>" або "FAIL <назва>: <причина>".
  Код виходу 1, якщо хоч один тест провалився.
}

uses
  SysUtils, uframebuffer;

var
  TotalTests: LongInt = 0;
  FailedTests: LongInt = 0;

{ ------------------------------------------------------------------ }
{ Допоміжні засоби перевірки                                         }
{ ------------------------------------------------------------------ }

procedure Run(const AName: string; AOk: Boolean; const AMsg: string);
begin
  Inc(TotalTests);
  if AOk then
    WriteLn('PASS ', AName)
  else
  begin
    Inc(FailedTests);
    WriteLn('FAIL ', AName, ': ', AMsg);
  end;
end;

{ Рядок-картинка рядка y: '#' — піксель увімкнено, '.' — вимкнено. }
function RowPattern(const fb: TFramebuffer; y: LongInt): string;
var
  x: LongInt;
begin
  Result := '';
  for x := 0 to fb.width - 1 do
    if FBGetPixel(fb, x, y) <> 0 then
      Result := Result + '#'
    else
      Result := Result + '.';
end;

{ Очікувана картинка: ranges — пари x1, x2 (піввідкриті інтервали). }
function MakePattern(AWidth: LongInt; const ranges: array of LongInt): string;
var
  i, k: LongInt;
  hit: Boolean;
begin
  Result := '';
  for i := 0 to AWidth - 1 do
  begin
    hit := False;
    k := 0;
    while k + 1 <= High(ranges) do
    begin
      if (i >= ranges[k]) and (i < ranges[k + 1]) then
        hit := True;
      Inc(k, 2);
    end;
    if hit then
      Result := Result + '#'
    else
      Result := Result + '.';
  end;
end;

{ Скільки пікселів увімкнено в усьому буфері. }
function CountOn(const fb: TFramebuffer): LongInt;
var
  x, y: LongInt;
begin
  Result := 0;
  for y := 0 to fb.height - 1 do
    for x := 0 to fb.width - 1 do
      if FBGetPixel(fb, x, y) <> 0 then
        Inc(Result);
end;

{ Усі байти буфера у шістнадцятковому вигляді — для порівняння станів. }
function DataBytes(const fb: TFramebuffer): string;
var
  i, size: LongInt;
begin
  Result := '';
  size := fb.rowBytes * fb.height;
  for i := 0 to size - 1 do
    Result := Result + IntToHex(fb.data[i], 2);
end;

{ ------------------------------------------------------------------ }
{ 1. Порожній буфер: усі пікселі 0                                   }
{ ------------------------------------------------------------------ }
procedure TestEmptyBufferAllZero(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
begin
  ok := True;
  msg := '';
  FBInit(fb, 32, 8);
  try
    if fb.rowBytes <> 4 then
    begin
      ok := False;
      msg := 'rowBytes = ' + IntToStr(fb.rowBytes) + ', очікувалось 4';
      Exit;
    end;
    if CountOn(fb) <> 0 then
    begin
      ok := False;
      msg := 'увімкнених пікселів ' + IntToStr(CountOn(fb)) + ', очікувалось 0';
      Exit;
    end;
    if DataBytes(fb) <> StringOfChar('0', 64) then
    begin
      ok := False;
      msg := 'байти не нулі: ' + DataBytes(fb);
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 2. put_pixel ставить рівно один піксель; сусіди не змінені          }
{ ------------------------------------------------------------------ }
procedure TestPutPixelSingle(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
begin
  ok := True;
  msg := '';
  FBInit(fb, 16, 4);
  try
    FBPutPixel(fb, 5, 2, True);
    if FBGetPixel(fb, 5, 2) <> 1 then
    begin
      ok := False; msg := 'цільовий піксель не встановлено'; Exit;
    end;
    if CountOn(fb) <> 1 then
    begin
      ok := False; msg := 'увімкнених ' + IntToStr(CountOn(fb)) + ', очікувалось 1'; Exit;
    end;
    if FBGetPixel(fb, 4, 2) <> 0 then
    begin ok := False; msg := 'сусід зліва змінений'; Exit; end;
    if FBGetPixel(fb, 6, 2) <> 0 then
    begin ok := False; msg := 'сусід справа змінений'; Exit; end;
    if FBGetPixel(fb, 5, 1) <> 0 then
    begin ok := False; msg := 'сусід зверху змінений'; Exit; end;
    if FBGetPixel(fb, 5, 3) <> 0 then
    begin ok := False; msg := 'сусід знизу змінений'; Exit; end;
    FBPutPixel(fb, 5, 2, False);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'після вимкнення лишились пікселі'; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 3. Два пікселі в одному байті (x=0 і x=7) не псують один одного     }
{ ------------------------------------------------------------------ }
procedure TestTwoPixelsInOneByte(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
begin
  ok := True;
  msg := '';
  FBInit(fb, 16, 2);
  try
    FBPutPixel(fb, 0, 0, True);
    FBPutPixel(fb, 7, 0, True);
    if FBGetPixel(fb, 0, 0) <> 1 then
    begin ok := False; msg := 'x=0 не встановлено'; Exit; end;
    if FBGetPixel(fb, 7, 0) <> 1 then
    begin ok := False; msg := 'x=7 не встановлено'; Exit; end;
    if fb.data[0] <> $81 then
    begin
      ok := False;
      msg := 'байт 0 = ' + IntToHex(fb.data[0], 2) + ', очікувалось 81';
      Exit;
    end;
    if CountOn(fb) <> 2 then
    begin ok := False; msg := 'увімкнених ' + IntToStr(CountOn(fb)) + ', очікувалось 2'; Exit; end;
    FBPutPixel(fb, 0, 0, False);
    if fb.data[0] <> $01 then
    begin
      ok := False;
      msg := 'після вимкнення x=0 байт 0 = ' + IntToHex(fb.data[0], 2) + ', очікувалось 01';
      Exit;
    end;
    if FBGetPixel(fb, 7, 0) <> 1 then
    begin ok := False; msg := 'x=7 згас разом із x=0'; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 4. fill_span заповнює рівно [x1, x2)                               }
{ ------------------------------------------------------------------ }
procedure TestFillSpanExact(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 32, 3);
  try
    FBFillSpan(fb, 4, 12, 1, True);
    p := RowPattern(fb, 1);
    want := MakePattern(32, [4, 12]);
    if p <> want then
    begin
      ok := False;
      msg := 'рядок 1 = ' + p + ', очікувалось ' + want;
      Exit;
    end;
    if CountOn(fb) <> 8 then
    begin ok := False; msg := 'увімкнених ' + IntToStr(CountOn(fb)) + ', очікувалось 8'; Exit; end;
    if RowPattern(fb, 0) <> StringOfChar('.', 32) then
    begin ok := False; msg := 'рядок 0 зачеплений'; Exit; end;
    if RowPattern(fb, 2) <> StringOfChar('.', 32) then
    begin ok := False; msg := 'рядок 2 зачеплений'; Exit; end;
    { порожній відрізок — без ефекту }
    FBFillSpan(fb, 9, 9, 1, True);
    if CountOn(fb) <> 8 then
    begin ok := False; msg := 'порожній відрізок щось змінив'; Exit; end;
    { вимкнення тим самим відрізком }
    FBFillSpan(fb, 4, 12, 1, False);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'після вимкнення лишились пікселі'; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 5. fill_span за межами екрана обрізається, не падає                 }
{ ------------------------------------------------------------------ }
procedure TestFillSpanClippedToScreen(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 20, 2);
  try
    FBFillSpan(fb, -100, 1000, 0, True);
    want := MakePattern(20, [0, 20]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin ok := False; msg := 'рядок 0 = ' + p + ', очікувалось ' + want; Exit; end;
    FBFillSpan(fb, 15, 999, 1, True);
    want := MakePattern(20, [15, 20]);
    p := RowPattern(fb, 1);
    if p <> want then
    begin ok := False; msg := 'рядок 1 = ' + p + ', очікувалось ' + want; Exit; end;
    { рядки поза екраном — без ефекту і без падіння }
    FBFillSpan(fb, 0, 20, -1, True);
    FBFillSpan(fb, 0, 20, 2, True);
    if CountOn(fb) <> 25 then
    begin
      ok := False;
      msg := 'увімкнених ' + IntToStr(CountOn(fb)) + ', очікувалось 25';
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 6. fill_span з відсіканням: регіон пропускає лише частину          }
{ ------------------------------------------------------------------ }
procedure TestFillSpanClippedByRegion(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  r: TRegion;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 32, 4);
  try
    RegionInit(r);
    RegionAddSpan(r, 1, 8, 16);
    FBSetClip(fb, r);
    FBFillSpan(fb, 0, 32, 1, True);
    want := MakePattern(32, [8, 16]);
    p := RowPattern(fb, 1);
    if p <> want then
    begin ok := False; msg := 'рядок 1 = ' + p + ', очікувалось ' + want; Exit; end;
    if CountOn(fb) <> 8 then
    begin ok := False; msg := 'більше нічого не має бути увімкненим'; Exit; end;
    { відрізок, що перетинає регіон частково з іншого боку }
    FBClear(fb);
    FBFillSpan(fb, 12, 20, 1, True);
    want := MakePattern(32, [12, 16]);
    p := RowPattern(fb, 1);
    if p <> want then
    begin ok := False; msg := 'правий край: ' + p + ', очікувалось ' + want; Exit; end;
    { кілька інтервалів у тому самому рядку }
    FBClear(fb);
    RegionInit(r);
    RegionAddSpan(r, 2, 0, 4);
    RegionAddSpan(r, 2, 10, 14);
    FBSetClip(fb, r);
    FBFillSpan(fb, 0, 32, 2, True);
    want := MakePattern(32, [0, 4, 10, 14]);
    p := RowPattern(fb, 2);
    if p <> want then
    begin ok := False; msg := 'два інтервали: ' + p + ', очікувалось ' + want; Exit; end;
    if CountOn(fb) <> 8 then
    begin
      ok := False;
      msg := 'увімкнених ' + IntToStr(CountOn(fb)) + ', очікувалось 8';
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 7. fill_rect заповнює рівно площу                                  }
{ ------------------------------------------------------------------ }
procedure TestFillRectArea(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  y: LongInt;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 24, 10);
  try
    FBFillRect(fb, 3, 2, 11, 6, True);
    if CountOn(fb) <> 32 then
    begin
      ok := False;
      msg := 'площа ' + IntToStr(CountOn(fb)) + ', очікувалось 32 (8x4)';
      Exit;
    end;
    want := MakePattern(24, [3, 11]);
    for y := 2 to 5 do
    begin
      p := RowPattern(fb, y);
      if p <> want then
      begin
        ok := False;
        msg := 'рядок ' + IntToStr(y) + ' = ' + p + ', очікувалось ' + want;
        Exit;
      end;
    end;
    if RowPattern(fb, 1) <> StringOfChar('.', 24) then
    begin ok := False; msg := 'рядок над прямокутником зачеплений'; Exit; end;
    if RowPattern(fb, 6) <> StringOfChar('.', 24) then
    begin ok := False; msg := 'рядок під прямокутником зачеплений'; Exit; end;
    { нульова ширина — без ефекту }
    FBFillRect(fb, 5, 5, 5, 9, True);
    if CountOn(fb) <> 32 then
    begin ok := False; msg := 'нульова ширина щось змінила'; Exit; end;
    { стирання прямокутником }
    FBFillRect(fb, 3, 2, 11, 6, False);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'після стирання лишились пікселі'; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 8. invert_span двічі поспіль повертає початковий стан               }
{ ------------------------------------------------------------------ }
procedure TestInvertSpanTwiceRestores(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  before, after: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 32, 2);
  try
    FBFillSpan(fb, 0, 16, 0, True);
    before := DataBytes(fb);
    FBInvertSpan(fb, 4, 28, 0);
    if FBGetPixel(fb, 0, 0) <> 1 then
    begin ok := False; msg := 'x=0 поза відрізком змінився'; Exit; end;
    if FBGetPixel(fb, 4, 0) <> 0 then
    begin ok := False; msg := 'x=4 не інвертовано з 1 у 0'; Exit; end;
    if FBGetPixel(fb, 15, 0) <> 0 then
    begin ok := False; msg := 'x=15 не інвертовано з 1 у 0'; Exit; end;
    if FBGetPixel(fb, 16, 0) <> 1 then
    begin ok := False; msg := 'x=16 не інвертовано з 0 у 1'; Exit; end;
    if FBGetPixel(fb, 27, 0) <> 1 then
    begin ok := False; msg := 'x=27 не інвертовано з 0 у 1'; Exit; end;
    if FBGetPixel(fb, 28, 0) <> 0 then
    begin ok := False; msg := 'x=28 поза відрізком змінився'; Exit; end;
    FBInvertSpan(fb, 4, 28, 0);
    after := DataBytes(fb);
    if after <> before then
    begin
      ok := False;
      msg := 'стан не відновлено: ' + after + ' <> ' + before;
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 9. fill_span з від'ємними координатами обрізається правильно        }
{ ------------------------------------------------------------------ }
procedure TestFillSpanNegativeX(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 20, 2);
  try
    FBFillSpan(fb, -10, -3, 0, True);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'повністю зліва щось увімкнуло'; Exit; end;
    FBFillSpan(fb, -10, 3, 0, True);
    want := MakePattern(20, [0, 3]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin ok := False; msg := 'частково зліва: ' + p + ', очікувалось ' + want; Exit; end;
    FBClear(fb);
    FBFillSpan(fb, -1, 1, 1, True);
    want := MakePattern(20, [0, 1]);
    p := RowPattern(fb, 1);
    if p <> want then
    begin ok := False; msg := 'один піксель на межі: ' + p + ', очікувалось ' + want; Exit; end;
    FBClear(fb);
    FBFillSpan(fb, -10, -10, 0, True);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'порожній від''ємний відрізок щось змінив'; Exit; end;
    FBFillSpan(fb, 0, 20, -5, True);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'від''ємний Y щось увімкнув'; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 10. Рядок вирівняний по байту (ширина 10 => 2 байти на рядок)       }
{ ------------------------------------------------------------------ }
procedure TestRowByteAlignment(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
begin
  ok := True;
  msg := '';
  FBInit(fb, 10, 3);
  try
    if fb.rowBytes <> 2 then
    begin
      ok := False;
      msg := 'rowBytes = ' + IntToStr(fb.rowBytes) + ', очікувалось 2';
      Exit;
    end;
    if fb.rowBytes * fb.height <> 6 then
    begin ok := False; msg := 'усього байтів не 6'; Exit; end;
    FBPutPixel(fb, 9, 0, True);
    { x=9 — другий байт рядка, зсув 1 => біт 6 => $40 }
    if fb.data[1] <> $40 then
    begin
      ok := False;
      msg := 'байт 1 = ' + IntToHex(fb.data[1], 2) + ', очікувалось 40';
      Exit;
    end;
    if fb.data[2] <> $00 then
    begin ok := False; msg := 'перший байт рядка 1 зачеплений'; Exit; end;
    if FBGetPixel(fb, 0, 1) <> 0 then
    begin ok := False; msg := 'піксель (0,1) зачеплений'; Exit; end;
    FBFillSpan(fb, 0, 10, 1, True);
    if CountOn(fb) <> 11 then
    begin
      ok := False;
      msg := 'увімкнених ' + IntToStr(CountOn(fb)) + ', очікувалось 11';
      Exit;
    end;
    if fb.data[4] <> $00 then
    begin ok := False; msg := 'перший байт рядка 2 зачеплений'; Exit; end;
    if FBGetPixel(fb, 0, 2) <> 0 then
    begin ok := False; msg := 'піксель (0,2) зачеплений'; Exit; end;
    { невикористані біти хвоста другого байта лишаються нулями }
    if (fb.data[3] and $3F) <> $00 then
    begin
      ok := False;
      msg := 'невикористані біти хвоста не нулі: ' + IntToHex(fb.data[3], 2);
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 11. Малювання поза регіоном не змінює нічого                       }
{ ------------------------------------------------------------------ }
procedure TestDrawOutsideRegionChangesNothing(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  r: TRegion;
  before: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 32, 6);
  try
    RegionInit(r);
    RegionAddSpan(r, 2, 8, 16);
    FBSetClip(fb, r);
    before := DataBytes(fb);
    FBPutPixel(fb, 0, 0, True);
    FBPutPixel(fb, 20, 2, True);
    FBFillSpan(fb, 0, 8, 2, True);
    FBFillRect(fb, 0, 3, 32, 6, True);
    FBInvertSpan(fb, 0, 8, 2);
    if DataBytes(fb) <> before then
    begin
      ok := False;
      msg := 'жоден біт не мав змінитися, стало: ' + DataBytes(fb);
      Exit;
    end;
    { у межах регіону — малює }
    FBPutPixel(fb, 8, 2, True);
    if FBGetPixel(fb, 8, 2) <> 1 then
    begin ok := False; msg := 'у межах регіону не малює'; Exit; end;
    { порожній регіон забороняє все }
    FBClear(fb);
    RegionInit(r);
    FBSetClip(fb, r);
    FBFillSpan(fb, 0, 32, 0, True);
    FBPutPixel(fb, 0, 0, True);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'порожній регіон не заблокував малювання'; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 12. invert_span обрізається регіоном                               }
{ ------------------------------------------------------------------ }
procedure TestInvertSpanClippedByRegion(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  r: TRegion;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 32, 2);
  try
    FBFillSpan(fb, 0, 32, 0, True);
    RegionInit(r);
    RegionAddSpan(r, 0, 8, 16);
    FBSetClip(fb, r);
    FBInvertSpan(fb, 0, 32, 0);
    want := MakePattern(32, [0, 8, 16, 32]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin
      ok := False;
      msg := 'інвертовано не те: ' + p + ', очікувалось ' + want;
      Exit;
    end;
    FBInvertSpan(fb, 0, 32, 0);
    want := MakePattern(32, [0, 32]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin ok := False; msg := 'стан не відновлено: ' + p; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 13. clear() обнуляє все і не знімає регіон                         }
{ ------------------------------------------------------------------ }
procedure TestClearAndClipPreserved(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  r: TRegion;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 16, 2);
  try
    FBFillSpan(fb, 0, 16, 0, True);
    FBFillSpan(fb, 0, 16, 1, True);
    RegionInit(r);
    RegionAddSpan(r, 0, 0, 4);
    FBSetClip(fb, r);
    FBClear(fb);
    if CountOn(fb) <> 0 then
    begin ok := False; msg := 'clear() не обнулив усе'; Exit; end;
    FBFillSpan(fb, 0, 16, 0, True);
    want := MakePattern(16, [0, 4]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin ok := False; msg := 'регіон втрачено: ' + p; Exit; end;
    if RowPattern(fb, 1) <> StringOfChar('.', 16) then
    begin ok := False; msg := 'рядок 1 поза регіоном увімкнено'; Exit; end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 14. set_clip копіює регіон                                         }
{ ------------------------------------------------------------------ }
procedure TestRegionCopyIsolation(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  r: TRegion;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 16, 2);
  try
    RegionInit(r);
    RegionAddSpan(r, 0, 0, 4);
    FBSetClip(fb, r);
    { псуємо зовнішню структуру після встановлення }
    RegionAddSpan(r, 0, 0, 16);
    FBFillSpan(fb, 0, 16, 0, True);
    want := MakePattern(16, [0, 4]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin
      ok := False;
      msg := 'буфер не має власної копії регіону: ' + p;
      Exit;
    end;
    FBSetClipWhole(fb);
    FBClear(fb);
    FBFillSpan(fb, 0, 16, 0, True);
    want := MakePattern(16, [0, 16]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin ok := False; msg := 'після зняття відсікання не весь екран: ' + p; Exit; end;
  finally
    FBDone(fb);
  end;
end;


{ ------------------------------------------------------------------ }
{ 15. Перекриті інтервали утворюють одну множину пікселів             }
{ ------------------------------------------------------------------ }
procedure TestOverlappingClipSpansUnion(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  r: TRegion;
  p, want: string;
begin
  ok := True;
  msg := '';
  FBInit(fb, 32, 1);
  try
    FBFillSpan(fb, 0, 32, 0, True);
    RegionInit(r);
    RegionAddSpan(r, 0, 8, 16);
    RegionAddSpan(r, 0, 12, 20);
    { Друга смуга з тим самим Y також належить тому самому регіону. }
    r.count := 2;
    r.bands[1].y := 0;
    r.bands[1].count := 1;
    r.bands[1].spans[0].x1 := 18;
    r.bands[1].spans[0].x2 := 24;
    FBSetClip(fb, r);
    FBInvertSpan(fb, 0, 32, 0);
    want := MakePattern(32, [0, 8, 24, 32]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin
      ok := False;
      msg := 'об''єднання [8,24) інвертовано не один раз: ' + p;
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 16. Непарна ширина: padding bits не змінюються і рядки ізольовані       }
{ ------------------------------------------------------------------ }
procedure TestOddWidthTailBits(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
begin
  ok := True;
  msg := '';
  FBInit(fb, 9, 2);
  try
    if fb.rowBytes <> 2 then
    begin
      ok := False;
      msg := 'width=9 має rowBytes=2, отримано ' + IntToStr(fb.rowBytes);
      Exit;
    end;
    FBFillSpan(fb, 0, 9, 0, True);
    if (fb.data[0] <> $FF) or (fb.data[1] <> $80) or
       (fb.data[2] <> 0) or (fb.data[3] <> 0) then
    begin
      ok := False;
      msg := 'padding або межа рядка пошкоджені';
      Exit;
    end;
    FBPutPixel(fb, 8, 1, True);
    if (fb.data[2] <> 0) or (fb.data[3] <> $80) or
       (FBGetPixel(fb, 8, 1) <> 1) or (FBGetPixel(fb, 9, 1) <> 0) then
    begin
      ok := False;
      msg := 'крайній піксель другого рядка записано неправильно';
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ 17. Межі структур і арифметика розміру відхиляються без доступу за ними }
{ ------------------------------------------------------------------ }

procedure TestFramebufferBoundsFailClosed(out ok: Boolean; out msg: string);
var
  fb: TFramebuffer;
  r: TRegion;
  raised: Boolean;
  p, want: string;
begin
  ok := True;
  msg := '';

  if RowBytesFor(High(LongInt)) <> 268435456 then
  begin
    ok := False;
    msg := 'RowBytesFor переповнився на High(LongInt)';
    Exit;
  end;
  if PixelMask(-10, -1) <> 0 then
  begin
    ok := False;
    msg := 'PixelMask не відхилив інтервал ліворуч від байта';
    Exit;
  end;
  if PixelMask(9, 20) <> 0 then
  begin
    ok := False;
    msg := 'PixelMask не відхилив інтервал праворуч від байта';
    Exit;
  end;
  if BitForX(-1) <> 0 then
  begin
    ok := False;
    msg := 'BitForX не нормалізував від''ємний X';
    Exit;
  end;

  FillChar(fb, SizeOf(fb), 0);
  raised := False;
  try
    FBInit(fb, High(LongInt), 128);
  except
    on ERangeError do
      raised := True;
  end;
  if not raised then
  begin
    FBDone(fb);
    ok := False;
    msg := 'FBInit не відхилив переповнення byte size';
    Exit;
  end;
  FBDone(fb);

  FBInit(fb, 16, 1);
  try
    RegionInit(r);
    r.count := MAX_BANDS + 1;
    raised := False;
    try
      FBSetClip(fb, r);
    except
      on ERangeError do
        raised := True;
    end;
    if not raised then
    begin
      ok := False;
      msg := 'FBSetClip прийняв count понад MAX_BANDS';
      Exit;
    end;

    RegionInit(r);
    r.count := 1;
    r.bands[0].count := MAX_SPANS + 1;
    raised := False;
    try
      FBSetClip(fb, r);
    except
      on ERangeError do
        raised := True;
    end;
    if not raised then
    begin
      ok := False;
      msg := 'FBSetClip прийняв count понад MAX_SPANS';
      Exit;
    end;

    { Відхилений clip не повинен частково замінити попередній режим. }
    FBFillSpan(fb, 0, 16, 0, True);
    want := MakePattern(16, [0, 16]);
    p := RowPattern(fb, 0);
    if p <> want then
    begin
      ok := False;
      msg := 'після відхилення clip змінився стан буфера: ' + p;
      Exit;
    end;
  finally
    FBDone(fb);
  end;
end;

{ ------------------------------------------------------------------ }
{ Запуск                                                             }
{ ------------------------------------------------------------------ }
var
  ok: Boolean;
  msg: string;
begin
  TestEmptyBufferAllZero(ok, msg);
  Run('test_empty_buffer_all_zero', ok, msg);

  TestPutPixelSingle(ok, msg);
  Run('test_put_pixel_single', ok, msg);

  TestTwoPixelsInOneByte(ok, msg);
  Run('test_two_pixels_in_one_byte', ok, msg);

  TestFillSpanExact(ok, msg);
  Run('test_fill_span_exact', ok, msg);

  TestFillSpanClippedToScreen(ok, msg);
  Run('test_fill_span_clipped_to_screen', ok, msg);

  TestFillSpanClippedByRegion(ok, msg);
  Run('test_fill_span_clipped_by_region', ok, msg);

  TestFillRectArea(ok, msg);
  Run('test_fill_rect_area', ok, msg);

  TestInvertSpanTwiceRestores(ok, msg);
  Run('test_invert_span_twice_restores', ok, msg);

  TestFillSpanNegativeX(ok, msg);
  Run('test_fill_span_negative_x', ok, msg);

  TestRowByteAlignment(ok, msg);
  Run('test_row_byte_alignment', ok, msg);

  TestDrawOutsideRegionChangesNothing(ok, msg);
  Run('test_draw_outside_region_changes_nothing', ok, msg);

  TestInvertSpanClippedByRegion(ok, msg);
  Run('test_invert_span_clipped_by_region', ok, msg);

  TestClearAndClipPreserved(ok, msg);
  Run('test_clear_and_clip_preserved', ok, msg);

  TestRegionCopyIsolation(ok, msg);
  Run('test_region_copy_isolation', ok, msg);

  TestOverlappingClipSpansUnion(ok, msg);
  Run('test_overlapping_clip_spans_are_unioned_once', ok, msg);

  TestOddWidthTailBits(ok, msg);
  Run('test_odd_width_tail_bits_and_row_isolation', ok, msg);

  TestFramebufferBoundsFailClosed(ok, msg);
  Run('test_framebuffer_bounds_fail_closed', ok, msg);

  WriteLn(IntToStr(TotalTests - FailedTests), ' tests passed');
  if FailedTests > 0 then
  begin
    WriteLn(IntToStr(FailedTests), ' tests FAILED');
    Halt(1);
  end;
end.
