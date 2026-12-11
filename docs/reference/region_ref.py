#!/usr/bin/env python3
"""Еталонна реалізація алгебри областей (regions) — крок 1 до GUI wsm-os-lisp.

НАВІЩО. Специфікація в Apple-Lisa-CleanRoom.uk.md описує області як набір
горизонтальних смуг: Y + парна кількість X-координат (парність = «увімкнено»).
Цей файл доводить, що алгебра над такою структурою справді працює, ПЕРЕД тим
як писати її на Free Pascal.

Це не порт чийогось коду. Це реалізація за власним описом структури даних.

Запуск: python3 region_ref.py
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Iterable, List, Sequence, Tuple

Interval = Tuple[int, int]  # [початок, кінець)


def normalize(intervals: Iterable[Interval]) -> List[Interval]:
    """Сортує, зливає перекриття і ВИКИДАЄ порожні інтервали.

    Без цього кроку смуги накопичуються і малювання деградує квадратично —
    це головна пастка, описана в специфікації.
    """
    items = sorted((a, b) for a, b in intervals if a < b)
    merged: List[Interval] = []
    for start, end in items:
        if merged and start <= merged[-1][1]:
            merged[-1] = (merged[-1][0], max(merged[-1][1], end))
        else:
            merged.append((start, end))
    return merged


@dataclass
class Region:
    """Область як відсортований список смуг.

    bands: Y -> список інтервалів X. Смуги з однаковими інтервалами
    склеюються в діапазон рядків (y1..y2), інакше структура роздувається.
    """

    bands: List[Tuple[int, int, List[Interval]]] = field(default_factory=list)

    # ── побудова ──────────────────────────────────────────────────────────
    @classmethod
    def rect(cls, x1: int, y1: int, x2: int, y2: int) -> "Region":
        if x1 >= x2 or y1 >= y2:
            return cls([])
        return cls([(y1, y2, [(x1, x2)])])

    @classmethod
    def from_rows(cls, rows: Sequence[Tuple[int, Sequence[Interval]]]) -> "Region":
        """rows: [(y, intervals), ...] — по одному рядку на Y."""
        region = cls([])
        for y, intervals in rows:
            normalized = normalize(intervals)
            if normalized:
                region.bands.append((y, y + 1, normalized))
        return region.coalesce()

    # ── склеювання сусідніх смуг ──────────────────────────────────────────
    def coalesce(self) -> "Region":
        """Склеює сусідні Y з однаковими інтервалами в один діапазон.

        Це не оптимізація «на потім»: без склеювання вікно 1000 рядків
        дає 1000 записів замість одного.
        """
        merged: List[Tuple[int, int, List[Interval]]] = []
        for y1, y2, intervals in sorted(self.bands, key=lambda b: b[0]):
            if merged and merged[-1][2] == intervals and merged[-1][1] == y1:
                merged[-1] = (merged[-1][0], y2, intervals)
            else:
                merged.append((y1, y2, list(intervals)))
        return Region(merged)

    # ── перетворення у рядки (для малювання) ──────────────────────────────
    def rows(self) -> List[Tuple[int, List[Interval]]]:
        out: List[Tuple[int, List[Interval]]] = []
        for y1, y2, intervals in self.bands:
            for y in range(y1, y2):
                out.append((y, list(intervals)))
        return out

    def is_empty(self) -> bool:
        return not self.bands

    def area(self) -> int:
        return sum((y2 - y1) * sum(b - a for a, b in iv) for y1, y2, iv in self.bands)

    def bbox(self) -> Tuple[int, int, int, int] | None:
        if self.is_empty():
            return None
        x1 = min(iv[0][0] for _, _, iv in self.bands)
        x2 = max(iv[-1][1] for _, _, iv in self.bands)
        y1 = min(b[0] for b in self.bands)
        y2 = max(b[1] for b in self.bands)
        return (x1, y1, x2, y2)

    # ── алгебра ───────────────────────────────────────────────────────────
    def _all_y(self, other: "Region") -> List[int]:
        ys = set()
        for y1, y2, _ in self.bands:
            ys.update(range(y1, y2))
        for y1, y2, _ in other.bands:
            ys.update(range(y1, y2))
        return sorted(ys)

    def _row(self, y: int) -> List[Interval]:
        for y1, y2, intervals in self.bands:
            if y1 <= y < y2:
                return list(intervals)
        return []

    def union(self, other: "Region") -> "Region":
        rows = []
        for y in self._all_y(other):
            rows.append((y, normalize(self._row(y) + other._row(y))))
        return Region.from_rows(rows)

    def intersect(self, other: "Region") -> "Region":
        rows = []
        for y in self._all_y(other):
            left, right = self._row(y), other._row(y)
            out: List[Interval] = []
            i = j = 0
            while i < len(left) and j < len(right):
                start = max(left[i][0], right[j][0])
                end = min(left[i][1], right[j][1])
                if start < end:
                    out.append((start, end))
                if left[i][1] < right[j][1]:
                    i += 1
                else:
                    j += 1
            rows.append((y, normalize(out)))
        return Region.from_rows(rows)

    def difference(self, other: "Region") -> "Region":
        rows = []
        for y in self._all_y(other):
            left, right = self._row(y), other._row(y)
            out: List[Interval] = []
            for start, end in left:
                pieces = [(start, end)]
                for r_start, r_end in right:
                    next_pieces = []
                    for p_start, p_end in pieces:
                        if r_end <= p_start or r_start >= p_end:
                            next_pieces.append((p_start, p_end))
                            continue
                        if p_start < r_start:
                            next_pieces.append((p_start, r_start))
                        if r_end < p_end:
                            next_pieces.append((r_end, p_end))
                    pieces = next_pieces
                out.extend(pieces)
            rows.append((y, normalize(out)))
        return Region.from_rows(rows)

    # ── геометрія вікон ───────────────────────────────────────────────────
    def offset(self, dx: int, dy: int) -> "Region":
        return Region([(y1 + dy, y2 + dy,
                        [(a + dx, b + dx) for a, b in iv])
                       for y1, y2, iv in self.bands]).coalesce()

    def equals(self, other: "Region") -> bool:
        return self.coalesce().bands == other.coalesce().bands


# ── перевірки ─────────────────────────────────────────────────────────────

def test_rect_area() -> None:
    r = Region.rect(0, 0, 10, 5)
    assert r.area() == 50, r.area()
    assert r.bbox() == (0, 0, 10, 5)


def test_normalize_merges_overlaps() -> None:
    assert normalize([(0, 5), (3, 9), (10, 12)]) == [(0, 9), (10, 12)]


def test_normalize_drops_empty() -> None:
    assert normalize([(5, 5), (7, 3), (0, 2)]) == [(0, 2)]


def test_coalesce_collapses_identical_rows() -> None:
    """1000 однакових рядків мусять стати ОДНИМ записом."""
    rows = [(y, [(0, 10)]) for y in range(1000)]
    r = Region.from_rows(rows)
    assert len(r.bands) == 1, f"очікували 1 смугу, отримали {len(r.bands)}"
    assert r.bands[0][:2] == (0, 1000)
    assert r.area() == 10000


def test_union_of_adjacent_rects() -> None:
    a = Region.rect(0, 0, 10, 10)
    b = Region.rect(10, 0, 20, 10)
    u = a.union(b)
    assert u.area() == 200
    assert u.bbox() == (0, 0, 20, 10)
    assert len(u.bands) == 1, "сусідні прямокутники мусять злитися в одну смугу"


def test_union_of_overlapping_rects_counts_once() -> None:
    a = Region.rect(0, 0, 10, 10)
    b = Region.rect(5, 0, 15, 10)
    u = a.union(b)
    assert u.area() == 150, u.area()


def test_intersect_disjoint_is_empty() -> None:
    a = Region.rect(0, 0, 10, 10)
    b = Region.rect(20, 20, 30, 30)
    assert a.intersect(b).is_empty()


def test_intersect_partial() -> None:
    a = Region.rect(0, 0, 10, 10)
    b = Region.rect(5, 5, 15, 15)
    i = a.intersect(b)
    assert i.area() == 25
    assert i.bbox() == (5, 5, 10, 10)


def test_difference_removes_covered_part() -> None:
    a = Region.rect(0, 0, 10, 10)
    b = Region.rect(5, 0, 15, 10)
    d = a.difference(b)
    assert d.area() == 50, d.area()
    assert d.bbox() == (0, 0, 5, 10)


def test_difference_of_self_is_empty() -> None:
    a = Region.rect(0, 0, 10, 10)
    assert a.difference(a).is_empty()


def test_union_then_difference_restores() -> None:
    """(A ∪ B) − B == A − B — інваріант, який ловить помилки в алгебрі."""
    a = Region.rect(0, 0, 10, 10)
    b = Region.rect(3, 3, 7, 7)
    left = a.union(b).difference(b)
    right = a.difference(b)
    assert left.equals(right), "алгебра областей неузгоджена"


def test_hole_in_the_middle() -> None:
    """Вікно з діркою посередині — типовий випадок перекриття."""
    outer = Region.rect(0, 0, 10, 10)
    inner = Region.rect(4, 4, 6, 6)
    holed = outer.difference(inner)
    assert holed.area() == 100 - 4
    rows = dict(holed.rows())
    assert rows[4] == [(0, 4), (6, 10)], rows[4]
    assert rows[0] == [(0, 10)]


def test_offset_moves_whole_region() -> None:
    r = Region.rect(0, 0, 5, 5).offset(10, 20)
    assert r.bbox() == (10, 20, 15, 25)


def test_three_windows_overlap() -> None:
    """Три вікна: нижнє мусить перемалювати рівно те, що не закрили два верхні."""
    bottom = Region.rect(0, 0, 100, 100)
    mid = Region.rect(10, 10, 60, 60)
    top = Region.rect(40, 40, 90, 90)
    damaged = bottom.difference(mid).difference(top)
    covered = bottom.area() - damaged.area()
    # перекриття mid і top рахується ОДИН раз
    expected = mid.area() + top.area() - mid.intersect(top).area()
    assert covered == expected, f"{covered} != {expected}"


def main() -> int:
    tests = [v for k, v in sorted(globals().items())
             if k.startswith("test_") and callable(v)]
    for test in tests:
        test()
        print(f"PASS {test.__name__}")
    print(f"\n{len(tests)} tests passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
