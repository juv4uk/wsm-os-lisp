unit uviewtree;

{ Headless View tree та маршрутизація подій для Lisp-машини.
  Координати Bounds локальні до батька; root координати локальні до вікна.
  Порядок додавання siblings задає Z: останній child — найвище.
  Видимість обмежується всіма предками, рамкою вікна та реально видимою
  областю вікна. Події йдуть target -> parent -> root.
  Це механізм GUI; він не визначає жодної SENS/Lisp семантики. }

{$mode objfpc}{$H+}

interface

uses
  uregion, uwindows;

type
  TViewId = LongInt;
  TViewIdArray = array of TViewId;

  TViewNode = record
    Id: TViewId;
    ParentId: TViewId;     { -1 означає root }
    WindowId: LongInt;
    Bounds: TRect;         { локальні напіввідкриті координати }
    Visible: Boolean;
    Enabled: Boolean;
    Focusable: Boolean;
  end;

  TViewNodeArray = array of TViewNode;

  TViewTree = record
    Nodes: TViewNodeArray;
    FocusedView: TViewId;
    CapturedView: TViewId; { одна миша/вказівник у першому host slice }
  end;

  TViewEventKind = (
    vePointerDown, vePointerMove, vePointerUp, vePointerCancel,
    veKeyDown, veKeyUp, veFocusIn, veFocusOut
  );

  TViewEvent = record
    Kind: TViewEventKind;
    X, Y: LongInt;
    KeyCode: LongInt;
    Shift, Control, Alt: Boolean;
  end;

  TViewEventResponse = record
    StopPropagation: Boolean;
    CapturePointer: Boolean;
    ReleasePointer: Boolean;
    RequestFocus: Boolean;
    PreventFocus: Boolean;
  end;

  TViewEventHandler = procedure(var Tree: TViewTree;
    const Event: TViewEvent; ViewId: TViewId;
    out Response: TViewEventResponse);

  TViewRoute = record
    HitView: TViewId;       { геометрична ціль під pointer }
    TargetView: TViewId;    { фактична ціль після capture/focus }
    FocusBefore: TViewId;
    FocusAfter: TViewId;
    CapturedView: TViewId;
    Stopped: Boolean;
    BubblePath: TViewIdArray;
  end;

function ViewTreeNew: TViewTree;
function ViewAddRoot(var Tree: TViewTree; const Windows: TMenedzherVikon;
  Id, WindowId: LongInt; const Bounds: TRect;
  Visible, Enabled, Focusable: Boolean): Boolean;
function ViewAddChild(var Tree: TViewTree; ParentId, Id: TViewId;
  const Bounds: TRect; Visible, Enabled, Focusable: Boolean): Boolean;
function ViewRemove(var Tree: TViewTree; Id: TViewId): Boolean;
function ViewSetVisible(var Tree: TViewTree; Id: TViewId;
  Value: Boolean): Boolean;
function ViewSetEnabled(var Tree: TViewTree; Id: TViewId;
  Value: Boolean): Boolean;
function ViewSetFocusable(var Tree: TViewTree; Id: TViewId;
  Value: Boolean): Boolean;
function ViewSetFocus(var Tree: TViewTree; const Windows: TMenedzherVikon;
  Id: TViewId): Boolean;
function ViewHitTest(const Tree: TViewTree; const Windows: TMenedzherVikon;
  X, Y: LongInt): TViewId;
function ViewDispatch(var Tree: TViewTree; const Windows: TMenedzherVikon;
  const Event: TViewEvent; Handler: TViewEventHandler): TViewRoute;
function ViewExists(const Tree: TViewTree; Id: TViewId): Boolean;
function ViewCount(const Tree: TViewTree): LongInt;
function ViewParent(const Tree: TViewTree; Id: TViewId): TViewId;

implementation

uses
  SysUtils;

function ViewIndex(const Tree: TViewTree; Id: TViewId): LongInt;
var
  I: LongInt;
begin
  for I := 0 to High(Tree.Nodes) do
    if Tree.Nodes[I].Id = Id then
      Exit(I);
  Result := -1;
end;

function ViewExists(const Tree: TViewTree; Id: TViewId): Boolean;
begin
  Result := ViewIndex(Tree, Id) >= 0;
end;

function ViewCount(const Tree: TViewTree): LongInt;
begin
  Result := Length(Tree.Nodes);
end;

function ViewParent(const Tree: TViewTree; Id: TViewId): TViewId;
var
  I: LongInt;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(-1);
  Result := Tree.Nodes[I].ParentId;
end;

function ViewTreeNew: TViewTree;
begin
  SetLength(Result.Nodes, 0);
  Result.FocusedView := -1;
  Result.CapturedView := -1;
end;

function ValidRect(const R: TRect): Boolean;
begin
  Result := (R.X1 <= R.X2) and (R.Y1 <= R.Y2);
end;

function AddCoord(A, B: LongInt; out Value: LongInt): Boolean;
var
  Sum: Int64;
begin
  Sum := Int64(A) + Int64(B);
  Result := (Sum >= Low(LongInt)) and (Sum <= High(LongInt));
  if Result then Value := LongInt(Sum) else Value := 0;
end;

function IntersectRect(const A, B: TRect): TRect;
begin
  Result.X1 := A.X1; if B.X1 > Result.X1 then Result.X1 := B.X1;
  Result.Y1 := A.Y1; if B.Y1 > Result.Y1 then Result.Y1 := B.Y1;
  Result.X2 := A.X2; if B.X2 < Result.X2 then Result.X2 := B.X2;
  Result.Y2 := A.Y2; if B.Y2 < Result.Y2 then Result.Y2 := B.Y2;
  if (Result.X1 > Result.X2) or (Result.Y1 > Result.Y2) then
  begin
    Result.X1 := 0; Result.Y1 := 0; Result.X2 := 0; Result.Y2 := 0;
  end;
end;

function ContainsPoint(const R: TRect; X, Y: LongInt): Boolean;
begin
  Result := (X >= R.X1) and (X < R.X2) and
            (Y >= R.Y1) and (Y < R.Y2);
end;

function PointInRegion(const R: TRehion; X, Y: LongInt): Boolean;
var
  A: TIntervalArray;
  I: LongInt;
begin
  A := RehionRiadok(R, Y);
  for I := 0 to High(A) do
    if (X >= A[I].X1) and (X < A[I].X2) then
      Exit(True);
  Result := False;
end;

function ViewAddRoot(var Tree: TViewTree; const Windows: TMenedzherVikon;
  Id, WindowId: LongInt; const Bounds: TRect;
  Visible, Enabled, Focusable: Boolean): Boolean;
var
  I, N: LongInt;
  Node: TViewNode;
begin
  if (Id < 0) or (not ValidRect(Bounds)) or
     (not ViknoMaie(Windows, WindowId)) or ViewExists(Tree, Id) then
    Exit(False);
  for I := 0 to High(Tree.Nodes) do
    if (Tree.Nodes[I].ParentId = -1) and
       (Tree.Nodes[I].WindowId = WindowId) then
      Exit(False);
  Node.Id := Id;
  Node.ParentId := -1;
  Node.WindowId := WindowId;
  Node.Bounds := Bounds;
  Node.Visible := Visible;
  Node.Enabled := Enabled;
  Node.Focusable := Focusable;
  N := Length(Tree.Nodes);
  SetLength(Tree.Nodes, N + 1);
  Tree.Nodes[N] := Node;
  Result := True;
end;

function ViewAddChild(var Tree: TViewTree; ParentId, Id: TViewId;
  const Bounds: TRect; Visible, Enabled, Focusable: Boolean): Boolean;
var
  P, N: LongInt;
  Node: TViewNode;
begin
  P := ViewIndex(Tree, ParentId);
  if (P < 0) or (Id < 0) or (not ValidRect(Bounds)) or
     ViewExists(Tree, Id) then
    Exit(False);
  Node.Id := Id;
  Node.ParentId := ParentId;
  Node.WindowId := Tree.Nodes[P].WindowId;
  Node.Bounds := Bounds;
  Node.Visible := Visible;
  Node.Enabled := Enabled;
  Node.Focusable := Focusable;
  N := Length(Tree.Nodes);
  SetLength(Tree.Nodes, N + 1);
  Tree.Nodes[N] := Node;
  Result := True;
end;

function IsDescendantOrSelf(const Tree: TViewTree; Candidate, Ancestor: TViewId): Boolean;
var
  I, Guard: LongInt;
begin
  Result := False;
  Guard := 0;
  while Candidate >= 0 do
  begin
    if Candidate = Ancestor then Exit(True);
    I := ViewIndex(Tree, Candidate);
    if I < 0 then Exit(False);
    Candidate := Tree.Nodes[I].ParentId;
    Inc(Guard);
    if Guard > Length(Tree.Nodes) then Exit(False);
  end;
end;

function ViewRemove(var Tree: TViewTree; Id: TViewId): Boolean;
var
  I, J: LongInt;
  ChildId: TViewId;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  if IsDescendantOrSelf(Tree, Tree.FocusedView, Id) then
    Tree.FocusedView := -1;
  if IsDescendantOrSelf(Tree, Tree.CapturedView, Id) then
    Tree.CapturedView := -1;

  { Remove descendants first; node arrays are small and stable IDs are used. }
  repeat
    ChildId := -1;
    for J := 0 to High(Tree.Nodes) do
      if Tree.Nodes[J].ParentId = Id then
      begin
        ChildId := Tree.Nodes[J].Id;
        Break;
      end;
    if ChildId >= 0 then
      ViewRemove(Tree, ChildId);
  until ChildId < 0;

  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(True);
  for J := I to High(Tree.Nodes) - 1 do
    Tree.Nodes[J] := Tree.Nodes[J + 1];
  SetLength(Tree.Nodes, Length(Tree.Nodes) - 1);
  Result := True;
end;

function ViewSetVisible(var Tree: TViewTree; Id: TViewId;
  Value: Boolean): Boolean;
var
  I: LongInt;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  Tree.Nodes[I].Visible := Value;
  if not Value then
  begin
    if IsDescendantOrSelf(Tree, Tree.FocusedView, Id) then
      Tree.FocusedView := -1;
    if IsDescendantOrSelf(Tree, Tree.CapturedView, Id) then
      Tree.CapturedView := -1;
  end;
  Result := True;
end;

function ViewSetEnabled(var Tree: TViewTree; Id: TViewId;
  Value: Boolean): Boolean;
var
  I: LongInt;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  Tree.Nodes[I].Enabled := Value;
  if not Value then
  begin
    if IsDescendantOrSelf(Tree, Tree.FocusedView, Id) then
      Tree.FocusedView := -1;
    if IsDescendantOrSelf(Tree, Tree.CapturedView, Id) then
      Tree.CapturedView := -1;
  end;
  Result := True;
end;

function ViewSetFocusable(var Tree: TViewTree; Id: TViewId;
  Value: Boolean): Boolean;
var
  I: LongInt;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  Tree.Nodes[I].Focusable := Value;
  if (not Value) and (Tree.FocusedView = Id) then
    Tree.FocusedView := -1;
  Result := True;
end;

function NodeAbsoluteRect(const Tree: TViewTree; const Windows: TMenedzherVikon;
  Id: TViewId; out Absolute: TRect): Boolean; forward;

function NodeClip(const Tree: TViewTree; const Windows: TMenedzherVikon;
  Id: TViewId; out Clip: TRect; out WindowId: LongInt;
  out IsEnabled: Boolean): Boolean;
var
  I, P: LongInt;
  ParentClip, ParentAbsolute, WindowClip: TRect;
  ParentEnabled, OwnEnabled, WindowVisible: Boolean;
  WindowBounds: TRect;
  AbsRect: TRect;
begin
  Clip.X1 := 0; Clip.Y1 := 0; Clip.X2 := 0; Clip.Y2 := 0;
  WindowId := -1; IsEnabled := False;
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  if not Tree.Nodes[I].Visible then Exit(False);
  OwnEnabled := Tree.Nodes[I].Enabled;
  IsEnabled := OwnEnabled;
  WindowId := Tree.Nodes[I].WindowId;

  if not ViknoRamka(Windows, WindowId, WindowBounds) or
     not ViknoVydyme(Windows, WindowId, WindowVisible) or
     not WindowVisible then Exit(False);
  if Tree.Nodes[I].ParentId < 0 then
  begin
    if not AddCoord(WindowBounds.X1, Tree.Nodes[I].Bounds.X1, AbsRect.X1) or
       not AddCoord(WindowBounds.Y1, Tree.Nodes[I].Bounds.Y1, AbsRect.Y1) or
       not AddCoord(WindowBounds.X1, Tree.Nodes[I].Bounds.X2, AbsRect.X2) or
       not AddCoord(WindowBounds.Y1, Tree.Nodes[I].Bounds.Y2, AbsRect.Y2) then
      Exit(False);
    WindowClip := IntersectRect(WindowBounds, AbsRect);
    Clip := WindowClip;
  end
  else
  begin
    P := ViewIndex(Tree, Tree.Nodes[I].ParentId);
    if P < 0 then Exit(False);
    if not NodeClip(Tree, Windows, Tree.Nodes[I].ParentId,
      ParentClip, WindowId, ParentEnabled) then Exit(False);
    IsEnabled := OwnEnabled and ParentEnabled;
    { Parent absolute origin is reconstructed from the parent clip only if
      its left/top were not clipped. Use the stored parent chain instead. }
    if not NodeAbsoluteRect(Tree, Windows, Tree.Nodes[I].ParentId, ParentAbsolute) then
      Exit(False);
    if not AddCoord(ParentAbsolute.X1, Tree.Nodes[I].Bounds.X1, AbsRect.X1) or
       not AddCoord(ParentAbsolute.Y1, Tree.Nodes[I].Bounds.Y1, AbsRect.Y1) or
       not AddCoord(ParentAbsolute.X1, Tree.Nodes[I].Bounds.X2, AbsRect.X2) or
       not AddCoord(ParentAbsolute.Y1, Tree.Nodes[I].Bounds.Y2, AbsRect.Y2) then
      Exit(False);
    Clip := IntersectRect(ParentClip, AbsRect);
    Clip := IntersectRect(Clip, WindowBounds);
  end;
  Result := (Clip.X1 < Clip.X2) and (Clip.Y1 < Clip.Y2);
end;

function NodeAbsoluteRect(const Tree: TViewTree; const Windows: TMenedzherVikon;
  Id: TViewId; out Absolute: TRect): Boolean;
var
  I, DummyWindow: LongInt;
  ParentRect, WindowRect: TRect;
  DummyEnabled: Boolean;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  if not Tree.Nodes[I].Visible then Exit(False);
  if not ViknoRamka(Windows, Tree.Nodes[I].WindowId, WindowRect) then Exit(False);
  if Tree.Nodes[I].ParentId < 0 then
  begin
    Result :=
      AddCoord(WindowRect.X1, Tree.Nodes[I].Bounds.X1, Absolute.X1) and
      AddCoord(WindowRect.Y1, Tree.Nodes[I].Bounds.Y1, Absolute.Y1) and
      AddCoord(WindowRect.X1, Tree.Nodes[I].Bounds.X2, Absolute.X2) and
      AddCoord(WindowRect.Y1, Tree.Nodes[I].Bounds.Y2, Absolute.Y2);
    Exit;
  end;
  if not NodeAbsoluteRect(Tree, Windows, Tree.Nodes[I].ParentId, ParentRect) then
    Exit(False);
  Result :=
    AddCoord(ParentRect.X1, Tree.Nodes[I].Bounds.X1, Absolute.X1) and
    AddCoord(ParentRect.Y1, Tree.Nodes[I].Bounds.Y1, Absolute.Y1) and
    AddCoord(ParentRect.X1, Tree.Nodes[I].Bounds.X2, Absolute.X2) and
    AddCoord(ParentRect.Y1, Tree.Nodes[I].Bounds.Y2, Absolute.Y2);
end;

function NodeHit(const Tree: TViewTree; const Windows: TMenedzherVikon;
  Id: TViewId; X, Y: LongInt): TViewId;
var
  I, J, WindowId: LongInt;
  Clip: TRect;
  Enabled, ChildEnabled: Boolean;
  ChildHit, ChildWindow: LongInt;
  ChildClip: TRect;
begin
  Result := -1;
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit;
  if not NodeClip(Tree, Windows, Id, Clip, WindowId, Enabled) then Exit;
  if not Enabled or not ContainsPoint(Clip, X, Y) then Exit;

  { Last child wins: reverse insertion order is sibling Z-order. }
  for J := High(Tree.Nodes) downto 0 do
    if Tree.Nodes[J].ParentId = Id then
    begin
      ChildHit := NodeHit(Tree, Windows, Tree.Nodes[J].Id, X, Y);
      if ChildHit >= 0 then Exit(ChildHit);
    end;

  if PointInRegion(VydymaOblast(Windows, WindowId), X, Y) then
    Result := Id;
end;

function ViewHitTest(const Tree: TViewTree; const Windows: TMenedzherVikon;
  X, Y: LongInt): TViewId;
var
  WindowIds: TIdMasyv;
  I, J: LongInt;
  WindowId: LongInt;
  Frame: TRect;
  Found: Boolean;
begin
  Result := -1;
  WindowIds := ViknoPoradok(Windows);
  for I := High(WindowIds) downto 0 do
  begin
    WindowId := WindowIds[I];
    if not ViknoRamka(Windows, WindowId, Frame) or
       not ContainsPoint(Frame, X, Y) or
       not PointInRegion(VydymaOblast(Windows, WindowId), X, Y) then
      Continue;
    for J := High(Tree.Nodes) downto 0 do
      if (Tree.Nodes[J].ParentId < 0) and
         (Tree.Nodes[J].WindowId = WindowId) then
      begin
        Found := True;
        Result := NodeHit(Tree, Windows, Tree.Nodes[J].Id, X, Y);
        if Found and (Result >= 0) then Exit;
      end;
  end;
end;

procedure BuildBubblePath(const Tree: TViewTree; Id: TViewId;
  out Path: TViewIdArray);
var
  Current: TViewId;
  I, Guard: LongInt;
begin
  SetLength(Path, 0);
  Current := Id;
  Guard := 0;
  while Current >= 0 do
  begin
    I := ViewIndex(Tree, Current);
    if I < 0 then Break;
    SetLength(Path, Length(Path) + 1);
    Path[High(Path)] := Current;
    Current := Tree.Nodes[I].ParentId;
    Inc(Guard);
    if Guard > Length(Tree.Nodes) then Break;
  end;
end;

function NodeIsActive(const Tree: TViewTree;
  const Windows: TMenedzherVikon; Id: TViewId): Boolean;
var
  I, WindowId: LongInt;
  Clip: TRect;
  Enabled: Boolean;
  VisibleClip: TRehion;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  if not NodeClip(Tree, Windows, Id, Clip, WindowId, Enabled) then Exit(False);
  if not Enabled or (Clip.X1 >= Clip.X2) or (Clip.Y1 >= Clip.Y2) then
    Exit(False);
  VisibleClip := RehionPeretyn(VydymaOblast(Windows, WindowId),
    RehionPriamokutnyk(Clip.X1, Clip.Y1, Clip.X2, Clip.Y2));
  Result := not RehionPorozhniiE(VisibleClip);
end;

function IsFocusableAndActive(const Tree: TViewTree;
  const Windows: TMenedzherVikon; Id: TViewId): Boolean;
var
  I, WindowId: LongInt;
  Clip: TRect;
  Enabled: Boolean;
  VisibleClip: TRehion;
begin
  I := ViewIndex(Tree, Id);
  if I < 0 then Exit(False);
  if not Tree.Nodes[I].Focusable then Exit(False);
  if not NodeClip(Tree, Windows, Id, Clip, WindowId, Enabled) then Exit(False);
  if not Enabled or (Clip.X1 >= Clip.X2) or (Clip.Y1 >= Clip.Y2) then
    Exit(False);
  VisibleClip := RehionPeretyn(VydymaOblast(Windows, WindowId),
    RehionPriamokutnyk(Clip.X1, Clip.Y1, Clip.X2, Clip.Y2));
  Result := not RehionPorozhniiE(VisibleClip);
end;

function NodeIsActive(const Tree: TViewTree;
  const Windows: TMenedzherVikon; Id: TViewId): Boolean; forward;

function ViewSetFocus(var Tree: TViewTree; const Windows: TMenedzherVikon;
  Id: TViewId): Boolean;
var
  I: LongInt;
begin
  if Id = -1 then
  begin
    Tree.FocusedView := -1;
    Exit(True);
  end;
  I := ViewIndex(Tree, Id);
  if (I < 0) or (not Tree.Nodes[I].Focusable) or
     (not NodeIsActive(Tree, Windows, Id)) then Exit(False);
  Tree.FocusedView := Id;
  Result := True;
end;

procedure DeliverFocusEvent(var Tree: TViewTree; const Windows: TMenedzherVikon;
  Kind: TViewEventKind; Id: TViewId; const Original: TViewEvent;
  Handler: TViewEventHandler);
var
  Path: TViewIdArray;
  I: LongInt;
  E: TViewEvent;
  Response: TViewEventResponse;
begin
  if (Id < 0) or (not Assigned(Handler)) or (not ViewExists(Tree, Id)) then Exit;
  E := Original;
  E.Kind := Kind;
  BuildBubblePath(Tree, Id, Path);
  for I := 0 to High(Path) do
  begin
    if not ViewExists(Tree, Path[I]) then Continue;
    FillChar(Response, SizeOf(Response), 0);
    Handler(Tree, E, Path[I], Response);
    if Response.StopPropagation then Break;
  end;
end;

function ViewDispatch(var Tree: TViewTree; const Windows: TMenedzherVikon;
  const Event: TViewEvent; Handler: TViewEventHandler): TViewRoute;
var
  I, Target, FocusCandidate, OldFocus, NewFocus: LongInt;
  Response: TViewEventResponse;
  FocusPrevented, FocusRequested, WasCaptured: Boolean;
  E: TViewEvent;
begin
  Result.HitView := -1;
  Result.TargetView := -1;
  Result.FocusBefore := Tree.FocusedView;
  Result.FocusAfter := Tree.FocusedView;
  Result.CapturedView := Tree.CapturedView;
  Result.Stopped := False;
  SetLength(Result.BubblePath, 0);

  if (Tree.FocusedView >= 0) and
     (not IsFocusableAndActive(Tree, Windows, Tree.FocusedView)) then
    Tree.FocusedView := -1;
  if (Tree.CapturedView >= 0) then
  begin
    I := ViewIndex(Tree, Tree.CapturedView);
    if (I < 0) or
       (not NodeIsActive(Tree, Windows, Tree.CapturedView)) then
      Tree.CapturedView := -1;
  end;

  if Event.Kind in [vePointerDown, vePointerMove, vePointerUp, vePointerCancel] then
    Result.HitView := ViewHitTest(Tree, Windows, Event.X, Event.Y);

  Target := -1;
  case Event.Kind of
    vePointerDown: Target := Result.HitView;
    vePointerMove, vePointerUp, vePointerCancel:
      if Tree.CapturedView >= 0 then Target := Tree.CapturedView
      else Target := Result.HitView;
    veKeyDown, veKeyUp: Target := Tree.FocusedView;
    veFocusIn, veFocusOut: Target := Tree.FocusedView;
  end;

  Result.TargetView := Target;
  if Target >= 0 then BuildBubblePath(Tree, Target, Result.BubblePath);

  FocusPrevented := False;
  FocusRequested := False;
  FocusCandidate := -1;
  WasCaptured := Tree.CapturedView >= 0;

  if Assigned(Handler) then
    for I := 0 to High(Result.BubblePath) do
    begin
      if not ViewExists(Tree, Result.BubblePath[I]) then Continue;
      FillChar(Response, SizeOf(Response), 0);
      Handler(Tree, Event, Result.BubblePath[I], Response);
      if Response.CapturePointer and
         (Event.Kind in [vePointerDown, vePointerMove]) then
        Tree.CapturedView := Result.BubblePath[I];
      if Response.ReleasePointer and (Tree.CapturedView = Result.BubblePath[I]) then
        Tree.CapturedView := -1;
      if Response.RequestFocus then
      begin
        FocusRequested := True;
        FocusCandidate := Result.BubblePath[I];
      end;
      if Response.PreventFocus then FocusPrevented := True;
      if Response.StopPropagation then
      begin
        Result.Stopped := True;
        Break;
      end;
    end;

  if Event.Kind = vePointerDown then
  begin
    if FocusRequested then
      NewFocus := FocusCandidate
    else
    begin
      NewFocus := -1;
      if not FocusPrevented then
        for I := 0 to High(Result.BubblePath) do
        begin
          if IsFocusableAndActive(Tree, Windows, Result.BubblePath[I]) then
          begin
            NewFocus := Result.BubblePath[I];
            Break;
          end;
        end;
    end;
    if FocusPrevented then NewFocus := Tree.FocusedView;
    if (NewFocus >= 0) and not IsFocusableAndActive(Tree, Windows, NewFocus) then
      NewFocus := -1;
    Tree.FocusedView := NewFocus;
  end;

  if Event.Kind in [vePointerUp, vePointerCancel] then
    if WasCaptured then Tree.CapturedView := -1;

  OldFocus := Result.FocusBefore;
  NewFocus := Tree.FocusedView;
  if OldFocus <> NewFocus then
  begin
    DeliverFocusEvent(Tree, Windows, veFocusOut, OldFocus, Event, Handler);
    DeliverFocusEvent(Tree, Windows, veFocusIn, NewFocus, Event, Handler);
  end;

  Result.FocusAfter := Tree.FocusedView;
  Result.CapturedView := Tree.CapturedView;
end;

end.
