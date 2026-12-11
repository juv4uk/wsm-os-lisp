program test_gop_surface;

{$mode objfpc}{$H+}{$J-}

uses
  wsm.gop_surface;

type
  TBytes64 = array[0..63] of Byte;

var
  Buffer: TBytes64;
  Surface: TWsmGopSurface;
  Color: TWsmGopColor;
  Failures: LongInt;
  Tests: LongInt;

procedure Check(const Name: string; Condition: Boolean);
begin
  Inc(Tests);
  if Condition then
    WriteLn('PASS ', Name)
  else
  begin
    WriteLn('FAIL ', Name);
    Inc(Failures);
  end;
end;

procedure ResetBuffer(Value: Byte);
var
  I: LongInt;
begin
  for I := Low(Buffer) to High(Buffer) do
    Buffer[I] := Value;
end;

procedure SetColor(Red, Green, Blue: Byte);
begin
  Color.Red := Red;
  Color.Green := Green;
  Color.Blue := Blue;
end;

procedure TestRgb32HonorsStride;
begin
  ResetBuffer($AA);
  Check('init_rgb32_stride',
    WsmGopSurfaceInit(Surface, @Buffer[0], 32, 3, 2, 4, 4,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_OK);
  SetColor($11, $22, $33);
  Check('put_rgb32_pixel', WsmGopSurfacePutPixel(Surface, 2, 1, Color));
  Check('rgb32_red', Buffer[24] = $11);
  Check('rgb32_green', Buffer[25] = $22);
  Check('rgb32_blue', Buffer[26] = $33);
  Check('rgb32_reserved_zero', Buffer[27] = 0);
  Check('stride_padding_untouched',
    (Buffer[28] = $AA) and (Buffer[31] = $AA));
end;

procedure TestBgr24;
begin
  ResetBuffer($AA);
  Check('init_bgr24',
    WsmGopSurfaceInit(Surface, @Buffer[0], 12, 2, 1, 4, 3,
      WSM_GOP_PIXEL_BGR) = WSM_GOP_STATUS_OK);
  SetColor($12, $34, $56);
  Check('put_bgr24_pixel', WsmGopSurfacePutPixel(Surface, 1, 0, Color));
  Check('bgr24_blue_first',
    (Buffer[3] = $56) and (Buffer[4] = $34) and (Buffer[5] = $12));
  Check('bgr24_padding_untouched',
    (Buffer[6] = $AA) and (Buffer[11] = $AA));
end;

procedure TestClipAndHalfOpenSpan;
var
  Count: QWord;
begin
  ResetBuffer(0);
  Check('init_clip_surface',
    WsmGopSurfaceInit(Surface, @Buffer[0], 32, 4, 2, 4, 4,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_OK);
  WsmGopSurfaceSetClip(Surface, 1, 1, 3, 2);
  SetColor($F0, $A0, $50);
  Count := WsmGopSurfaceFillSpan(Surface, -5, 5, 1, Color);
  Check('span_count_clipped', Count = 2);
  Check('left_outside_untouched',
    (Buffer[16] = 0) and (Buffer[17] = 0) and (Buffer[18] = 0));
  Check('first_inside_written',
    (Buffer[20] = $F0) and (Buffer[21] = $A0) and (Buffer[22] = $50));
  Check('second_inside_written',
    (Buffer[24] = $F0) and (Buffer[28] = 0));
  Check('other_row_untouched', Buffer[4] = 0);
end;

procedure TestFillRect;
var
  Count: QWord;
begin
  ResetBuffer(0);
  Check('init_rect_surface',
    WsmGopSurfaceInit(Surface, @Buffer[0], 64, 4, 3, 4, 4,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_OK);
  SetColor(1, 2, 3);
  Count := WsmGopSurfaceFillRect(Surface, 1, 1, 4, 3, Color);
  Check('rect_area_count', Count = 6);
  Check('rect_top_left', (Buffer[20] = 1) and (Buffer[21] = 2));
  Check('rect_bottom_right',
    (Buffer[44] = 1) and (Buffer[45] = 2) and (Buffer[46] = 3));
  Check('rect_outside_untouched',
    (Buffer[16] = 0) and (Buffer[12] = 0));
end;

procedure TestInvalidDescriptorsFailClosed;
begin
  ResetBuffer($CC);
  Check('reject_null_buffer',
    WsmGopSurfaceInit(Surface, nil, 32, 2, 2, 2, 4,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_NULL_BUFFER);
  Check('null_buffer_disables_surface', Surface.Ready = 0);

  Check('reject_zero_geometry',
    WsmGopSurfaceInit(Surface, @Buffer[0], 32, 0, 2, 2, 4,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_BAD_GEOMETRY);
  Check('reject_short_stride',
    WsmGopSurfaceInit(Surface, @Buffer[0], 32, 3, 2, 2, 4,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_BAD_GEOMETRY);
  Check('reject_unsupported_bpp',
    WsmGopSurfaceInit(Surface, @Buffer[0], 32, 2, 2, 2, 2,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_UNSUPPORTED_FORMAT);
  Check('reject_unknown_pixel_format',
    WsmGopSurfaceInit(Surface, @Buffer[0], 32, 2, 2, 2, 4,
      2) = WSM_GOP_STATUS_UNSUPPORTED_FORMAT);
  Check('reject_short_backing_buffer',
    WsmGopSurfaceInit(Surface, @Buffer[0], 8, 2, 2, 2, 4,
      WSM_GOP_PIXEL_RGB) = WSM_GOP_STATUS_SHORT_BUFFER);
  Check('invalid_descriptor_disables_surface', Surface.Ready = 0);
end;

procedure TestOverflowFailsClosed;
begin
  Check('reject_pitch_overflow',
    WsmGopSurfaceInit(Surface, @Buffer[0], High(QWord), 1, 1,
      High(QWord), 4, WSM_GOP_PIXEL_RGB) =
      WSM_GOP_STATUS_ADDRESS_OVERFLOW);
  Check('overflow_disables_surface', Surface.Ready = 0);
end;

begin
  Failures := 0;
  Tests := 0;
  WriteLn('wsm.gop_surface: borrowed GOP memory surface');
  TestRgb32HonorsStride;
  TestBgr24;
  TestClipAndHalfOpenSpan;
  TestFillRect;
  TestInvalidDescriptorsFailClosed;
  TestOverflowFailsClosed;
  WriteLn(Tests, ' tests, ', Failures, ' failures');
  if Failures <> 0 then
    Halt(1);
end.
