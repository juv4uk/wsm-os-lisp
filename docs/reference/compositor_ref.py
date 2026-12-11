#!/usr/bin/env python3
"""Independent pixel oracle for the Pascal clean-room compositor.

The model intentionally works with per-pixel sets rather than the Pascal
region-band representation. This catches clipping/Z-order mistakes without
copying the production implementation.
"""

from __future__ import annotations

import random
from dataclasses import dataclass, field
from typing import Callable


Pixel = tuple[int, int]


@dataclass
class Window:
    ident: int
    rect: tuple[int, int, int, int]
    z: int
    dirty: set[Pixel] = field(default_factory=set)
    visible: bool = True


def rect_pixels(rect: tuple[int, int, int, int], width: int, height: int) -> set[Pixel]:
    x1, y1, x2, y2 = rect
    return {
        (x, y)
        for y in range(max(0, y1), min(height, y2))
        for x in range(max(0, x1), min(width, x2))
    }


def visible_pixels(window: Window, windows: list[Window], width: int, height: int) -> set[Pixel]:
    if not window.visible:
        return set()
    own = rect_pixels(window.rect, width, height)
    higher: set[Pixel] = set()
    for other in windows:
        if other.visible and other.z > window.z:
            higher |= rect_pixels(other.rect, width, height)
    return own - higher


def compose(
    canvas: dict[Pixel, int],
    windows: list[Window],
    desktop_damage: set[Pixel],
    width: int,
    height: int,
    paint: Callable[[int, Pixel], int],
) -> tuple[set[Pixel], dict[int, set[Pixel]]]:
    """Render desktop damage, then each visible layer in ascending Z-order."""
    screen = {(x, y) for y in range(height) for x in range(width)}
    desktop = desktop_damage & screen
    for pixel in desktop:
        canvas[pixel] = 0

    painted: set[Pixel] = set()
    retained: dict[int, set[Pixel]] = {}
    for window in sorted(windows, key=lambda item: item.z):
        visible = visible_pixels(window, windows, width, height)
        window_paint = ((window.dirty & visible) | (desktop & visible))
        for pixel in window_paint:
            canvas[pixel] = paint(window.ident, pixel)
        painted |= window_paint
        retained[window.ident] = window.dirty - visible
        window.dirty = set(retained[window.ident])

    return painted, retained


def full_reference(windows: list[Window], width: int, height: int,
                   paint: Callable[[int, Pixel], int]) -> dict[Pixel, int]:
    result = {(x, y): 0 for y in range(height) for x in range(width)}
    for window in sorted(windows, key=lambda item: item.z):
        for pixel in visible_pixels(window, windows, width, height):
            result[pixel] = paint(window.ident, pixel)
    return result


def test_overlapping_windows_match_full_redraw() -> None:
    rng = random.Random(0xC0A905)
    cases = 300
    for case in range(cases):
        width = rng.randint(1, 12)
        height = rng.randint(1, 9)
        count = rng.randint(0, 7)
        windows: list[Window] = []
        for ident in range(1, count + 1):
            x1 = rng.randint(-3, width + 1)
            y1 = rng.randint(-3, height + 1)
            x2 = rng.randint(x1, width + 3)
            y2 = rng.randint(y1, height + 3)
            windows.append(
                Window(ident, (x1, y1, x2, y2), z=ident,
                       dirty=rect_pixels((x1, y1, x2, y2), width, height))
            )

        colors = {window.ident: rng.randint(0, 1) for window in windows}
        paint = lambda ident, _pixel: colors[ident]
        stale = {(x, y): rng.randint(0, 1) for y in range(height) for x in range(width)}
        canvas = dict(stale)
        screen = set(canvas)
        compose(canvas, windows, screen, width, height, paint)
        expected = full_reference(windows, width, height, paint)
        assert canvas == expected, f"case {case}: incremental compose differs from full redraw"


def test_occluded_damage_is_retained_until_visible() -> None:
    windows = [
        Window(1, (0, 0, 6, 3), z=0, dirty={(x, y) for y in range(3) for x in range(6)}),
        Window(2, (0, 0, 6, 3), z=1, dirty={(x, y) for y in range(3) for x in range(6)}),
    ]
    paint = lambda ident, _pixel: 1 if ident == 1 else 0
    canvas = {(x, y): 1 for y in range(3) for x in range(6)}
    compose(canvas, windows, set(), 6, 3, paint)
    assert windows[0].dirty == {(x, y) for y in range(3) for x in range(6)}

    windows[1].visible = False
    # A real window manager records the old/new visible-region delta as damage.
    windows[0].dirty |= {(x, y) for y in range(3) for x in range(6)}
    compose(canvas, windows, set(), 6, 3, paint)
    assert all(canvas[(x, y)] == 1 for y in range(3) for x in range(6))


def test_desktop_damage_clears_before_visible_windows_redraw() -> None:
    windows = [Window(7, (0, 0, 4, 1), z=0, dirty=set())]
    paint = lambda _ident, _pixel: 1
    canvas = {(x, 0): 0 for x in range(6)}
    compose(canvas, windows, {(1, 0), (2, 0)}, 6, 1, paint)
    assert [canvas[(x, 0)] for x in range(6)] == [0, 1, 1, 0, 0, 0]


def test_damage_does_not_escape_clip() -> None:
    windows = [Window(3, (1, 0, 3, 1), z=0, dirty={(1, 0), (2, 0)})]
    canvas = {(x, 0): 0 for x in range(5)}
    painted, _ = compose(canvas, windows, set(), 5, 1, lambda _i, _p: 1)
    assert painted == {(1, 0), (2, 0)}
    assert [canvas[(x, 0)] for x in range(5)] == [0, 1, 1, 0, 0]


def test_random_partial_damage_matches_local_reference() -> None:
    rng = random.Random(0x51A7)
    for case in range(250):
        width = rng.randint(2, 14)
        height = rng.randint(1, 8)
        windows: list[Window] = []
        for ident in range(1, rng.randint(2, 7)):
            x1 = rng.randint(-2, width - 1)
            y1 = rng.randint(-2, height - 1)
            x2 = rng.randint(x1 + 1, width + 2)
            y2 = rng.randint(y1 + 1, height + 2)
            windows.append(Window(ident, (x1, y1, x2, y2), ident))
        colors = {window.ident: rng.randint(0, 1) for window in windows}
        paint = lambda ident, _pixel: colors[ident]
        canvas = {(x, y): 0 for y in range(height) for x in range(width)}
        screen = set(canvas)
        for window in windows:
            window.dirty = rect_pixels(window.rect, width, height)
        compose(canvas, windows, screen, width, height, paint)
        assert canvas == full_reference(windows, width, height, paint), f"initial {case}"

        if not windows:
            continue
        selected = rng.choice(windows)
        colors[selected.ident] ^= 1
        x1, y1, x2, y2 = selected.rect
        invalid = rect_pixels(
            (x1, y1, min(x2, x1 + rng.randint(1, 3)),
             min(y2, y1 + rng.randint(1, 2))),
            width, height,
        )
        selected.dirty |= invalid
        before = dict(canvas)
        painted, _ = compose(canvas, windows, set(), width, height, paint)
        expected = dict(before)
        expected_visible = invalid & visible_pixels(selected, windows, width, height)
        for pixel in expected_visible:
            expected[pixel] = colors[selected.ident]
        assert painted == expected_visible, f"damage coverage {case}"
        assert canvas == expected, f"damage escaped or missed pixels {case}"


def main() -> int:
    tests = (
        test_overlapping_windows_match_full_redraw,
        test_occluded_damage_is_retained_until_visible,
        test_desktop_damage_clears_before_visible_windows_redraw,
        test_damage_does_not_escape_clip,
        test_random_partial_damage_matches_local_reference,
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
    print("5 compositor reference tests passed (550 deterministic scenarios)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
