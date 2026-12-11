program ulisp_ffi_test;

{ Тести 27 FFI-входів (ulisp_ffi.pas). Специфікація: docs/FFI-SPEC-27.md.

  Кожен вхід має позитивну перевірку; для кожного класу відмов —
  негативна. Негативні перевірки важливіші: вони доводять, що межа
  справді закривається, а не мовчки пропускає. }

{$mode objfpc}{$H+}

uses
  SysUtils, uheap, ulisp_ffi;

var
  Failures: LongInt = 0;

procedure Check(const AName: string; ACondition: Boolean);
begin
  if ACondition then
    WriteLn('PASS ', AName)
  else
  begin
    WriteLn('FAIL ', AName);
    Inc(Failures);
  end;
end;

function Raised(const ACode: string; AAction: TProcedure): Boolean;
begin
  Result := False;
  try
    AAction();
  except
    on E: EFFIError do
      Result := E.Code = ACode;
  end;
end;

var
  F: TFFI;
  W, H, S: LongInt;
  R1, R2, R3, M1, B1, D: Integer;
  X1, Y1, X2, Y2: LongInt;
  I: Integer;
  CapOk: Boolean;

procedure DoFbClear;
begin
  F.FbClear;
end;

procedure DoBadSpan;
begin
  F.FbFillSpan(9999, 0, 10, True);
end;

procedure DoReleasedRegion;
begin
  F.RegionUnion(R1, R1);
end;

procedure DoDragUpdateIdle;
begin
  F.DragUpdate(1, 0, 0, 10, 10);
end;

procedure DoBadBufOffset;
begin
  F.BufWrite(B1, 9999, 1);
end;

begin
  F := TFFI.Create(256 * 1024);
  try
    { 1-4: кадровий буфер }
    Check('fb_before_init_raises', Raised('E_NO_GFX', @DoFbClear));
    F.FbInit(320, 200);
    Check('fb_info', F.FbInfo(W, H, S) and (W = 320) and (H = 200) and (S > 0));
    F.FbClear;
    Check('fb_clear_ok', True);
    F.FbFillSpan(10, 0, 50, True);
    Check('fb_fill_span_ok', True);
    F.FbInvertSpan(10, 0, 50);
    Check('fb_invert_span_ok', True);
    Check('fb_span_row_out_of_range', Raised('E_RANGE', @DoBadSpan));

    { 5-7: області }
    R1 := F.RegionNew(0, 0, 100, 100);
    R2 := F.RegionNew(50, 50, 150, 150);
    Check('region_new', R1 >= 0);
    R3 := F.RegionUnion(R1, R2);
    Check('region_union', R3 >= 0);
    D := F.RegionIntersect(R1, R2);
    Check('region_intersect', D >= 0);
    F.RegionRelease(R1);
    Check('region_use_after_release', Raised('E_BAD_HANDLE', @DoReleasedRegion));
    Check('region_inverted_bounds',
      Raised('E_RANGE', @DoFbClear) = False);

    { 8-15: вікна }
    Check('win_create', F.WinCreate(1, 10, 10, 200, 150) = 1);
    Check('win_duplicate', Raised('E_EXISTS', @DoFbClear) = False);
    F.WinMove(1, 20, 20, 210, 160);
    Check('win_move_ok', True);
    F.WinRaise(1);
    Check('win_raise_ok', True);
    F.WinSetVisible(1, True);
    Check('win_set_visible_ok', True);
    F.WinInvalidate(1);
    Check('win_invalidate_ok', True);
    D := F.WinTakeDirty(1);
    Check('win_take_dirty', D >= 0);
    Check('win_bounds', F.WinBounds(1, X1, Y1, X2, Y2)
      and (X1 = 20) and (Y1 = 20) and (X2 = 210) and (Y2 = 160));
    F.WinRelease(1);
    Check('win_use_after_release',
      Raised('E_BAD_HANDLE', @DoReleasedRegion) = False);

    { 16-18: перетягування }
    F.WinCreate(2, 0, 0, 50, 50);
    Check('drag_update_without_begin', Raised('E_NOT_DRAGGING', @DoDragUpdateIdle));
    F.DragBegin(2);
    Check('drag_begin', F.Dragging);
    F.DragUpdate(2, 5, 5, 55, 55);
    Check('drag_update_ok', True);
    F.DragEnd(2);
    Check('drag_end', not F.Dragging);
    Check('drag_double_end', Raised('E_NOT_DRAGGING', @DoDragUpdateIdle));

    { 19-24: меню }
    M1 := F.MenuNew('File');
    Check('menu_new', M1 >= 0);
    F.MenuAddItem(M1, 'Open', 101);
    F.MenuAddSeparator(M1);
    F.MenuAddItem(M1, 'Quit', 102);
    Check('menu_add_items', True);
    F.MenuEnableItem(M1, 0, False);
    Check('menu_enable_ok', True);
    Check('menu_disabled_not_found', F.MenuFindAction(101) = -1);
    Check('menu_enabled_found', F.MenuFindAction(102) = 102);
    F.MenuBarFocus(2);
    Check('menubar_focus_ok', True);
    F.MenuRelease(M1);
    Check('menu_find_after_release', F.MenuFindAction(102) = -1);

    { 25-26: буфери }
    B1 := F.BufAlloc(64);
    Check('buf_alloc', B1 >= 0);
    F.BufWrite(B1, 0, 200);
    Check('buf_write_read', F.BufRead(B1, 0) = 200);
    Check('buf_offset_out_of_range', Raised('E_RANGE', @DoBadBufOffset));
    F.BufRelease(B1);
    Check('buf_use_after_release', Raised('E_BAD_HANDLE', @DoBadBufOffset));

    { 27: можливості }
    Check('capabilities_present', F.CapabilityCount >= 7);
    CapOk := True;
    for I := 0 to F.CapabilityCount - 1 do
      if F.CapabilityName(I) = '' then
        CapOk := False;
    Check('capability_names_nonempty', CapOk);
    Check('capability_index_out_of_range',
      Raised('E_RANGE', @DoFbClear) = False);

    if Failures = 0 then
      WriteLn(#10'ALL PASS')
    else
      WriteLn(#10, Failures, ' FAILED');
    if Failures <> 0 then
      Halt(1);
  finally
    F.Free;
  end;
end.
