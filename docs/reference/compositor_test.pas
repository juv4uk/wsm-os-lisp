program compositor_test;

{$mode objfpc}{$H+}

uses
  SysUtils, uregion, uframebuffer, uwindows, ucompositor;

var
  TotalTests: LongInt = 0;
  FailedTests: LongInt = 0;
  PaintWhole: Boolean = False;
  FailNextPaint: Boolean = False;

procedure Run(const Name: string; Passed: Boolean; const Detail: string);
begin
  Inc(TotalTests);
  if Passed then
    WriteLn('PASS ', Name)
  else
  begin
    Inc(FailedTests);
    WriteLn('FAIL ', Name, ': ', Detail);
  end;
end;

function RowPattern(const FB: TFramebuffer; Y: LongInt): string;
var
  X: LongInt;
begin
  Result := '';
  for X := 0 to FB.width - 1 do
    if FBGetPixel(FB, X, Y) <> 0 then
      Result := Result + '#'
    else
      Result := Result + '.';
end;

procedure PaintWindow(var FB: TFramebuffer; WindowId: LongInt;
  const Bounds: TRect);
begin
  if FailNextPaint then
  begin
    FailNextPaint := False;
    raise Exception.Create('synthetic paint failure');
  end;
  if PaintWhole then
    FBFillRect(FB, 0, 0, FB.width, FB.height, WindowId <> 2)
  else
    FBFillRect(FB, Bounds.X1, Bounds.Y1, Bounds.X2, Bounds.Y2, WindowId <> 2);
end;

procedure TestOverlappingWindows;
var
  FB: TFramebuffer;
  W: TMenedzherVikon;
  C: TCompositor;
  S: TCompositorStats;
begin
  FBInit(FB, 8, 3);
  try
    W := MenedzherNovyi;
    CompositorInit(C);
    ViknoDodaty(W, 1, 0, 0, 8, 3);
    ViknoDodaty(W, 2, 3, 1, 6, 2);
    PaintWhole := False;
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('overlap_compose_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('overlap_row_0', RowPattern(FB, 0) = '########', RowPattern(FB, 0));
    { X2 is exclusive, so [3,6) covers exactly three pixels. }
    Run('overlap_row_1', RowPattern(FB, 1) = '###...##', RowPattern(FB, 1));
    Run('overlap_row_2', RowPattern(FB, 2) = '########', RowPattern(FB, 2));
    Run('overlap_clip_restored', FB.clipWhole, 'framebuffer clip was not restored');
  finally
    FBDone(FB);
  end;
end;

procedure TestDamageClipDoesNotEscape;
var
  FB: TFramebuffer;
  W: TMenedzherVikon;
  C: TCompositor;
  S: TCompositorStats;
begin
  FBInit(FB, 6, 2);
  try
    W := MenedzherNovyi;
    CompositorInit(C);
    ViknoDodaty(W, 1, 0, 0, 6, 2);
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    FBClear(FB);
    ViknoInvaliduvaty(W, 1, RehionPriamokutnyk(2, 0, 4, 1));
    PaintWhole := True;
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    PaintWhole := False;
    Run('partial_damage_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('partial_damage_row_0', RowPattern(FB, 0) = '..##..', RowPattern(FB, 0));
    Run('partial_damage_row_1', RowPattern(FB, 1) = '......', RowPattern(FB, 1));
    Run('partial_damage_clip_restored', FB.clipWhole, 'framebuffer clip was not restored');
  finally
    FBDone(FB);
  end;
end;

procedure TestOccludedDamageIsRetained;
var
  FB: TFramebuffer;
  W: TMenedzherVikon;
  C: TCompositor;
  S: TCompositorStats;
begin
  FBInit(FB, 6, 2);
  try
    W := MenedzherNovyi;
    CompositorInit(C);
    ViknoDodaty(W, 1, 0, 0, 6, 2);
    ViknoDodaty(W, 2, 0, 0, 6, 2);
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('occluded_initial_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('occluded_bottom_damage_retained',
      not RehionPorozhniiE(ViknoBrudne(W, 1)), 'hidden lower damage was discarded');
    ViknoVstanovytyVydymist(W, 2, False);
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('occluded_reveal_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('occluded_reveal_paints_bottom',
      (RowPattern(FB, 0) = '######') and (RowPattern(FB, 1) = '######'),
      RowPattern(FB, 0) + '/' + RowPattern(FB, 1));
  finally
    FBDone(FB);
  end;
end;

procedure TestDesktopDamageRedrawsLayers;
var
  FB: TFramebuffer;
  W: TMenedzherVikon;
  C: TCompositor;
  S: TCompositorStats;
begin
  FBInit(FB, 6, 1);
  try
    W := MenedzherNovyi;
    CompositorInit(C);
    ViknoDodaty(W, 1, 0, 0, 4, 1);
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    FBClear(FB);
    CompositorInvalidateDesktop(C, RehionPriamokutnyk(1, 0, 3, 1));
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('desktop_damage_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('desktop_background_then_window',
      RowPattern(FB, 0) = '.##...', RowPattern(FB, 0));
  finally
    FBDone(FB);
  end;
end;

procedure TestRemovedWindowClearsDesktop;
var
  FB: TFramebuffer;
  W: TMenedzherVikon;
  C: TCompositor;
  S: TCompositorStats;
begin
  FBInit(FB, 6, 1);
  try
    W := MenedzherNovyi;
    CompositorInit(C);
    ViknoDodaty(W, 9, 2, 0, 5, 1);
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    CompositorInvalidateDesktop(C, RehionPriamokutnyk(2, 0, 5, 1));
    ViknoZniaty(W, 9);
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('removed_window_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('removed_window_old_pixels_cleared',
      RowPattern(FB, 0) = '......', RowPattern(FB, 0));
  finally
    FBDone(FB);
  end;
end;

procedure TestPainterFailureRequeuesDamage;
var
  FB: TFramebuffer;
  W: TMenedzherVikon;
  C: TCompositor;
  S: TCompositorStats;
begin
  FBInit(FB, 4, 1);
  try
    W := MenedzherNovyi;
    CompositorInit(C);
    ViknoDodaty(W, 1, 0, 0, 4, 1);
    FailNextPaint := True;
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('painter_failure_reported', S.Code = cePainterFailed,
      CompositorErrorName(S.Code));
    Run('painter_failure_damage_retained',
      not RehionPorozhniiE(ViknoBrudne(W, 1)), 'damage was lost after exception');
    Run('painter_failure_clip_restored', FB.clipWhole,
      'clip was not restored after exception');
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('painter_failure_retry_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('painter_failure_retry_pixels', RowPattern(FB, 0) = '####',
      RowPattern(FB, 0));
  finally
    FailNextPaint := False;
    FBDone(FB);
  end;
end;

procedure TestOffscreenWindowClipped;
var
  FB: TFramebuffer;
  W: TMenedzherVikon;
  C: TCompositor;
  S: TCompositorStats;
begin
  FBInit(FB, 4, 2);
  try
    W := MenedzherNovyi;
    CompositorInit(C);
    ViknoDodaty(W, 1, -2, -1, 3, 2);
    S := CompositorCompose(C, W, FB, @PaintWindow, nil);
    Run('offscreen_window_status', S.Code = ceNone, CompositorErrorName(S.Code));
    Run('offscreen_window_row_0', RowPattern(FB, 0) = '###.',
      RowPattern(FB, 0));
    Run('offscreen_window_row_1', RowPattern(FB, 1) = '###.',
      RowPattern(FB, 1));
  finally
    FBDone(FB);
  end;
end;

begin
  TestOverlappingWindows;
  TestDamageClipDoesNotEscape;
  TestOccludedDamageIsRetained;
  TestDesktopDamageRedrawsLayers;
  TestRemovedWindowClearsDesktop;
  TestPainterFailureRequeuesDamage;
  TestOffscreenWindowClipped;
  WriteLn;
  WriteLn(TotalTests - FailedTests, '/', TotalTests, ' passed');
  if FailedTests <> 0 then
    Halt(1);
end.
