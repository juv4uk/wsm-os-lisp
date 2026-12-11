unit uviewdrag;

{ Зв'язує pointer capture View tree із drag/damage API вікон.
  Handle реєструється явно: звичайні views не перетягують вікно.
  Drag координати — screen-space pointer pixels, frame — напіввідкритий.
  Cancel повертає вікно до початкової рамки й лишає damage для redraw. }

{$mode objfpc}{$H+}

interface

uses
  uregion, uwindows, uviewtree;

type
  TViewDragHandle = record
    ViewId: TViewId;
    WindowId: LongInt;
  end;

  TViewDragHandleArray = array of TViewDragHandle;

  TViewDragController = record
    Handles: TViewDragHandleArray;
    Active: Boolean;
    ActiveView: TViewId;
    ActiveWindow: LongInt;
    StartPointerX, StartPointerY: LongInt;
    StartFrame: TRect;
  end;

procedure ViewDragInit(var Drag: TViewDragController);
function ViewDragRegisterHandle(var Drag: TViewDragController;
  const Tree: TViewTree; ViewId: TViewId): Boolean;
function ViewDragUnregisterHandle(var Drag: TViewDragController;
  ViewId: TViewId): Boolean;
function ViewDragIsActive(const Drag: TViewDragController): Boolean;
function ViewDispatchWithWindowDrag(var Drag: TViewDragController;
  var Tree: TViewTree; var Windows: TMenedzherVikon;
  const Event: TViewEvent; Handler: TViewEventHandler): TViewRoute;

implementation

uses
  SysUtils;

procedure ViewDragInit(var Drag: TViewDragController);
begin
  Initialize(Drag);
  Drag.Handles := nil;
  Drag.Active := False;
  Drag.ActiveView := -1;
  Drag.ActiveWindow := -1;
end;

function HandleIndex(const Drag: TViewDragController;
  ViewId: TViewId): LongInt;
var
  I: LongInt;
begin
  for I := 0 to High(Drag.Handles) do
    if Drag.Handles[I].ViewId = ViewId then
      Exit(I);
  Result := -1;
end;

function ViewDragRegisterHandle(var Drag: TViewDragController;
  const Tree: TViewTree; ViewId: TViewId): Boolean;
var
  I, N: LongInt;
  H: TViewDragHandle;
begin
  if not ViewExists(Tree, ViewId) or (HandleIndex(Drag, ViewId) >= 0) then
    Exit(False);
  for I := 0 to High(Tree.Nodes) do
    if Tree.Nodes[I].Id = ViewId then
    begin
      H.ViewId := ViewId;
      H.WindowId := Tree.Nodes[I].WindowId;
      N := Length(Drag.Handles);
      SetLength(Drag.Handles, N + 1);
      Drag.Handles[N] := H;
      Exit(True);
    end;
  Result := False;
end;

function ViewDragUnregisterHandle(var Drag: TViewDragController;
  ViewId: TViewId): Boolean;
var
  I, J: LongInt;
begin
  I := HandleIndex(Drag, ViewId);
  if I < 0 then Exit(False);
  if Drag.Active and (Drag.ActiveView = ViewId) then
    Exit(False);
  for J := I to High(Drag.Handles) - 1 do
    Drag.Handles[J] := Drag.Handles[J + 1];
  SetLength(Drag.Handles, Length(Drag.Handles) - 1);
  Result := True;
end;

function ViewDragIsActive(const Drag: TViewDragController): Boolean;
begin
  Result := Drag.Active;
end;

function DragFrameAt(const Drag: TViewDragController; X, Y: LongInt;
  out Frame: TRect): Boolean;
var
  DX, DY: Int64;
  V: array[0..3] of Int64;
  I: LongInt;
begin
  DX := Int64(X) - Int64(Drag.StartPointerX);
  DY := Int64(Y) - Int64(Drag.StartPointerY);
  V[0] := Int64(Drag.StartFrame.X1) + DX;
  V[1] := Int64(Drag.StartFrame.Y1) + DY;
  V[2] := Int64(Drag.StartFrame.X2) + DX;
  V[3] := Int64(Drag.StartFrame.Y2) + DY;
  for I := 0 to 3 do
    if (V[I] < Low(LongInt)) or (V[I] > High(LongInt)) then
      Exit(False);
  Frame.X1 := LongInt(V[0]);
  Frame.Y1 := LongInt(V[1]);
  Frame.X2 := LongInt(V[2]);
  Frame.Y2 := LongInt(V[3]);
  Result := True;
end;

procedure ClearActive(var Drag: TViewDragController; var Tree: TViewTree);
begin
  if Tree.CapturedView = Drag.ActiveView then
    Tree.CapturedView := -1;
  Drag.Active := False;
  Drag.ActiveView := -1;
  Drag.ActiveWindow := -1;
  Drag.StartPointerX := 0;
  Drag.StartPointerY := 0;
  FillChar(Drag.StartFrame, SizeOf(Drag.StartFrame), 0);
end;

function FinishActive(var Drag: TViewDragController;
  var Tree: TViewTree; var Windows: TMenedzherVikon;
  RestoreStart: Boolean): Boolean;
var
  I: LongInt;
begin
  if not Drag.Active then Exit(False);
  if not ViknoMaie(Windows, Drag.ActiveWindow) then
  begin
    ClearActive(Drag, Tree);
    Exit(False);
  end;

  if RestoreStart then
    ViknoPereTiahnutyDo(Windows, Drag.ActiveWindow,
      Drag.StartFrame.X1, Drag.StartFrame.Y1,
      Drag.StartFrame.X2, Drag.StartFrame.Y2);

  I := ViknoIndex(Windows, Drag.ActiveWindow);
  if (I >= 0) and (Windows.Vikna[I].Stan = svPereTiahuvannia) then
    Result := ViknoZakinchytyPereTiahuvannia(Windows, Drag.ActiveWindow)
  else
    Result := False;

  ClearActive(Drag, Tree);
end;

function StartAtHit(var Drag: TViewDragController; var Tree: TViewTree;
  var Windows: TMenedzherVikon; const Route: TViewRoute;
  const Event: TViewEvent): Boolean;
var
  I, H: LongInt;
  ViewId, WindowId: LongInt;
  Frame: TRect;
  Visible: Boolean;
begin
  Result := False;
  { BubblePath is target -> root, so the first registered view is the
    deepest explicitly registered drag handle under the pointer. }
  for I := 0 to High(Route.BubblePath) do
  begin
    ViewId := Route.BubblePath[I];
    H := HandleIndex(Drag, ViewId);
    if H < 0 then Continue;
    WindowId := Drag.Handles[H].WindowId;

    if not ViknoMaie(Windows, WindowId) then Exit(False);
    if not ViknoVydyme(Windows, WindowId, Visible) then Exit(False);
    if not Visible then Exit(False);
    if not ViknoRamka(Windows, WindowId, Frame) then Exit(False);
    if not ViknoPochatyPereTiahuvannia(Windows, WindowId) then Exit(False);

    Drag.Active := True;
    Drag.ActiveView := ViewId;
    Drag.ActiveWindow := WindowId;
    Drag.StartPointerX := Event.X;
    Drag.StartPointerY := Event.Y;
    Drag.StartFrame := Frame;
    Tree.CapturedView := ViewId;
    Exit(True);
  end;
end;

function ViewDispatchWithWindowDrag(var Drag: TViewDragController;
  var Tree: TViewTree; var Windows: TMenedzherVikon;
  const Event: TViewEvent; Handler: TViewEventHandler): TViewRoute;
var
  NewFrame: TRect;
  Visible: Boolean;
begin
  { If a registered handle/window disappears while captured, terminate safely. }
  if Drag.Active then
  begin
    if not ViewExists(Tree, Drag.ActiveView) or
       not ViknoMaie(Windows, Drag.ActiveWindow) then
      FinishActive(Drag, Tree, Windows, False)
    else if not ViknoVydyme(Windows, Drag.ActiveWindow, Visible) then
      FinishActive(Drag, Tree, Windows, False)
    else if not Visible then
      FinishActive(Drag, Tree, Windows, False);
  end;

  { Apply movement before dispatch: pointer capture keeps the title-bar view
    as the target even when the pointer leaves its old screen rectangle. }
  if Drag.Active and (Event.Kind = vePointerMove) then
    if DragFrameAt(Drag, Event.X, Event.Y, NewFrame) then
      ViknoPereTiahnutyDo(Windows, Drag.ActiveWindow,
        NewFrame.X1, NewFrame.Y1, NewFrame.X2, NewFrame.Y2);

  Result := ViewDispatch(Tree, Windows, Event, Handler);

  if Event.Kind = vePointerDown then
    StartAtHit(Drag, Tree, Windows, Result, Event);

  if Drag.Active and (Event.Kind = vePointerUp) then
    FinishActive(Drag, Tree, Windows, False)
  else if Drag.Active and (Event.Kind = vePointerCancel) then
    FinishActive(Drag, Tree, Windows, True);

  Result.CapturedView := Tree.CapturedView;
end;

end.
