#!/usr/bin/env python3
"""Independent pixel/event oracle for the Pascal View tree.

Geometry is evaluated as Python sets of pixels, not Pascal TRect/TRehion
operations. Event bubbling and pointer/focus state are modeled separately.
"""

from __future__ import annotations

import random
from dataclasses import dataclass, field
from typing import Callable


@dataclass
class Window:
    ident: int
    rect: tuple[int, int, int, int]
    z: int
    visible: bool = True


@dataclass
class View:
    ident: int
    window: int
    bounds: tuple[int, int, int, int]
    parent: int | None = None
    visible: bool = True
    enabled: bool = True
    focusable: bool = False


@dataclass
class Event:
    kind: str
    x: int = 0
    y: int = 0
    key: int = 0


@dataclass
class Response:
    stop: bool = False
    capture: bool = False
    release: bool = False
    focus: bool = False
    prevent_focus: bool = False


@dataclass
class ViewTree:
    nodes: list[View] = field(default_factory=list)
    focus: int | None = None
    capture: int | None = None

    def get(self, ident: int) -> View | None:
        return next((n for n in self.nodes if n.ident == ident), None)

    def add_root(self, window: int, view: View) -> bool:
        if self.get(view.ident) or view.parent is not None:
            return False
        if any(n.parent is None and n.window == window for n in self.nodes):
            return False
        view.window = window
        self.nodes.append(view)
        return True

    def add_child(self, parent: int, view: View) -> bool:
        p = self.get(parent)
        if not p or self.get(view.ident):
            return False
        view.parent = parent
        view.window = p.window
        self.nodes.append(view)
        return True

    def descendants(self, ident: int) -> set[int]:
        found = {ident}
        changed = True
        while changed:
            changed = False
            for node in self.nodes:
                if node.parent in found and node.ident not in found:
                    found.add(node.ident)
                    changed = True
        return found

    def remove(self, ident: int) -> bool:
        if not self.get(ident):
            return False
        removed = self.descendants(ident)
        self.nodes = [n for n in self.nodes if n.ident not in removed]
        if self.focus in removed:
            self.focus = None
        if self.capture in removed:
            self.capture = None
        return True

    def set_visible(self, ident: int, value: bool) -> bool:
        node = self.get(ident)
        if not node:
            return False
        node.visible = value
        if not value:
            hidden = self.descendants(ident)
            if self.focus in hidden:
                self.focus = None
            if self.capture in hidden:
                self.capture = None
        return True

    def set_enabled(self, ident: int, value: bool) -> bool:
        node = self.get(ident)
        if not node:
            return False
        node.enabled = value
        if not value:
            disabled = self.descendants(ident)
            if self.focus in disabled:
                self.focus = None
            if self.capture in disabled:
                self.capture = None
        return True

    def set_focusable(self, ident: int, value: bool) -> bool:
        node = self.get(ident)
        if not node:
            return False
        node.focusable = value
        if not value and self.focus == ident:
            self.focus = None
        return True

    def _absolute(self, ident: int, windows: list[Window]) -> tuple[set[tuple[int, int]], bool]:
        node = self.get(ident)
        if not node or not node.visible:
            return set(), False
        window = next((w for w in windows if w.ident == node.window and w.visible), None)
        if not window:
            return set(), False
        if node.parent is None:
            base_x, base_y = window.rect[0], window.rect[1]
            parent_clip = pixels(window.rect)
            ancestor_enabled = True
        else:
            parent = self.get(node.parent)
            if not parent:
                return set(), False
            parent_pixels, ancestor_enabled = self._absolute(node.parent, windows)
            parent_abs = self._absolute_rect(node.parent, windows)
            if parent_abs is None:
                return set(), False
            base_x, base_y = parent_abs[0], parent_abs[1]
            parent_clip = parent_pixels
        x1, y1, x2, y2 = node.bounds
        absolute = (base_x + x1, base_y + y1, base_x + x2, base_y + y2)
        visible_pixels = pixels(absolute) & parent_clip & pixels(window.rect)
        return visible_pixels, ancestor_enabled and node.enabled

    def _absolute_rect(self, ident: int, windows: list[Window]) -> tuple[int, int, int, int] | None:
        node = self.get(ident)
        if not node or not node.visible:
            return None
        window = next((w for w in windows if w.ident == node.window and w.visible), None)
        if not window:
            return None
        if node.parent is None:
            base_x, base_y = window.rect[0], window.rect[1]
        else:
            parent_rect = self._absolute_rect(node.parent, windows)
            if parent_rect is None:
                return None
            base_x, base_y = parent_rect[0], parent_rect[1]
        x1, y1, x2, y2 = node.bounds
        return base_x + x1, base_y + y1, base_x + x2, base_y + y2

    def hit(self, windows: list[Window], x: int, y: int) -> int | None:
        ordered = sorted((w for w in windows if w.visible), key=lambda w: w.z, reverse=True)
        for index, window in enumerate(ordered):
            if not contains(window.rect, x, y):
                continue
            # A higher visible window blocks all lower windows at this point,
            # even when its own view tree has no child at that coordinate.
            if any(contains(higher.rect, x, y) for higher in ordered[:index]):
                continue
            roots = [n for n in self.nodes if n.parent is None and n.window == window.ident]
            for root in reversed(roots):
                hit = self._hit_node(root.ident, windows, x, y)
                if hit is not None:
                    return hit
            return None
        return None

    def _hit_node(self, ident: int, windows: list[Window], x: int, y: int) -> int | None:
        node = self.get(ident)
        if not node or not node.enabled:
            return None
        visible, enabled = self._absolute(ident, windows)
        if not enabled or (x, y) not in visible:
            return None
        children = [n for n in self.nodes if n.parent == ident]
        for child in reversed(children):
            hit = self._hit_node(child.ident, windows, x, y)
            if hit is not None:
                return hit
        return ident

    def bubble(self, target: int | None) -> list[int]:
        path = []
        while target is not None:
            node = self.get(target)
            if not node:
                break
            path.append(target)
            target = node.parent
        return path

    def dispatch(
        self,
        windows: list[Window],
        event: Event,
        handler: Callable[[int, Event], Response] | None = None,
    ) -> dict:
        hit = self.hit(windows, event.x, event.y) if event.kind.startswith("pointer") else None
        if self.focus is not None:
            node = self.get(self.focus)
            active = node and node.visible and node.enabled and node.focusable
            if not active:
                self.focus = None
        if self.capture is not None:
            node = self.get(self.capture)
            if not node or not node.visible or not node.enabled:
                self.capture = None

        if event.kind == "pointer-down":
            target = hit
        elif event.kind in ("pointer-move", "pointer-up", "pointer-cancel"):
            target = self.capture if self.capture is not None else hit
        elif event.kind.startswith("key-"):
            target = self.focus
        else:
            target = self.focus

        path = self.bubble(target)
        old_focus = self.focus
        focus_candidate = None
        focus_requested = False
        focus_prevented = False
        was_captured = self.capture is not None
        stopped = False
        if handler:
            for ident in path:
                response = handler(ident, event)
                if response.capture and event.kind in ("pointer-down", "pointer-move"):
                    self.capture = ident
                if response.release and self.capture == ident:
                    self.capture = None
                if response.focus:
                    focus_requested = True
                    focus_candidate = ident
                if response.prevent_focus:
                    focus_prevented = True
                if response.stop:
                    stopped = True
                    break

        if event.kind == "pointer-down":
            if focus_requested:
                new_focus = focus_candidate
            elif focus_prevented:
                new_focus = self.focus
            else:
                new_focus = next((i for i in path if (n := self.get(i)) and n.focusable and n.enabled and n.visible), None)
            if new_focus is not None:
                n = self.get(new_focus)
                if not n or not n.visible or not n.enabled or not n.focusable:
                    new_focus = None
            self.focus = new_focus

        if event.kind in ("pointer-up", "pointer-cancel") and was_captured:
            self.capture = None

        focus_events = []
        if old_focus != self.focus:
            if old_focus is not None:
                focus_events.extend(("focus-out", i) for i in self.bubble(old_focus))
            if self.focus is not None:
                focus_events.extend(("focus-in", i) for i in self.bubble(self.focus))
            if handler:
                for kind, ident in focus_events:
                    handler(ident, Event(kind, event.x, event.y, event.key))

        return {
            "hit": hit,
            "target": target,
            "path": path,
            "focus_before": old_focus,
            "focus_after": self.focus,
            "capture": self.capture,
            "stopped": stopped,
            "focus_events": focus_events,
        }


def contains(rect: tuple[int, int, int, int], x: int, y: int) -> bool:
    return rect[0] <= x < rect[2] and rect[1] <= y < rect[3]


def pixels(rect: tuple[int, int, int, int]) -> set[tuple[int, int]]:
    x1, y1, x2, y2 = rect
    return {(x, y) for y in range(y1, y2) for x in range(x1, x2)}


def test_parent_clipping_and_deepest_hit() -> None:
    windows = [Window(1, (10, 20, 50, 60), 0)]
    tree = ViewTree()
    assert tree.add_root(1, View(1, 1, (0, 0, 30, 30)))
    assert tree.add_child(1, View(2, 1, (5, 5, 25, 25), focusable=True))
    assert tree.add_child(2, View(3, 1, (10, 10, 28, 28), focusable=True))
    assert tree.hit(windows, 27, 37) == 3
    assert tree.hit(windows, 18, 28) == 2  # child, outside grandchild
    assert tree.hit(windows, 42, 48) is None  # outside root


def test_window_occlusion_and_sibling_z_order() -> None:
    windows = [Window(1, (0, 0, 12, 8), 0), Window(2, (4, 0, 10, 8), 1)]
    tree = ViewTree()
    tree.add_root(1, View(10, 1, (0, 0, 12, 8)))
    tree.add_root(2, View(20, 2, (0, 0, 6, 8)))
    tree.add_child(10, View(11, 1, (0, 0, 6, 8)))
    tree.add_child(10, View(12, 1, (2, 0, 9, 8)))
    assert tree.hit(windows, 5, 2) == 20
    assert tree.hit(windows, 1, 2) == 11
    assert tree.hit(windows, 3, 2) == 12  # later sibling is topmost


def test_bubbling_stop_and_focus_key_route() -> None:
    windows = [Window(1, (0, 0, 20, 20), 0)]
    tree = ViewTree()
    tree.add_root(1, View(1, 1, (0, 0, 20, 20)))
    tree.add_child(1, View(2, 1, (2, 2, 18, 18)))
    tree.add_child(2, View(3, 1, (2, 2, 10, 10), focusable=True))
    seen: list[int] = []

    def handler(ident: int, event: Event) -> Response:
        if event.kind.startswith("focus-"):
            return Response()
        seen.append(ident)
        return Response(stop=(event.kind == "pointer-down" and ident == 2))

    route = tree.dispatch(windows, Event("pointer-down", 5, 5), handler)
    assert route["path"] == [3, 2, 1]
    assert route["stopped"] and seen == [3, 2]
    assert tree.focus == 3

    seen.clear()
    route = tree.dispatch(windows, Event("key-down", key=13), handler)
    assert route["target"] == 3 and route["path"] == [3, 2, 1]
    assert seen == [3, 2, 1]


def test_pointer_capture_routes_outside_and_cancel_releases() -> None:
    windows = [Window(1, (0, 0, 30, 20), 0)]
    tree = ViewTree()
    tree.add_root(1, View(1, 1, (0, 0, 30, 20)))
    tree.add_child(1, View(2, 1, (2, 2, 8, 8)))
    tree.add_child(1, View(3, 1, (12, 2, 20, 8)))

    def capture(ident: int, event: Event) -> Response:
        return Response(capture=(ident == 2 and event.kind == "pointer-down"))

    down = tree.dispatch(windows, Event("pointer-down", 4, 4), capture)
    assert down["target"] == 2 and tree.capture == 2
    move = tree.dispatch(windows, Event("pointer-move", 15, 4))
    assert move["hit"] == 3 and move["target"] == 2
    cancel = tree.dispatch(windows, Event("pointer-cancel", 28, 18))
    assert cancel["target"] == 2 and tree.capture is None


def test_focus_changes_notify_old_and_new_paths() -> None:
    windows = [Window(1, (0, 0, 20, 10), 0)]
    tree = ViewTree()
    tree.add_root(1, View(1, 1, (0, 0, 20, 10)))
    tree.add_child(1, View(2, 1, (0, 0, 8, 10), focusable=True))
    tree.add_child(1, View(3, 1, (10, 0, 18, 10), focusable=True))
    seen: list[tuple[str, int]] = []

    def handler(ident: int, event: Event) -> Response:
        if event.kind.startswith("focus-"):
            seen.append((event.kind, ident))
        return Response()

    tree.dispatch(windows, Event("pointer-down", 2, 2), handler)
    assert tree.focus == 2
    tree.dispatch(windows, Event("pointer-down", 12, 2), handler)
    assert tree.focus == 3
    assert seen == [("focus-in", 2), ("focus-in", 1), ("focus-out", 2),
                    ("focus-out", 1), ("focus-in", 3), ("focus-in", 1)]


def test_hidden_or_removed_subtree_clears_focus_and_capture() -> None:
    windows = [Window(1, (0, 0, 20, 20), 0)]
    tree = ViewTree()
    tree.add_root(1, View(1, 1, (0, 0, 20, 20)))
    tree.add_child(1, View(2, 1, (1, 1, 19, 19), focusable=True))
    tree.focus = tree.capture = 2
    assert tree.set_visible(1, False)
    assert tree.focus is None and tree.capture is None
    assert tree.set_visible(1, True)
    tree.focus = tree.capture = 2
    assert tree.remove(1)
    assert tree.nodes == [] and tree.focus is None and tree.capture is None


def test_random_nested_hit_test_matches_pixel_model() -> None:
    rng = random.Random(0x71E7)
    checked = 0
    for case in range(250):
        width, height = rng.randint(4, 16), rng.randint(4, 12)
        windows = [Window(1, (0, 0, width, height), 0)]
        tree = ViewTree()
        tree.add_root(1, View(1, 1, (0, 0, width, height)))
        next_id = 2
        parent_ids = [1]
        for _ in range(rng.randint(1, 8)):
            parent = rng.choice(parent_ids)
            parent_node = tree.get(parent)
            assert parent_node
            pw = parent_node.bounds[2] - parent_node.bounds[0]
            ph = parent_node.bounds[3] - parent_node.bounds[1]
            x1, y1 = rng.randint(-1, max(0, pw - 1)), rng.randint(-1, max(0, ph - 1))
            x2, y2 = rng.randint(x1 + 1, pw + 1), rng.randint(y1 + 1, ph + 1)
            tree.add_child(parent, View(next_id, 1, (x1, y1, x2, y2),
                                        visible=rng.random() > 0.08,
                                        enabled=rng.random() > 0.05))
            parent_ids.append(next_id)
            next_id += 1

        def reference_absolute(node_id: int) -> tuple[int, int, int, int] | None:
            node = tree.get(node_id)
            if not node or not node.visible:
                return None
            window = windows[0]
            if node.parent is None:
                bx, by = window.rect[0], window.rect[1]
            else:
                parent_rect = reference_absolute(node.parent)
                if parent_rect is None:
                    return None
                bx, by = parent_rect[0], parent_rect[1]
            x1, y1, x2, y2 = node.bounds
            return bx + x1, by + y1, bx + x2, by + y2

        def reference_node(node_id: int, x: int, y: int) -> int | None:
            node = tree.get(node_id)
            rect = reference_absolute(node_id)
            if not node or not node.enabled or rect is None or not contains(rect, x, y):
                return None
            parent_id = node.parent
            while parent_id is not None:
                parent = tree.get(parent_id)
                parent_rect = reference_absolute(parent_id)
                if not parent or not parent.visible or not parent.enabled or parent_rect is None or not contains(parent_rect, x, y):
                    return None
                parent_id = parent.parent
            for child in reversed([n for n in tree.nodes if n.parent == node_id]):
                found = reference_node(child.ident, x, y)
                if found is not None:
                    return found
            return node_id

        for y in range(height):
            for x in range(width):
                roots = [n for n in tree.nodes if n.parent is None]
                expected = None
                for root in reversed(roots):
                    found = reference_node(root.ident, x, y)
                    if found is not None:
                        expected = found
                        break
                actual = tree.hit(windows, x, y)
                assert actual == expected, (
                    f"case={case} pixel=({x},{y}) actual={actual} expected={expected}"
                )
                checked += 1
    print(f"random pixel oracle compared {checked} points")
    assert checked > 10_000


def main() -> int:
    tests = (
        test_parent_clipping_and_deepest_hit,
        test_window_occlusion_and_sibling_z_order,
        test_bubbling_stop_and_focus_key_route,
        test_pointer_capture_routes_outside_and_cancel_releases,
        test_focus_changes_notify_old_and_new_paths,
        test_hidden_or_removed_subtree_clears_focus_and_capture,
        test_random_nested_hit_test_matches_pixel_model,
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
    print("7 View tree reference tests passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
