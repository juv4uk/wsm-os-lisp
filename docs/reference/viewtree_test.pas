program viewtree_test;

{$mode objfpc}{$H+}

uses
  SysUtils, uregion, uwindows, uviewtree;

var
  TotalTests: LongInt = 0;
  FailedTests: LongInt = 0;
  Seen: array of string;
  StopAtView: LongInt = -1;
  CaptureAtView: LongInt = -1;
  PreventFocusAt: LongInt = -1;
  FocusAtView: LongInt = -1;
  RecordFocusEvents: Boolean = False;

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

procedure Handler(var Tree: TViewTree; const Event: TViewEvent;
  ViewId: TViewId; out Response: TViewEventResponse);
var
  N: LongInt;
begin
  FillChar(Response, SizeOf(Response), 0);
  if Event.Kind in [veFocusIn, veFocusOut] then
  begin
    if not RecordFocusEvents then Exit;
    N := Length(Seen);
    SetLength(Seen, N + 1);
    if Event.Kind = veFocusIn then
      Seen[N] := 'in:' + IntToStr(ViewId)
    else
      Seen[N] := 'out:' + IntToStr(ViewId);
  end
  else
  begin
    N := Length(Seen);
    SetLength(Seen, N + 1);
    Seen[N] := IntToStr(ViewId);
  end;
  Response.StopPropagation :=
    (Event.Kind = vePointerDown) and (ViewId = StopAtView);
  Response.CapturePointer :=
    (Event.Kind = vePointerDown) and (ViewId = CaptureAtView);
  Response.RequestFocus :=
    (Event.Kind = vePointerDown) and (ViewId = FocusAtView);
  Response.PreventFocus :=
    (Event.Kind = vePointerDown) and (ViewId = PreventFocusAt);
end;

function Rect(X1, Y1, X2, Y2: LongInt): TRect;
begin
  Result.X1 := X1; Result.Y1 := Y1;
  Result.X2 := X2; Result.Y2 := Y2;
end;

function Event(Kind: TViewEventKind; X, Y: LongInt): TViewEvent;
begin
  Result.Kind := Kind;
  Result.X := X; Result.Y := Y;
  Result.KeyCode := 0;
  Result.Shift := False; Result.Control := False; Result.Alt := False;
end;

function PathIs(const A: TViewIdArray; const Expected: array of LongInt): Boolean;
var
  I: LongInt;
begin
  if Length(A) <> Length(Expected) then Exit(False);
  for I := 0 to High(A) do
    if A[I] <> Expected[I] then Exit(False);
  Result := True;
end;

function SeenIs(const Expected: array of string): Boolean;
var
  I: LongInt;
begin
  if Length(Seen) <> Length(Expected) then Exit(False);
  for I := 0 to High(Seen) do
    if Seen[I] <> Expected[I] then Exit(False);
  Result := True;
end;

procedure ClearSeen;
begin
  SetLength(Seen, 0);
end;

procedure TestNestedClipAndDeepestHit;
var
  W: TMenedzherVikon;
  T: TViewTree;
begin
  W := MenedzherNovyi;
  ViknoDodaty(W, 1, 10, 20, 50, 60);
  T := ViewTreeNew;
  Check('root-added', ViewAddRoot(T, W, 1, 1, Rect(0, 0, 30, 30), True, True, False));
  Check('child-added', ViewAddChild(T, 1, 2, Rect(5, 5, 25, 25), True, True, True));
  Check('grandchild-added', ViewAddChild(T, 2, 3, Rect(10, 10, 28, 28), True, True, True));
  Check('deepest-hit', ViewHitTest(T, W, 27, 37) = 3);
  Check('child-hit-outside-grandchild', ViewHitTest(T, W, 18, 28) = 2);
  Check('outside-root-is-empty', ViewHitTest(T, W, 42, 48) = -1);
end;

procedure TestWindowAndSiblingZOrder;
var
  W: TMenedzherVikon;
  T: TViewTree;
begin
  W := MenedzherNovyi;
  ViknoDodaty(W, 1, 0, 0, 12, 8);
  ViknoDodaty(W, 2, 4, 0, 10, 8);
  T := ViewTreeNew;
  ViewAddRoot(T, W, 10, 1, Rect(0, 0, 12, 8), True, True, False);
  ViewAddRoot(T, W, 20, 2, Rect(0, 0, 6, 8), True, True, False);
  ViewAddChild(T, 10, 11, Rect(0, 0, 6, 8), True, True, False);
  ViewAddChild(T, 10, 12, Rect(2, 0, 9, 8), True, True, False);
  Check('top-window-occludes-lower-view', ViewHitTest(T, W, 5, 2) = 20);
  Check('lower-sibling-hit', ViewHitTest(T, W, 1, 2) = 11);
  Check('later-sibling-is-topmost', ViewHitTest(T, W, 3, 2) = 12);
end;

procedure TestBubblingStopAndFocus;
var
  W: TMenedzherVikon;
  T: TViewTree;
  R: TViewRoute;
begin
  W := MenedzherNovyi;
  ViknoDodaty(W, 1, 0, 0, 20, 20);
  T := ViewTreeNew;
  ViewAddRoot(T, W, 1, 1, Rect(0, 0, 20, 20), True, True, False);
  ViewAddChild(T, 1, 2, Rect(2, 2, 18, 18), True, True, False);
  ViewAddChild(T, 2, 3, Rect(2, 2, 10, 10), True, True, True);
  StopAtView := 2;
  ClearSeen;
  R := ViewDispatch(T, W, Event(vePointerDown, 5, 5), @Handler);
  Check('bubble-path-child-parent-root', PathIs(R.BubblePath, [3, 2, 1]));
  Check('stop-propagation', R.Stopped and SeenIs(['3', '2']));
  Check('pointerdown-focuses-deepest-focusable', T.FocusedView = 3);
  StopAtView := -1;
  ClearSeen;
  R := ViewDispatch(T, W, Event(veKeyDown, 0, 0), @Handler);
  Check('keyboard-target-is-focused-view', (R.TargetView = 3) and PathIs(R.BubblePath, [3, 2, 1]));
  Check('keyboard-bubbles', SeenIs(['3', '2', '1']));
end;

procedure TestCaptureAndCancel;
var
  W: TMenedzherVikon;
  T: TViewTree;
  R: TViewRoute;
begin
  W := MenedzherNovyi;
  ViknoDodaty(W, 1, 0, 0, 30, 20);
  T := ViewTreeNew;
  ViewAddRoot(T, W, 1, 1, Rect(0, 0, 30, 20), True, True, False);
  ViewAddChild(T, 1, 2, Rect(2, 2, 8, 8), True, True, False);
  ViewAddChild(T, 1, 3, Rect(12, 2, 20, 8), True, True, False);
  CaptureAtView := 2;
  R := ViewDispatch(T, W, Event(vePointerDown, 4, 4), @Handler);
  Check('pointerdown-captures', (R.TargetView = 2) and (T.CapturedView = 2));
  CaptureAtView := -1;
  R := ViewDispatch(T, W, Event(vePointerMove, 15, 4), @Handler);
  Check('capture-routes-outside-hit', (R.HitView = 3) and (R.TargetView = 2));
  R := ViewDispatch(T, W, Event(vePointerCancel, 28, 18), @Handler);
  Check('cancel-routed-to-capture', R.TargetView = 2);
  Check('cancel-releases-capture', T.CapturedView = -1);
end;

procedure TestFocusNotifications;
var
  W: TMenedzherVikon;
  T: TViewTree;
  R: TViewRoute;
begin
  W := MenedzherNovyi;
  ViknoDodaty(W, 1, 0, 0, 20, 10);
  T := ViewTreeNew;
  ViewAddRoot(T, W, 1, 1, Rect(0, 0, 20, 10), True, True, False);
  ViewAddChild(T, 1, 2, Rect(0, 0, 8, 10), True, True, True);
  ViewAddChild(T, 1, 3, Rect(10, 0, 18, 10), True, True, True);
  RecordFocusEvents := True;
  ClearSeen;
  ViewDispatch(T, W, Event(vePointerDown, 2, 2), @Handler);
  ViewDispatch(T, W, Event(vePointerDown, 12, 2), @Handler);
  Check('focus-moved-to-second-control', T.FocusedView = 3);
  Check('focus-out-and-in-bubble', SeenIs([
    '2','1','in:2','in:1',
    '3','1','out:2','out:1','in:3','in:1'
  ]));
end;

procedure TestDisabledAncestorAndHiddenWindow;
var
  W: TMenedzherVikon;
  T: TViewTree;
  R: TViewRoute;
begin
  W := MenedzherNovyi;
  ViknoDodaty(W, 1, 0, 0, 20, 20);
  T := ViewTreeNew;
  ViewAddRoot(T, W, 1, 1, Rect(0, 0, 20, 20), True, True, False);
  ViewAddChild(T, 1, 2, Rect(1, 1, 19, 19), True, True, True);
  Check('direct-focus-requires-active-window', ViewSetFocus(T, W, 2));
  Check('focus-set-to-child', T.FocusedView = 2);
  ViewSetEnabled(T, 1, False);
  Check('disabled-ancestor-blocks-child-hit', ViewHitTest(T, W, 5, 5) = -1);
  R := ViewDispatch(T, W, Event(veKeyDown, 0, 0), @Handler);
  Check('disabled-ancestor-clears-key-focus', (R.TargetView = -1) and (T.FocusedView = -1));
  ViewSetEnabled(T, 1, True);
  Check('focus-restored', ViewSetFocus(T, W, 2));
  ViknoVstanovytyVydymist(W, 1, False);
  R := ViewDispatch(T, W, Event(veKeyDown, 0, 0), @Handler);
  Check('hidden-window-clears-key-focus', (R.TargetView = -1) and (T.FocusedView = -1));
  Check('hidden-window-is-not-hit', ViewHitTest(T, W, 5, 5) = -1);
end;

procedure TestHiddenAndRemovedSubtree;
var
  W: TMenedzherVikon;
  T: TViewTree;
begin
  W := MenedzherNovyi;
  ViknoDodaty(W, 1, 0, 0, 20, 20);
  T := ViewTreeNew;
  ViewAddRoot(T, W, 1, 1, Rect(0, 0, 20, 20), True, True, False);
  ViewAddChild(T, 1, 2, Rect(1, 1, 19, 19), True, True, True);
  T.FocusedView := 2;
  T.CapturedView := 2;
  ViewSetVisible(T, 1, False);
  Check('hidden-parent-clears-focus-and-capture',
    (T.FocusedView = -1) and (T.CapturedView = -1));
  ViewSetVisible(T, 1, True);
  T.FocusedView := 2; T.CapturedView := 2;
  Check('remove-parent-removes-descendants', ViewRemove(T, 1) and (ViewCount(T) = 0));
  Check('removed-subtree-clears-transient-state',
    (T.FocusedView = -1) and (T.CapturedView = -1));
end;

begin
  TestNestedClipAndDeepestHit;
  TestWindowAndSiblingZOrder;
  TestBubblingStopAndFocus;
  TestCaptureAndCancel;
  TestFocusNotifications;
  TestDisabledAncestorAndHiddenWindow;
  TestHiddenAndRemovedSubtree;
  WriteLn;
  WriteLn(TotalTests - FailedTests, '/', TotalTests, ' passed');
  if FailedTests <> 0 then Halt(1);
end.
