#!/usr/bin/env python3
"""Independent reference for View pointer-capture -> window drag -> redraw."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Callable


Pixel = tuple[int, int]
Rect = tuple[int, int, int, int]


def pixels(rect: Rect) -> set[Pixel]:
    x1, y1, x2, y2 = rect
    return {(x, y) for y in range(y1, y2) for x in range(x1, x2)}


@dataclass
class Window:
    ident: int
    frame: Rect
    z: int
    dirty: set[Pixel]


class Drag:
    def __init__(self, window: Window, handle: int):
        self.window = window
        self.handle = handle
        self.active = False
        self.pointer_start = (0, 0)
        self.frame_start = window.frame

    def pointer_down(self, hit_path: list[int], x: int, y: int) -> bool:
        if self.active or self.handle not in hit_path:
            return False
        self.active = True
        self.pointer_start = (x, y)
        self.frame_start = self.window.frame
        return True

    def pointer_move(self, x: int, y: int) -> None:
        if not self.active:
            return
        dx, dy = x - self.pointer_start[0], y - self.pointer_start[1]
        x1, y1, x2, y2 = self.frame_start
        new_frame = (x1 + dx, y1 + dy, x2 + dx, y2 + dy)
        old = pixels(self.window.frame)
        new = pixels(new_frame)
        self.window.dirty |= new
        self.window.dirty |= old - new
        self.window.frame = new_frame

    def pointer_up(self) -> None:
        self.active = False

    def pointer_cancel(self) -> None:
        if self.active:
            self.pointer_move(*self.pointer_start)
            self.window.frame = self.frame_start
        self.active = False


def compose(windows: list[Window], width: int, height: int,
            paint: Callable[[int], int]) -> dict[Pixel, int]:
    canvas = {(x, y): 0 for y in range(height) for x in range(width)}
    for window in sorted(windows, key=lambda w: w.z):
        frame = pixels(window.frame)
        for pixel in frame:
            if 0 <= pixel[0] < width and 0 <= pixel[1] < height:
                canvas[pixel] = paint(window.ident)
    return canvas


def compose_incremental(canvas: dict[Pixel, int], windows: list[Window],
                        damage: set[Pixel], width: int, height: int,
                        paint: Callable[[int], int]) -> dict[Pixel, int]:
    ordered = sorted(windows, key=lambda w: w.z, reverse=True)
    for x, y in damage:
        if not (0 <= x < width and 0 <= y < height):
            continue
        color = 0
        for window in ordered:
            if (x, y) in pixels(window.frame):
                color = paint(window.ident)
                break
        canvas[(x, y)] = color
    return canvas


def test_drag_uses_pointer_delta_and_keeps_frame_size() -> None:
    window = Window(2, (10, 10, 30, 20), 1, set())
    drag = Drag(window, handle=11)
    assert drag.pointer_down([12, 11, 10], 12, 12)
    drag.pointer_move(17, 16)
    assert window.frame == (15, 14, 35, 24)
    assert drag.active
    drag.pointer_up()
    assert not drag.active


def test_drag_damage_covers_old_and_new_frames() -> None:
    old = (10, 10, 30, 20)
    window = Window(2, old, 1, set())
    drag = Drag(window, handle=11)
    drag.pointer_down([11, 10], 12, 12)
    drag.pointer_move(17, 16)
    expected = pixels(old) | pixels((15, 14, 35, 24))
    assert window.dirty == expected


def test_compositor_redraw_after_drag_matches_full_scene() -> None:
    bottom = Window(1, (0, 0, 50, 30), 0, set())
    top = Window(2, (10, 10, 30, 20), 1, set())
    windows = [bottom, top]
    drag = Drag(top, handle=11)
    before = compose(windows, 50, 30, lambda ident: 1 if ident == 2 else 0)
    assert before[(12, 12)] == 1
    drag.pointer_down([11, 10], 12, 12)
    drag.pointer_move(17, 16)
    incremental = compose_incremental(
        dict(before), windows, set(top.dirty), 50, 30,
        lambda ident: 1 if ident == 2 else 0,
    )
    expected = compose(windows, 50, 30, lambda ident: 1 if ident == 2 else 0)
    assert incremental[(16, 15)] == 1
    assert incremental[(12, 12)] == 0
    assert incremental == expected


def test_pointer_cancel_restores_original_frame_and_redraw() -> None:
    bottom = Window(1, (0, 0, 50, 30), 0, set())
    top = Window(2, (10, 10, 30, 20), 1, set())
    windows = [bottom, top]
    drag = Drag(top, handle=11)
    original = top.frame
    drag.pointer_down([11, 10], 12, 12)
    before = compose(windows, 50, 30, lambda ident: 1 if ident == 2 else 0)
    drag.pointer_move(25, 22)
    drag.pointer_cancel()
    assert top.frame == original
    assert not drag.active
    incremental = compose_incremental(
        dict(before), windows, set(top.dirty), 50, 30,
        lambda ident: 1 if ident == 2 else 0,
    )
    expected = compose(windows, 50, 30, lambda ident: 1 if ident == 2 else 0)
    assert incremental == expected
    assert incremental[(12, 12)] == 1
    assert incremental[(25, 22)] == 0


def main() -> int:
    tests = (
        test_drag_uses_pointer_delta_and_keeps_frame_size,
        test_drag_damage_covers_old_and_new_frames,
        test_compositor_redraw_after_drag_matches_full_scene,
        test_pointer_cancel_restores_original_frame_and_redraw,
    )
    failed = 0
    for test in tests:
        try:
            test()
        except Exception as exc:
            failed += 1
            print(f"FAIL {test.__name__}: {exc}")
        else:
            print(f"PASS {test.__name__}")
    if failed:
        return 1
    print("4 window-drag reference tests passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
