unit ulisp_ffi;

{ Міст FFI: 27 входів межі Lisp <-> GUI. Специфікація: docs/FFI-SPEC-27.md.

  МЕЖА БЕЗПЕКИ:
    - Lisp бачить лише цілі дескриптори (regionId, winId, menuId, bufId);
    - жодна функція не повертає адресу пам'яті або покажчик;
    - capability перевіряється ДО доступу, відмова іменована;
    - використання після звільнення — іменована помилка, не тихе сміття.

  Clean Room: власний код, жодних сторонніх залежностей. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, uheap, uregion, uframebuffer, uwindows;

type
  EFFIError = class(Exception)
  public
    Code: string;
    constructor CreateCode(const ACode, AMessage: string);
  end;

  { Дескриптор області. Lisp бачить лише індекс. }
  TRegionSlot = record
    Used: Boolean;
    R: TRehion;
  end;

  TMenuSlot = record
    Used: Boolean;
    Title: string;
    Items: array of record
      Title: string;
      Cmd: Integer;
      Enabled: Boolean;
      Separator: Boolean;
    end;
  end;

  TBufSlot = record
    Used: Boolean;
    Handle: Integer;
    Len: Integer;
  end;

  TFFI = class
  private
    FHeap: THeap;
    FFb: TFramebuffer;
    FM: TMenedzherVikon;
    FFbReady: Boolean;
    FMReady: Boolean;
    FRegions: array of TRegionSlot;
    FMenus: array of TMenuSlot;
    FBufs: array of TBufSlot;
    FCaps: array of string;
    FDragging: Boolean;
    FDragWin: LongInt;

    function CapabilityIndex(const AName: string): Integer;
    procedure RequireCap(const AName: string);
    function NewRegionSlot(const R: TRehion): Integer;
    function RegionOf(AId: Integer): TRehion;
    function NewMenuSlot(const ATitle: string): Integer;
    function MenuOf(AId: Integer): Integer;
    function NewBufSlot(ALen: Integer): Integer;
    function BufOf(AId: Integer): Integer;
    procedure GrantCap(const AName: string);
  public
    constructor Create(AHeapBytes: Integer);
    destructor Destroy; override;

    { ── 1-4: кадровий буфер ── }
    procedure FbInit(AWidth, AHeight: LongInt);
    function FbInfo(out AWidth, AHeight, AStride: LongInt): Boolean;
    procedure FbClear;
    procedure FbFillSpan(AY, AX1, AX2: LongInt; AOn: Boolean);
    procedure FbInvertSpan(AY, AX1, AX2: LongInt);

    { ── 5-7: області ── }
    function RegionNew(AX1, AY1, AX2, AY2: LongInt): Integer;
    function RegionUnion(A, B: Integer): Integer;
    function RegionIntersect(A, B: Integer): Integer;
    procedure RegionRelease(AId: Integer);

    { ── 8-15: вікна ── }
    function WinCreate(AId, AX1, AY1, AX2, AY2: LongInt): Integer;
    procedure WinRelease(AWinId: Integer);
    procedure WinMove(AWinId, AX1, AY1, AX2, AY2: LongInt);
    procedure WinRaise(AWinId: Integer);
    procedure WinSetVisible(AWinId: Integer; AVisible: Boolean);
    procedure WinInvalidate(AWinId: Integer);
    function WinTakeDirty(AWinId: Integer): Integer;
    function WinBounds(AWinId: Integer; out AX1, AY1, AX2, AY2: LongInt): Boolean;

    { ── 16-18: перетягування ── }
    procedure DragBegin(AWinId: Integer);
    procedure DragUpdate(AWinId, AX1, AY1, AX2, AY2: LongInt);
    procedure DragEnd(AWinId: Integer);

    { ── 19-24: меню ── }
    function MenuNew(const ATitle: string): Integer;
    procedure MenuAddItem(AMenuId: Integer; const ATitle: string; ACmd: Integer);
    procedure MenuAddSeparator(AMenuId: Integer);
    procedure MenuEnableItem(AMenuId, AIndex: Integer; AEnabled: Boolean);
    procedure MenuBarFocus(AWinId: Integer);
    function MenuFindAction(AKey: Integer): Integer;
    procedure MenuRelease(AMenuId: Integer);

    { ── 25-26: буфери ── }
    function BufAlloc(ALen: Integer): Integer;
    procedure BufWrite(ABufId, AOffset: Integer; AByte: Byte);
    function BufRead(ABufId, AOffset: Integer): Byte;
    procedure BufRelease(ABufId: Integer);

    { ── 27: можливості ── }
    function CapabilityCount: Integer;
    function CapabilityName(AIndex: Integer): string;

    { Службове для тестів і SENS-моста. }
    function HandleCount: Integer;
    property Dragging: Boolean read FDragging;
  end;

implementation

constructor EFFIError.CreateCode(const ACode, AMessage: string);
begin
  inherited Create(AMessage);
  Code := ACode;
end;

constructor TFFI.Create(AHeapBytes: Integer);
begin
  inherited Create;
  FHeap := THeap.Create(AHeapBytes);
  FFbReady := False;
  FMReady := False;
  FDragging := False;
  FDragWin := -1;
  SetLength(FRegions, 0);
  SetLength(FMenus, 0);
  SetLength(FBufs, 0);
  SetLength(FCaps, 0);
  GrantCap('gfx.read');
  GrantCap('gfx.write');
  GrantCap('gfx.region');
  GrantCap('gui.window');
  GrantCap('gui.drag');
  GrantCap('gui.menu');
  GrantCap('mem.buffer');
end;

destructor TFFI.Destroy;
begin
  FHeap.Free;
  inherited Destroy;
end;

procedure TFFI.GrantCap(const AName: string);
begin
  SetLength(FCaps, Length(FCaps) + 1);
  FCaps[High(FCaps)] := AName;
end;

function TFFI.CapabilityIndex(const AName: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FCaps) do
    if FCaps[I] = AName then
      Exit(I);
  Result := -1;
end;

procedure TFFI.RequireCap(const AName: string);
begin
  if CapabilityIndex(AName) < 0 then
    raise EFFIError.CreateCode('E_NO_CAP', 'capability missing: ' + AName);
end;

function TFFI.CapabilityCount: Integer;
begin
  Result := Length(FCaps);
end;

function TFFI.CapabilityName(AIndex: Integer): string;
begin
  if (AIndex < 0) or (AIndex > High(FCaps)) then
    raise EFFIError.CreateCode('E_RANGE', 'capability index out of range');
  Result := FCaps[AIndex];
end;

function TFFI.HandleCount: Integer;
begin
  Result := Length(FRegions) + Length(FMenus) + Length(FBufs);
end;

{ ── 1-4: кадровий буфер ────────────────────────────────────────────────── }

procedure TFFI.FbInit(AWidth, AHeight: LongInt);
begin
  RequireCap('gfx.write');
  if (AWidth <= 0) or (AHeight <= 0) then
    raise EFFIError.CreateCode('E_RANGE', 'framebuffer size must be positive');
  uframebuffer.FBInit(FFb, AWidth, AHeight);
  FFbReady := True;
end;

function TFFI.FbInfo(out AWidth, AHeight, AStride: LongInt): Boolean;
begin
  if not FFbReady then
    raise EFFIError.CreateCode('E_NO_GFX', 'framebuffer not initialised');
  AWidth := FFb.Width;
  AHeight := FFb.Height;
  AStride := FFb.Stride;
  Result := True;
end;

procedure TFFI.FbClear;
begin
  RequireCap('gfx.write');
  if not FFbReady then
    raise EFFIError.CreateCode('E_NO_GFX', 'framebuffer not initialised');
  uframebuffer.FBClear(FFb);
end;

procedure TFFI.FbFillSpan(AY, AX1, AX2: LongInt; AOn: Boolean);
begin
  RequireCap('gfx.write');
  if not FFbReady then
    raise EFFIError.CreateCode('E_NO_GFX', 'framebuffer not initialised');
  if (AY < 0) or (AY >= FFb.Height) then
    raise EFFIError.CreateCode('E_RANGE', 'span row out of range');
  if (AX1 < 0) or (AX2 > FFb.Width) or (AX1 >= AX2) then
    raise EFFIError.CreateCode('E_RANGE', 'span columns out of range');
  uframebuffer.FBFillSpan(FFb, AX1, AX2, AY, AOn);
end;

procedure TFFI.FbInvertSpan(AY, AX1, AX2: LongInt);
begin
  RequireCap('gfx.write');
  if not FFbReady then
    raise EFFIError.CreateCode('E_NO_GFX', 'framebuffer not initialised');
  if (AY < 0) or (AY >= FFb.Height) then
    raise EFFIError.CreateCode('E_RANGE', 'span row out of range');
  if (AX1 < 0) or (AX2 > FFb.Width) or (AX1 >= AX2) then
    raise EFFIError.CreateCode('E_RANGE', 'span columns out of range');
  uframebuffer.FBInvertSpan(FFb, AX1, AX2, AY);
end;

{ ── 5-7: області ───────────────────────────────────────────────────────── }

function TFFI.NewRegionSlot(const R: TRehion): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FRegions) do
    if not FRegions[I].Used then
    begin
      FRegions[I].Used := True;
      FRegions[I].R := R;
      Exit(I);
    end;
  SetLength(FRegions, Length(FRegions) + 1);
  FRegions[High(FRegions)].Used := True;
  FRegions[High(FRegions)].R := R;
  Result := High(FRegions);
end;

function TFFI.RegionOf(AId: Integer): TRehion;
begin
  if (AId < 0) or (AId > High(FRegions)) or not FRegions[AId].Used then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'region handle invalid or released');
  Result := FRegions[AId].R;
end;

function TFFI.RegionNew(AX1, AY1, AX2, AY2: LongInt): Integer;
begin
  RequireCap('gfx.region');
  if (AX1 >= AX2) or (AY1 >= AY2) then
    raise EFFIError.CreateCode('E_RANGE', 'empty or inverted region');
  Result := NewRegionSlot(RehionPriamokutnyk(AX1, AY1, AX2, AY2));
end;

function TFFI.RegionUnion(A, B: Integer): Integer;
begin
  RequireCap('gfx.region');
  Result := NewRegionSlot(RehionObiednannia(RegionOf(A), RegionOf(B)));
end;

function TFFI.RegionIntersect(A, B: Integer): Integer;
begin
  RequireCap('gfx.region');
  Result := NewRegionSlot(RehionPeretyn(RegionOf(A), RegionOf(B)));
end;

procedure TFFI.RegionRelease(AId: Integer);
begin
  if (AId < 0) or (AId > High(FRegions)) or not FRegions[AId].Used then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'region handle invalid or already released');
  FRegions[AId].Used := False;
end;

{ ── 8-15: вікна ────────────────────────────────────────────────────────── }

function TFFI.WinCreate(AId, AX1, AY1, AX2, AY2: LongInt): Integer;
begin
  RequireCap('gui.window');
  if (AX1 >= AX2) or (AY1 >= AY2) then
    raise EFFIError.CreateCode('E_RANGE', 'window bounds invalid');
  if not FMReady then
  begin
    FM := MenedzherNovyi;
    FMReady := True;
  end;
  if ViknoMaie(FM, AId) then
    raise EFFIError.CreateCode('E_EXISTS', 'window id already exists');
  if not ViknoDodaty(FM, AId, AX1, AY1, AX2, AY2) then
    raise EFFIError.CreateCode('E_RANGE', 'window manager refused the window');
  Result := AId;
end;

procedure TFFI.WinRelease(AWinId: Integer);
begin
  RequireCap('gui.window');
  if not FMReady then
    raise EFFIError.CreateCode('E_NO_GFX', 'window manager not initialised');
  if not ViknoZniaty(FM, AWinId) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown or already released');
end;

procedure TFFI.WinMove(AWinId, AX1, AY1, AX2, AY2: LongInt);
begin
  RequireCap('gui.window');
  if (AX1 >= AX2) or (AY1 >= AY2) then
    raise EFFIError.CreateCode('E_RANGE', 'window bounds invalid');
  if not ViknoPerehnuty(FM, AWinId, AX1, AY1, AX2, AY2) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
end;

procedure TFFI.WinRaise(AWinId: Integer);
begin
  RequireCap('gui.window');
  if not ViknoPidniato(FM, AWinId) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
end;

procedure TFFI.WinSetVisible(AWinId: Integer; AVisible: Boolean);
begin
  RequireCap('gui.window');
  if not ViknoVstanovytyVydymist(FM, AWinId, AVisible) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
end;

procedure TFFI.WinInvalidate(AWinId: Integer);
begin
  RequireCap('gui.window');
  if not ViknoInvaliduvaty(FM, AWinId, ViknoRamka(FM, AWinId)) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
end;

function TFFI.WinTakeDirty(AWinId: Integer): Integer;
begin
  RequireCap('gui.window');
  if not ViknoMaie(FM, AWinId) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
  Result := NewRegionSlot(ViknoZabratyBrudne(FM, AWinId));
end;

function TFFI.WinBounds(AWinId: Integer; out AX1, AY1, AX2, AY2: LongInt): Boolean;
var
  B: TRect;
begin
  RequireCap('gui.window');
  if not ViknoMaie(FM, AWinId) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
  B := ViknoRamka(FM, AWinId);
  AX1 := B.X1;
  AY1 := B.Y1;
  AX2 := B.X2;
  AY2 := B.Y2;
  Result := True;
end;

{ ── 16-18: перетягування ───────────────────────────────────────────────── }

procedure TFFI.DragBegin(AWinId: Integer);
begin
  RequireCap('gui.drag');
  if FDragging then
    raise EFFIError.CreateCode('E_NOT_IDLE', 'drag already in progress');
  if not ViknoPochatyPereTiahuvannia(FM, AWinId) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
  FDragging := True;
  FDragWin := AWinId;
end;

procedure TFFI.DragUpdate(AWinId, AX1, AY1, AX2, AY2: LongInt);
begin
  RequireCap('gui.drag');
  if not FDragging or (AWinId <> FDragWin) then
    raise EFFIError.CreateCode('E_NOT_DRAGGING', 'no drag in progress for this window');
  if (AX1 >= AX2) or (AY1 >= AY2) then
    raise EFFIError.CreateCode('E_RANGE', 'window bounds invalid');
  if not ViknoPereTiahnutyDo(FM, AWinId, AX1, AY1, AX2, AY2) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
end;

procedure TFFI.DragEnd(AWinId: Integer);
begin
  RequireCap('gui.drag');
  if not FDragging or (AWinId <> FDragWin) then
    raise EFFIError.CreateCode('E_NOT_DRAGGING', 'no drag in progress for this window');
  ViknoZakinchytyPereTiahuvannia(FM, AWinId);
  FDragging := False;
  FDragWin := -1;
end;

{ ── 19-24: меню ────────────────────────────────────────────────────────── }

function TFFI.NewMenuSlot(const ATitle: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FMenus) do
    if not FMenus[I].Used then
    begin
      FMenus[I].Used := True;
      FMenus[I].Title := ATitle;
      SetLength(FMenus[I].Items, 0);
      Exit(I);
    end;
  SetLength(FMenus, Length(FMenus) + 1);
  FMenus[High(FMenus)].Used := True;
  FMenus[High(FMenus)].Title := ATitle;
  SetLength(FMenus[High(FMenus)].Items, 0);
  Result := High(FMenus);
end;

function TFFI.MenuOf(AId: Integer): Integer;
begin
  if (AId < 0) or (AId > High(FMenus)) or not FMenus[AId].Used then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'menu handle invalid or released');
  Result := AId;
end;

function TFFI.MenuNew(const ATitle: string): Integer;
begin
  RequireCap('gui.menu');
  Result := NewMenuSlot(ATitle);
end;

procedure TFFI.MenuAddItem(AMenuId: Integer; const ATitle: string; ACmd: Integer);
var
  Idx, N: Integer;
begin
  RequireCap('gui.menu');
  Idx := MenuOf(AMenuId);
  N := Length(FMenus[Idx].Items);
  SetLength(FMenus[Idx].Items, N + 1);
  FMenus[Idx].Items[N].Title := ATitle;
  FMenus[Idx].Items[N].Cmd := ACmd;
  FMenus[Idx].Items[N].Enabled := True;
  FMenus[Idx].Items[N].Separator := False;
end;

procedure TFFI.MenuAddSeparator(AMenuId: Integer);
var
  Idx, N: Integer;
begin
  RequireCap('gui.menu');
  Idx := MenuOf(AMenuId);
  N := Length(FMenus[Idx].Items);
  SetLength(FMenus[Idx].Items, N + 1);
  FMenus[Idx].Items[N].Separator := True;
  FMenus[Idx].Items[N].Enabled := False;
end;

procedure TFFI.MenuEnableItem(AMenuId, AIndex: Integer; AEnabled: Boolean);
var
  Idx: Integer;
begin
  RequireCap('gui.menu');
  Idx := MenuOf(AMenuId);
  if (AIndex < 0) or (AIndex > High(FMenus[Idx].Items)) then
    raise EFFIError.CreateCode('E_RANGE', 'menu item index out of range');
  FMenus[Idx].Items[AIndex].Enabled := AEnabled;
end;

procedure TFFI.MenuBarFocus(AWinId: Integer);
begin
  RequireCap('gui.menu');
  if not ViknoMaie(FM, AWinId) then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'window id unknown');
  ViknoPidniato(FM, AWinId);
end;

function TFFI.MenuFindAction(AKey: Integer): Integer;
var
  I, J: Integer;
begin
  RequireCap('gui.menu');
  for I := 0 to High(FMenus) do
    if FMenus[I].Used then
      for J := 0 to High(FMenus[I].Items) do
        if (not FMenus[I].Items[J].Separator)
           and (FMenus[I].Items[J].Cmd = AKey)
           and FMenus[I].Items[J].Enabled then
          Exit(AKey);
  Result := -1;
end;

procedure TFFI.MenuRelease(AMenuId: Integer);
begin
  if (AMenuId < 0) or (AMenuId > High(FMenus)) or not FMenus[AMenuId].Used then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'menu handle invalid or already released');
  FMenus[AMenuId].Used := False;
  SetLength(FMenus[AMenuId].Items, 0);
end;

{ ── 25-26: буфери ──────────────────────────────────────────────────────── }

function TFFI.NewBufSlot(ALen: Integer): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FBufs) do
    if not FBufs[I].Used then
    begin
      FBufs[I].Used := True;
      FBufs[I].Handle := FHeap.Alloc(ALen);
      FBufs[I].Len := ALen;
      Exit(I);
    end;
  SetLength(FBufs, Length(FBufs) + 1);
  FBufs[High(FBufs)].Used := True;
  FBufs[High(FBufs)].Handle := FHeap.Alloc(ALen);
  FBufs[High(FBufs)].Len := ALen;
  Result := High(FBufs);
end;

function TFFI.BufOf(AId: Integer): Integer;
begin
  if (AId < 0) or (AId > High(FBufs)) or not FBufs[AId].Used then
    raise EFFIError.CreateCode('E_BAD_HANDLE', 'buffer handle invalid or released');
  Result := AId;
end;

function TFFI.BufAlloc(ALen: Integer): Integer;
begin
  RequireCap('mem.buffer');
  if ALen <= 0 then
    raise EFFIError.CreateCode('E_RANGE', 'buffer length must be positive');
  try
    Result := NewBufSlot(ALen);
  except
    on E: EHeapOverflow do
      raise EFFIError.CreateCode('E_NO_MEM', 'heap exhausted even after compaction');
  end;
end;

procedure TFFI.BufWrite(ABufId, AOffset: Integer; AByte: Byte);
var
  Idx: Integer;
  Raw: TBytes;
begin
  RequireCap('mem.buffer');
  Idx := BufOf(ABufId);
  if (AOffset < 0) or (AOffset >= FBufs[Idx].Len) then
    raise EFFIError.CreateCode('E_RANGE', 'buffer offset out of range');
  Raw := FHeap.ReadBytes(FBufs[Idx].Handle, FBufs[Idx].Len);
  Raw[AOffset] := AByte;
  FHeap.WriteBytes(FBufs[Idx].Handle, Raw);
end;

function TFFI.BufRead(ABufId, AOffset: Integer): Byte;
var
  Idx: Integer;
  Raw: TBytes;
begin
  RequireCap('mem.buffer');
  Idx := BufOf(ABufId);
  if (AOffset < 0) or (AOffset >= FBufs[Idx].Len) then
    raise EFFIError.CreateCode('E_RANGE', 'buffer offset out of range');
  Raw := FHeap.ReadBytes(FBufs[Idx].Handle, FBufs[Idx].Len);
  Result := Raw[AOffset];
end;

procedure TFFI.BufRelease(ABufId: Integer);
var
  Idx: Integer;
begin
  Idx := BufOf(ABufId);
  FHeap.Release(FBufs[Idx].Handle);
  FBufs[Idx].Used := False;
end;

end.
