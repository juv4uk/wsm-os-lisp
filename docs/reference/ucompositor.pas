unit ucompositor;

{ Headless compositor для Lisp-машини.
  Склеює desktop damage, per-window damage, видиму область Z-order та
  обмежене малювання у вже наявному 1-bit framebuffer.

  Межі:
  * не знає про SENS-значення, Lisp objects або фізичні адреси;
  * не залежить від LCL/Lazarus чи UEFI;
  * painter отримує тільки WindowId та bounded rectangle;
  * framebuffer clip виставляється compositor-ом і завжди відновлюється;
  * прихована/позаекранна частина window damage не втрачається.
}
{$mode objfpc}{$H+}

interface

uses
  uregion, uframebuffer, uwindows;

type
  TCompositorError = (
    ceNone,
    ceInvalidFramebuffer,
    ceMissingWindowPainter,
    ceRegionOverflow,
    cePainterFailed,
    ceWindowStateChanged
  );

  TWindowPaintProc = procedure(var FB: TFramebuffer; WindowId: LongInt;
    const Bounds: TRect);
  TBackgroundPaintProc = procedure(var FB: TFramebuffer;
    const Bounds: TRect);

  TCompositor = record
    DesktopDamage: TRehion;
  end;

  TCompositorStats = record
    Code: TCompositorError;
    RowsPainted: LongInt;
    WindowsPainted: LongInt;
    DeferredArea: Int64;
    FailedWindowId: LongInt;
  end;

procedure CompositorInit(var C: TCompositor);
procedure CompositorInvalidateDesktop(var C: TCompositor;
  const Damage: TRehion);
function CompositorCompose(var C: TCompositor;
  var Windows: TMenedzherVikon; var FB: TFramebuffer;
  WindowPainter: TWindowPaintProc;
  BackgroundPainter: TBackgroundPaintProc): TCompositorStats;
function CompositorErrorName(Code: TCompositorError): string;

implementation

uses
  SysUtils;

function EmptyStats: TCompositorStats;
begin
  Result.Code := ceNone;
  Result.RowsPainted := 0;
  Result.WindowsPainted := 0;
  Result.DeferredArea := 0;
  Result.FailedWindowId := -1;
end;

function CompositorErrorName(Code: TCompositorError): string;
begin
  case Code of
    ceNone: Result := 'ok';
    ceInvalidFramebuffer: Result := 'invalid-framebuffer';
    ceMissingWindowPainter: Result := 'missing-window-painter';
    ceRegionOverflow: Result := 'region-overflow';
    cePainterFailed: Result := 'painter-failed';
    ceWindowStateChanged: Result := 'window-state-changed';
  else
    Result := 'unknown';
  end;
end;

procedure CompositorInit(var C: TCompositor);
begin
  C.DesktopDamage := RehionPorozhnii;
end;

procedure CompositorInvalidateDesktop(var C: TCompositor;
  const Damage: TRehion);
begin
  C.DesktopDamage := RehionObiednannia(C.DesktopDamage, Damage);
end;

{ Paint one row at a time. TFramebuffer uses a bounded static clip structure;
  one-row clips let the compositor consume arbitrarily tall TRehion values
  without truncating them to MAX_BANDS. A row is rejected if it has more than
  MAX_SPANS disjoint intervals. }
function PaintRegionRows(var FB: TFramebuffer; const Area: TRehion;
  IsDesktop: Boolean; WindowId: LongInt;
  WindowPainter: TWindowPaintProc;
  BackgroundPainter: TBackgroundPaintProc;
  var Stats: TCompositorStats): Boolean;
var
  Bounds, RowBounds: TRect;
  Intervals: TIntervalArray;
  Clip: TRegion;
  Y, K, X1, X2, MinX, MaxX: LongInt;
begin
  Result := False;
  if RehionPorozhniiE(Area) then
    Exit(True);
  if not RehionRamka(Area, Bounds) then
    Exit(True);

  if Bounds.Y1 < 0 then
    Bounds.Y1 := 0;
  if Bounds.Y2 > FB.height then
    Bounds.Y2 := FB.height;
  if Bounds.X1 < 0 then
    Bounds.X1 := 0;
  if Bounds.X2 > FB.width then
    Bounds.X2 := FB.width;
  if (Bounds.X1 >= Bounds.X2) or (Bounds.Y1 >= Bounds.Y2) then
    Exit(True);

  for Y := Bounds.Y1 to Bounds.Y2 - 1 do
  begin
    Intervals := RehionRiadok(Area, Y);
    if Length(Intervals) = 0 then
      Continue;

    RegionInit(Clip);
    MinX := FB.width;
    MaxX := 0;
    for K := 0 to High(Intervals) do
    begin
      X1 := Intervals[K].X1;
      X2 := Intervals[K].X2;
      if X1 < 0 then X1 := 0;
      if X2 > FB.width then X2 := FB.width;
      if X1 >= X2 then
        Continue;
      if not RegionAddSpan(Clip, Y, X1, X2) then
      begin
        Stats.Code := ceRegionOverflow;
        Exit(False);
      end;
      if X1 < MinX then MinX := X1;
      if X2 > MaxX then MaxX := X2;
    end;

    if Clip.count = 0 then
      Continue;

    RowBounds.X1 := MinX;
    RowBounds.Y1 := Y;
    RowBounds.X2 := MaxX;
    RowBounds.Y2 := Y + 1;

    FBSetClip(FB, Clip);
    try
      try
        if IsDesktop then
        begin
          if Assigned(BackgroundPainter) then
            BackgroundPainter(FB, RowBounds)
          else
            { Default desktop is zero-filled. The active row clip prevents
              the bounding rectangle from touching gaps between spans. }
            FBFillRect(FB, RowBounds.X1, RowBounds.Y1,
              RowBounds.X2, RowBounds.Y2, False);
        end
        else
          WindowPainter(FB, WindowId, RowBounds);
      except
        on E: Exception do
        begin
          Stats.Code := cePainterFailed;
          Exit(False);
        end;
      end;
    finally
      FBSetClipWhole(FB);
    end;
    Inc(Stats.RowsPainted);
  end;

  Result := True;
end;

function CompositorCompose(var C: TCompositor;
  var Windows: TMenedzherVikon; var FB: TFramebuffer;
  WindowPainter: TWindowPaintProc;
  BackgroundPainter: TBackgroundPaintProc): TCompositorStats;
var
  Screen, DesktopBefore, DesktopVisible, DesktopRemaining: TRehion;
  WindowIds: TIdMasyv;
  I, Id: LongInt;
  OwnDamage, Visible, OwnVisible, DesktopForWindow, PaintArea,
    Remaining: TRehion;
begin
  Result := EmptyStats;

  if (FB.data = nil) or (FB.width <= 0) or (FB.height <= 0) or
     (FB.rowBytes < RowBytesFor(FB.width)) then
  begin
    Result.Code := ceInvalidFramebuffer;
    Exit;
  end;
  if not Assigned(WindowPainter) then
  begin
    Result.Code := ceMissingWindowPainter;
    Exit;
  end;

  Screen := RehionPriamokutnyk(0, 0, FB.width, FB.height);
  DesktopBefore := C.DesktopDamage;
  DesktopVisible := RehionPeretyn(DesktopBefore, Screen);
  DesktopRemaining := RehionRiznytsia(DesktopBefore, Screen);

  { Clear or paint damaged desktop first. Window layers are then composed
    bottom-to-top over the same desktop damage. }
  if not PaintRegionRows(FB, DesktopVisible, True, -1,
    WindowPainter, BackgroundPainter, Result) then
  begin
    FBSetClipWhole(FB);
    Exit;
  end;

  WindowIds := ViknoPoradok(Windows);
  for I := 0 to High(WindowIds) do
  begin
    Id := WindowIds[I];
    OwnDamage := ViknoZabratyBrudne(Windows, Id);
    Visible := RehionPeretyn(VydymaOblast(Windows, Id), Screen);
    OwnVisible := RehionPeretyn(OwnDamage, Visible);
    DesktopForWindow := RehionPeretyn(DesktopVisible, Visible);
    PaintArea := RehionObiednannia(OwnVisible, DesktopForWindow);
    Remaining := RehionRiznytsia(OwnDamage, Visible);

    if not PaintRegionRows(FB, PaintArea, False, Id,
      WindowPainter, BackgroundPainter, Result) then
    begin
      { Requeue the complete original damage. Earlier successfully painted
        windows are safe: DesktopBefore remains pending and will repaint all
        visible layers on the next call. }
      if not RehionPorozhniiE(OwnDamage) then
        ViknoInvaliduvaty(Windows, Id, OwnDamage);
      Result.FailedWindowId := Id;
      FBSetClipWhole(FB);
      Exit;
    end;

    if not RehionPorozhniiE(PaintArea) then
      Inc(Result.WindowsPainted);

    if not RehionPorozhniiE(Remaining) then
    begin
      if not ViknoInvaliduvaty(Windows, Id, Remaining) then
      begin
        if not RehionPorozhniiE(OwnDamage) then
          ViknoInvaliduvaty(Windows, Id, OwnDamage);
        Result.Code := ceWindowStateChanged;
        Result.FailedWindowId := Id;
        FBSetClipWhole(FB);
        Exit;
      end;
      Result.DeferredArea := Result.DeferredArea + RehionPloshcha(Remaining);
    end;
  end;

  { Keep desktop damage outside the current framebuffer: a later mode change
    may expose it. Visible desktop damage is retired only after all layers
    have painted successfully. }
  C.DesktopDamage := DesktopRemaining;
  Result.DeferredArea := Result.DeferredArea + RehionPloshcha(DesktopRemaining);
  FBSetClipWhole(FB);
  Result.Code := ceNone;
end;

end.
