program viewdrag_test;

{$mode objfpc}{$H+}

uses
  SysUtils, uregion, uframebuffer, uwindows, uviewtree, uviewdrag, ucompositor;

var
  TotalTests: LongInt = 0;
  FailedTests: LongInt = 0;

procedure Check(const Name: string; Value: Boolean);
begin
  Inc(TotalTests);
  if Value then WriteLn('PASS ', Name)
  else
  begin
    Inc(FailedTests);
    WriteLn('FAIL ', Name);
  end;
end;

function Rect(X1, Y1, X2, Y2: LongInt): TRect;
begin
  Result.X1 := X1; Result.Y1 := Y1;
  Result.X2 := X2; Result.Y2 := Y2;
end;

function MakeEvent(Kind: TViewEventKind; X, Y: LongInt): TViewEvent;
begin
  Result.Kind := Kind;
  Result.X := X; Result.Y := Y;
  Result.KeyCode := 0;
  Result.Shift := False; Result.Control := False; Result.Alt := False;
end;

procedure NoopHandler(var Tree: TViewTree; const Event: TViewEvent;
  ViewId: TViewId; out Response: TViewEventResponse);
begin
  FillChar(Response, SizeOf(Response), 0);
end;

procedure PaintWindow(var FB: TFramebuffer; WindowId: LongInt;
  const Bounds: TRect);
begin
  FBFillRect(FB, Bounds.X1, Bounds.Y1, Bounds.X2, Bounds.Y2, WindowId = 2);
end;

procedure TestDragMoveComposeAndCancel;
var
  FB: TFramebuffer;
  Windows: TMenedzherVikon;
  Tree: TViewTree;
  Drag: TViewDragController;
  Compositor: TCompositor;
  Route: TViewRoute;
  Stats: TCompositorStats;
  Frame: TRect;
  Dirty: TRehion;
  WindowState: TStanVikna;
begin
  FBInit(FB, 50, 30);
  try
    Windows := MenedzherNovyi;
    ViknoDodaty(Windows, 1, 0, 0, 50, 30);
    ViknoDodaty(Windows, 2, 10, 10, 30, 20);
    Tree := ViewTreeNew;
    ViewAddRoot(Tree, Windows, 10, 2, Rect(0, 0, 20, 10), True, True, False);
    ViewAddChild(Tree, 10, 11, Rect(0, 0, 20, 3), True, True, False);
    ViewAddChild(Tree, 10, 12, Rect(0, 3, 20, 10), True, True, False);
    ViewDragInit(Drag);
    Check('drag-handle-registers', ViewDragRegisterHandle(Drag, Tree, 11));
    Check('duplicate-handle-rejected', not ViewDragRegisterHandle(Drag, Tree, 11));
    CompositorInit(Compositor);
    Stats := CompositorCompose(Compositor, Windows, FB, @PaintWindow, nil);
    Check('initial-compose-succeeds', Stats.Code = ceNone);

    Route := ViewDispatchWithWindowDrag(Drag, Tree, Windows,
      MakeEvent(vePointerDown, 12, 11), @NoopHandler);
    Check('pointerdown-starts-window-drag',
      ViewDragIsActive(Drag) and (Tree.CapturedView = 11));
    Check('window-state-is-dragging',
      (ViknoStan(Windows, 2, WindowState) and (WindowState = svPereTiahuvannia)));

    Route := ViewDispatchWithWindowDrag(Drag, Tree, Windows,
      MakeEvent(vePointerMove, 17, 15), @NoopHandler);
    Check('pointermove-preserves-delta-and-size',
      ViknoRamka(Windows, 2, Frame) and
      (Frame.X1 = 15) and (Frame.Y1 = 14) and
      (Frame.X2 = 35) and (Frame.Y2 = 24));
    Check('capture-remains-on-titlebar-outside-old-frame',
      (Route.TargetView = 11) and (Route.CapturedView = 11));

    Dirty := ViknoBrudne(Windows, 2);
    Check('new-window-frame-is-dirty', RehionPloshcha(Dirty) >= 200);

    Stats := CompositorCompose(Compositor, Windows, FB, @PaintWindow, nil);
    Check('drag-compose-succeeds', Stats.Code = ceNone);
    Check('new-frame-painted', FBGetPixel(FB, 16, 15) = 1);
    Check('old-frame-reveals-background', FBGetPixel(FB, 12, 11) = 0);

    Route := ViewDispatchWithWindowDrag(Drag, Tree, Windows,
      MakeEvent(vePointerUp, 17, 15), @NoopHandler);
    Check('pointerup-finishes-drag',
      (not ViewDragIsActive(Drag)) and
      (Tree.CapturedView = -1) and
      ((ViknoStan(Windows, 2, WindowState) and (WindowState = svNormalnyi))));

    Route := ViewDispatchWithWindowDrag(Drag, Tree, Windows,
      MakeEvent(vePointerDown, 17, 15), @NoopHandler);
    Check('second-drag-starts-on-moved-titlebar', ViewDragIsActive(Drag));
    Route := ViewDispatchWithWindowDrag(Drag, Tree, Windows,
      MakeEvent(vePointerMove, 25, 22), @NoopHandler);
    Check('second-drag-moves-window', ViknoRamka(Windows, 2, Frame) and (Frame.X1 = 23) and (Frame.Y1 = 21));
    Route := ViewDispatchWithWindowDrag(Drag, Tree, Windows,
      MakeEvent(vePointerCancel, 25, 22), @NoopHandler);
    Check('pointercancel-restores-original-frame',
      ViknoRamka(Windows, 2, Frame) and
      (Frame.X1 = 15) and (Frame.Y1 = 14) and
      (Frame.X2 = 35) and (Frame.Y2 = 24));
    Check('pointercancel-finishes-drag',
      (not ViewDragIsActive(Drag)) and
      (ViknoStan(Windows, 2, WindowState) and (WindowState = svNormalnyi)));
    Stats := CompositorCompose(Compositor, Windows, FB, @PaintWindow, nil);
    Check('cancel-compose-succeeds', Stats.Code = ceNone);
    Check('cancel-restores-original-pixels', FBGetPixel(FB, 16, 15) = 1);
  finally
    FBDone(FB);
  end;
end;

begin
  TestDragMoveComposeAndCancel;
  WriteLn;
  WriteLn(TotalTests - FailedTests, '/', TotalTests, ' passed');
  if FailedTests <> 0 then Halt(1);
end.
