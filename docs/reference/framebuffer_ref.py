#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
framebuffer_ref.py — еталонна (clean-room) реалізація кадрового буфера
для монохромного екрана з малюванням горизонтальними відрізками (span)
у межах поточного регіону відсікання.

Написано з опису структури даних, БЕЗ будь-якого коду Apple
(QuickDraw / MacPaint / Inside Macintosh).

МОДЕЛЬ ДАНИХ
------------
* Буфер: лінійний масив байтів, width x height, 1 біт на піксель.
* Один байт = 8 пікселів по горизонталі.
* Рядок вирівняний по байту: rowBytes = (width + 7) // 8.
* Порядок бітів у байті: старший біт (0x80) — найлівіший піксель.
  Це узгоджено з тим, як регіон описує інтервали X зліва направо.
* Піксель (x, y) лежить у байті y * rowBytes + x // 8,
  біт (7 - x % 8).

РЕГІОН ВІДСІКАННЯ
-----------------
Регіон — список смуг (band): кожна смуга = рядок Y + список інтервалів X
у піввідкритому вигляді [x1, x2). Та сама структура, що в uregion.
Порожній список смуг = порожній регіон (нічого не малюється).
Регіон None (не заданий) трактується як "весь екран".

ГАРАНТІЇ
--------
* Жодна операція не кидає винятків через координати поза екраном —
  усе обрізається.
* Малювання за межами регіону відсікання не змінює жодного біта.
* fill_span/fill_rect/invert_span працюють побайтово (маска на межових
  байтах, повні байти — однією операцією), а не піксель за пікселем.

Запуск: python3 framebuffer_ref.py
"""

ROW_BITS = 8


# ---------------------------------------------------------------------------
# Допоміжні функції для байтів і рядків
# ---------------------------------------------------------------------------

def row_bytes_for(width):
    """Скільки байтів займає один рядок буфера заданої ширини (вирівнювання по байту)."""
    if width <= 0:
        return 0
    # Python integers do not overflow; this also models the Pascal Int64
    # intermediate used before narrowing the result to the target ABI width.
    return (int(width) + 7) // 8


def pixel_mask(lo, hi):
    """Маска байта для пікселів зі зсувами lo..hi-1 усередині байта.

    Гарантує: 0 <= lo < hi <= 8; старший біт відповідає лівішому пікселю.
    pixel_mask(0, 8) == 0xFF, pixel_mask(0, 1) == 0x80, pixel_mask(7, 8) == 0x01.
    """
    if lo < 0:
        lo = 0
    if hi > ROW_BITS:
        hi = ROW_BITS
    if lo >= hi:
        return 0
    return ((1 << (ROW_BITS - lo)) - 1) & ~((1 << (ROW_BITS - hi)) - 1) & 0xFF


def bit_for_x(x):
    """Номер біта в байті для координати x (старший біт — лівий піксель)."""
    return ROW_BITS - 1 - (x % ROW_BITS)


# ---------------------------------------------------------------------------
# Регіон: список смуг (Y, список інтервалів X)
# ---------------------------------------------------------------------------

def make_region(bands=None):
    """Створити регіон зі списку смуг [(y, [(x1, x2), ...]), ...].

    Гарантує: повертає новий незалежний список; вхідні дані не змінюються.
    """
    out = []
    for y, spans in (bands or []):
        out.append((int(y), [(int(a), int(b)) for a, b in spans]))
    return out


def rect_region(x1, y1, x2, y2):
    """Зручний конструктор: регіон-прямокутник [x1,x2) x [y1,y2)."""
    bands = []
    for y in range(y1, y2):
        bands.append((y, [(x1, x2)]))
    return make_region(bands)


def region_spans_for_row(region, y):
    """Повернути об'єднання інтервалів [x1,x2) регіону для рядка y.

    Смуги з однаковим Y можуть надійти окремо, а інтервали можуть
    перекриватися або торкатися. Регіон є множиною пікселів, тому
    жодна точка не повинна оброблятися більше одного разу.
    """
    source = []
    for by, spans in region:
        if by == y:
            source.extend(spans)

    merged = []
    for x1, x2 in sorted((int(a), int(b)) for a, b in source if a < b):
        if merged and x1 <= merged[-1][1]:
            merged[-1] = (merged[-1][0], max(merged[-1][1], x2))
        else:
            merged.append((x1, x2))
    return merged


def region_contains(region, x, y):
    """Чи належить піксель (x, y) регіону (хоч одному інтервалу рядка y)."""
    for s1, s2 in region_spans_for_row(region, y):
        if s1 <= x < s2:
            return True
    return False


# ---------------------------------------------------------------------------
# Кадровий буфер
# ---------------------------------------------------------------------------

class Framebuffer(object):
    """Монохромний кадровий буфер з поточним регіоном відсікання.

    Інваріант: len(data) == row_bytes * height, де row_bytes = (width+7)//8.
    """

    def __init__(self, width, height):
        """init(width, height) — створити буфер, усе вимкнено (0).

        Гарантує: усі біти нулі; регіон відсікання = весь екран.
        """
        if width < 0 or height < 0:
            raise ValueError("від'ємні розміри буфера")
        self.width = int(width)
        self.height = int(height)
        self.row_bytes = row_bytes_for(self.width)
        self.data = bytearray(self.row_bytes * self.height)
        # None == "весь екран"; інакше — список смуг.
        self.clip = None

    # -- регіон ------------------------------------------------------------
    def set_clip(self, region):
        """Встановити регіон відсікання (None — весь екран).

        Гарантує: зберігається копія; подальші зміни переданого списку
        на буфер не впливають.
        """
        if region is None:
            self.clip = None
        else:
            self.clip = make_region(region)

    def clear_clip(self):
        """Зняти відсікання (регіон = весь екран)."""
        self.clip = None

    def _row_clip_spans(self, y):
        """Внутрішнє: інтервали відсікання для рядка y (у координатах екрана)."""
        if self.clip is None:
            return [(0, self.width)]
        return region_spans_for_row(self.clip, y)

    # -- бітові операції ---------------------------------------------------
    def _apply_bits(self, y, a, b, mode):
        """Внутрішнє: застосувати mode до бітів [a, b) рядка y.

        mode: 'set' (в 1), 'clear' (в 0), 'xor' (інвертувати).
        Гарантує: 0 <= a < b <= width; змінює тільки біти цього рядка.
        """
        if a >= b:
            return
        base = y * self.row_bytes
        data = self.data
        first = a // ROW_BITS
        last = (b - 1) // ROW_BITS
        for i in range(first, last + 1):
            lo = a - i * ROW_BITS
            if lo < 0:
                lo = 0
            hi = b - i * ROW_BITS
            if hi > ROW_BITS:
                hi = ROW_BITS
            mask = pixel_mask(lo, hi)
            if mask == 0:
                continue
            idx = base + i
            if mode == 'set':
                data[idx] |= mask
            elif mode == 'clear':
                data[idx] &= (~mask) & 0xFF
            else:  # xor
                data[idx] ^= mask

    # -- читання -----------------------------------------------------------
    def get_pixel(self, x, y):
        """Прочитати піксель. Повертає 0 або 1.

        Гарантує: поза екраном — 0 (не кидає винятку).
        """
        if x < 0 or y < 0 or x >= self.width or y >= self.height:
            return 0
        byte = self.data[y * self.row_bytes + (x // ROW_BITS)]
        return (byte >> bit_for_x(x)) & 1

    def count_on(self):
        """Скільки пікселів увімкнено (для тестів)."""
        total = 0
        for y in range(self.height):
            for x in range(self.width):
                total += self.get_pixel(x, y)
        return total

    # -- малювання ---------------------------------------------------------
    def put_pixel(self, x, y, on=True):
        """Поставити піксель, ЛИШЕ якщо він у межах регіону відсікання.

        Гарантує: змінюється максимум один біт; сусідні пікселі в тому ж
        байті не зачіпаються.
        """
        if x < 0 or y < 0 or x >= self.width or y >= self.height:
            return
        if self.clip is not None and not region_contains(self.clip, x, y):
            return
        self._apply_bits(y, x, x + 1, 'set' if on else 'clear')

    def fill_span(self, x1, x2, y, on=True):
        """Заповнити горизонтальний відрізок [x1, x2) у рядку y.

        Головна операція шару: спершу обрізається межами екрана, потім —
        регіоном відсікання. Кожен перетин із регіоном заповнюється окремо.

        Гарантує: заповнюються рівно пікселі з [x1,x2) ∩ [0,width) ∩ регіон;
        порожній/перевернутий відрізок і рядок поза екраном — без ефекту.
        """
        if y < 0 or y >= self.height:
            return
        a = x1 if x1 > 0 else 0
        b = x2 if x2 < self.width else self.width
        if a >= b:
            return
        mode = 'set' if on else 'clear'
        for s1, s2 in self._row_clip_spans(y):
            lo = a if a > s1 else s1
            hi = b if b < s2 else s2
            if lo < hi:
                self._apply_bits(y, lo, hi, mode)

    def invert_span(self, x1, x2, y):
        """Інвертувати (XOR) відрізок [x1, x2) у рядку y, обрізаний регіоном.

        Потрібно для контуру перетягування: два виклики поспіль
        відновлюють початковий стан.

        Гарантує: пікселі поза [x1,x2) або поза регіоном не змінюються.
        """
        if y < 0 or y >= self.height:
            return
        a = x1 if x1 > 0 else 0
        b = x2 if x2 < self.width else self.width
        if a >= b:
            return
        for s1, s2 in self._row_clip_spans(y):
            lo = a if a > s1 else s1
            hi = b if b < s2 else s2
            if lo < hi:
                self._apply_bits(y, lo, hi, 'xor')

    def fill_rect(self, x1, y1, x2, y2, on=True):
        """Заповнити прямокутник [x1,x2) x [y1,y2) через fill_span по рядках.

        Гарантує: заповнюється рівно (x2-x1)*(y2-y1) пікселів, якщо весь
        прямокутник у межах екрана і регіону; інакше — лише перетин.
        """
        top = y1 if y1 > 0 else 0
        bottom = y2 if y2 < self.height else self.height
        for y in range(top, bottom):
            self.fill_span(x1, x2, y, on)

    def clear(self):
        """Заповнити весь буфер нулями (незалежно від регіону).

        Гарантує: усі байти 0; регіон відсікання не змінюється.
        """
        for i in range(len(self.data)):
            self.data[i] = 0


# ---------------------------------------------------------------------------
# Тести
# ---------------------------------------------------------------------------

TESTS = []


def test(fn):
    """Декоратор реєстрації тесту."""
    TESTS.append(fn)
    return fn


def eq(got, want, what):
    """Перевірка рівності з зрозумілим повідомленням."""
    if got != want:
        raise AssertionError("%s: отримано %r, очікувалось %r" % (what, got, want))


def row_on(fb, y):
    """Список X увімкнених пікселів у рядку y (для читабельних перевірок)."""
    return [x for x in range(fb.width) if fb.get_pixel(x, y)]


# 1 -------------------------------------------------------------------------
@test
def test_empty_buffer_all_zero():
    """Порожній буфер: усі пікселі 0, і довжина масиву правильна."""
    fb = Framebuffer(32, 8)
    eq(len(fb.data), 4 * 8, "довжина буфера")
    eq(fb.count_on(), 0, "увімкнених пікселів")
    for b in fb.data:
        eq(b, 0, "байт буфера")


# 2 -------------------------------------------------------------------------
@test
def test_put_pixel_single():
    """put_pixel ставить рівно один піксель; сусіди не змінені."""
    fb = Framebuffer(16, 4)
    fb.put_pixel(5, 2, True)
    eq(fb.get_pixel(5, 2), 1, "цільовий піксель")
    eq(fb.count_on(), 1, "кількість увімкнених")
    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        eq(fb.get_pixel(5 + dx, 2 + dy), 0, "сусід (%d,%d)" % (dx, dy))
    fb.put_pixel(5, 2, False)
    eq(fb.count_on(), 0, "після вимкнення")


# 3 -------------------------------------------------------------------------
@test
def test_two_pixels_in_one_byte():
    """Два пікселі в одному байті (x=0 і x=7) не псують один одного."""
    fb = Framebuffer(16, 2)
    fb.put_pixel(0, 0, True)
    fb.put_pixel(7, 0, True)
    eq(fb.get_pixel(0, 0), 1, "x=0")
    eq(fb.get_pixel(7, 0), 1, "x=7")
    eq(fb.data[0], 0x81, "байт 0 (старший і молодший біт)")
    eq(fb.count_on(), 2, "кількість увімкнених")
    # вимкнення одного не гасить інший
    fb.put_pixel(0, 0, False)
    eq(fb.data[0], 0x01, "байт 0 після вимкнення x=0")
    eq(fb.get_pixel(7, 0), 1, "x=7 лишився")


# 4 -------------------------------------------------------------------------
@test
def test_fill_span_exact():
    """fill_span заповнює рівно [x1, x2)."""
    fb = Framebuffer(32, 3)
    fb.fill_span(4, 12, 1, True)
    eq(row_on(fb, 1), list(range(4, 12)), "увімкнені X у рядку 1")
    eq(fb.count_on(), 8, "кількість увімкнених")
    eq(row_on(fb, 0), [], "рядок 0 не зачеплений")
    eq(row_on(fb, 2), [], "рядок 2 не зачеплений")
    # порожній відрізок — без ефекту
    fb.fill_span(9, 9, 1, True)
    eq(fb.count_on(), 8, "порожній відрізок нічого не змінив")
    # вимкнення тим самим відрізком
    fb.fill_span(4, 12, 1, False)
    eq(fb.count_on(), 0, "після вимкнення")


# 5 -------------------------------------------------------------------------
@test
def test_fill_span_clipped_to_screen():
    """fill_span за межами екрана обрізається, не падає."""
    fb = Framebuffer(20, 2)
    fb.fill_span(-100, 1000, 0, True)
    eq(row_on(fb, 0), list(range(20)), "увесь рядок")
    fb.fill_span(15, 999, 1, True)
    eq(row_on(fb, 1), list(range(15, 20)), "хвіст рядка")
    # рядок поза екраном — без ефекту і без винятку
    fb.fill_span(0, 20, -1, True)
    fb.fill_span(0, 20, 2, True)
    eq(fb.count_on(), 25, "рядки поза екраном проігноровано")


# 6 -------------------------------------------------------------------------
@test
def test_fill_span_clipped_by_region():
    """Регіон пропускає лише частину відрізка — заповнюється лише вона."""
    fb = Framebuffer(32, 4)
    fb.set_clip(make_region([(1, [(8, 16)])]))
    fb.fill_span(0, 32, 1, True)
    eq(row_on(fb, 1), list(range(8, 16)), "перетин із регіоном")
    eq(fb.count_on(), 8, "більше нічого не зачеплено")
    # відрізок, що перетинає регіон частково з іншого боку
    fb.clear()
    fb.fill_span(12, 20, 1, True)
    eq(row_on(fb, 1), list(range(12, 16)), "правий край обрізано регіоном")
    # кілька інтервалів у тому самому рядку
    fb.clear()
    fb.set_clip(make_region([(2, [(0, 4), (10, 14)])]))
    fb.fill_span(0, 32, 2, True)
    eq(row_on(fb, 2), [0, 1, 2, 3, 10, 11, 12, 13], "два інтервали")
    eq(fb.count_on(), 8, "кількість увімкнених")


# 7 -------------------------------------------------------------------------
@test
def test_fill_rect_area():
    """fill_rect заповнює рівно площу."""
    fb = Framebuffer(24, 10)
    fb.fill_rect(3, 2, 11, 6, True)
    eq(fb.count_on(), 8 * 4, "площа 8x4")
    for y in range(2, 6):
        eq(row_on(fb, y), list(range(3, 11)), "рядок %d" % y)
    eq(row_on(fb, 1), [], "рядок над прямокутником")
    eq(row_on(fb, 6), [], "рядок під прямокутником")
    # порожній прямокутник
    fb.fill_rect(5, 5, 5, 9, True)
    eq(fb.count_on(), 32, "нульова ширина — без ефекту")
    fb.fill_rect(3, 2, 11, 6, False)
    eq(fb.count_on(), 0, "стирання прямокутником")


# 8 -------------------------------------------------------------------------
@test
def test_invert_span_twice_restores():
    """invert_span двічі поспіль повертає початковий стан."""
    fb = Framebuffer(32, 2)
    fb.fill_span(0, 16, 0, True)          # частково заповнений рядок
    before = bytes(fb.data)
    fb.invert_span(4, 28, 0)
    eq(fb.get_pixel(0, 0), 1, "x=0 поза відрізком — не змінено")
    eq(fb.get_pixel(4, 0), 0, "x=4 інвертовано з 1 у 0")
    eq(fb.get_pixel(15, 0), 0, "x=15 інвертовано з 1 у 0")
    eq(fb.get_pixel(16, 0), 1, "x=16 інвертовано з 0 у 1")
    eq(fb.get_pixel(27, 0), 1, "x=27 інвертовано з 0 у 1")
    eq(fb.get_pixel(28, 0), 0, "x=28 поза відрізком")
    fb.invert_span(4, 28, 0)
    eq(bytes(fb.data), before, "стан відновлено повністю")


# 9 -------------------------------------------------------------------------
@test
def test_fill_span_negative_x():
    """fill_span з від'ємними координатами обрізається правильно."""
    fb = Framebuffer(20, 2)
    fb.fill_span(-10, -3, 0, True)
    eq(fb.count_on(), 0, "повністю зліва — нічого")
    fb.fill_span(-10, 3, 0, True)
    eq(row_on(fb, 0), [0, 1, 2], "частково зліва — x 0..2")
    fb.clear()
    fb.fill_span(-1, 1, 1, True)
    eq(row_on(fb, 1), [0], "один піксель на межі")
    fb.clear()
    fb.fill_span(-10, -10, 0, True)
    eq(fb.count_on(), 0, "порожній від'ємний відрізок")
    # від'ємний Y теж безпечний
    fb.fill_span(0, 20, -5, True)
    eq(fb.count_on(), 0, "від'ємний Y")


# 10 ------------------------------------------------------------------------
@test
def test_row_byte_alignment():
    """Буфер ширини 10 займає 2 байти на рядок; (9, y) не залазить у рядок y+1."""
    fb = Framebuffer(10, 3)
    eq(fb.row_bytes, 2, "байтів на рядок")
    eq(len(fb.data), 6, "усього байтів")
    fb.put_pixel(9, 0, True)
    # x=9 — це другий байт рядка, зсув 1 у байті => біт 6 => 0x40
    eq(fb.data[1], 0x40, "біт x=9 у другому байті рядка 0")
    eq(fb.data[2], 0x00, "перший байт рядка 1 не зачеплений")
    eq(fb.get_pixel(0, 1), 0, "піксель (0,1) не зачеплений")
    # заповнення всього рядка не переходить межу рядка
    fb.fill_span(0, 10, 1, True)
    eq(fb.count_on(), 11, "10 пікселів рядка 1 плюс один у рядку 0")
    eq(fb.data[4], 0x00, "перший байт рядка 2 не зачеплений")
    eq(fb.get_pixel(0, 2), 0, "піксель (0,2) не зачеплений")
    # біти 8 і 9 другого байта (поза шириною) лишаються нулями
    eq(fb.data[3] & 0x3F, 0x00, "невикористані біти хвоста = 0")


# 11 ------------------------------------------------------------------------
@test
def test_draw_outside_region_changes_nothing():
    """Малювання поза регіоном не змінює нічого."""
    fb = Framebuffer(32, 6)
    fb.set_clip(make_region([(2, [(8, 16)])]))
    before = bytes(fb.data)
    fb.put_pixel(0, 0, True)
    fb.put_pixel(20, 2, True)          # правильний рядок, чужий X
    fb.fill_span(0, 8, 2, True)        # до регіону, не включно
    fb.fill_rect(0, 3, 32, 6, True)    # інші рядки
    fb.invert_span(0, 8, 2)
    eq(bytes(fb.data), before, "жоден біт не змінився")
    # а в межах регіону — малює
    fb.put_pixel(8, 2, True)
    eq(fb.get_pixel(8, 2), 1, "у межах регіону малює")
    # порожній регіон забороняє все
    fb.clear()
    fb.set_clip(make_region([]))
    fb.fill_span(0, 32, 0, True)
    fb.put_pixel(0, 0, True)
    eq(fb.count_on(), 0, "порожній регіон блокує все")


# 12 ------------------------------------------------------------------------
@test
def test_invert_span_clipped_by_region():
    """invert_span обрізається регіоном так само, як fill_span."""
    fb = Framebuffer(32, 2)
    fb.fill_span(0, 32, 0, True)
    fb.set_clip(make_region([(0, [(8, 16)])]))
    fb.invert_span(0, 32, 0)
    eq(row_on(fb, 0), list(range(0, 8)) + list(range(16, 32)),
       "інвертовано лише 8..15")
    fb.invert_span(0, 32, 0)
    eq(row_on(fb, 0), list(range(32)), "стан відновлено")


# 13 ------------------------------------------------------------------------
@test
def test_clear_and_clip_preserved():
    """clear() обнуляє весь буфер, навіть поза регіоном, і не знімає регіон."""
    fb = Framebuffer(16, 2)
    fb.fill_span(0, 16, 0, True)
    fb.fill_span(0, 16, 1, True)
    fb.set_clip(make_region([(0, [(0, 4)])]))
    fb.clear()
    eq(fb.count_on(), 0, "усе нулі")
    fb.fill_span(0, 16, 0, True)
    eq(row_on(fb, 0), [0, 1, 2, 3], "регіон після clear() збережено")
    eq(row_on(fb, 1), [], "рядок 1 поза регіоном")


# 14 ------------------------------------------------------------------------
@test
def test_region_copy_isolation():
    """set_clip копіює регіон: зміна зовнішнього списку не впливає на буфер."""
    fb = Framebuffer(16, 2)
    r = make_region([(0, [(0, 4)])])
    fb.set_clip(r)
    r[0][1][0] = (0, 16)   # псуємо зовнішню структуру
    fb.fill_span(0, 16, 0, True)
    eq(row_on(fb, 0), [0, 1, 2, 3], "буфер має власну копію регіону")
    fb.clear_clip()
    fb.clear()
    fb.fill_span(0, 16, 0, True)
    eq(row_on(fb, 0), list(range(16)), "після clear_clip() — весь екран")



# 15 ------------------------------------------------------------------------
@test
def test_overlapping_clip_spans_are_unioned_once():
    """Перекриття та дубльовані смуги — множина, а не повторні XOR-операції."""
    fb = Framebuffer(32, 1)
    fb.fill_span(0, 32, 0, True)
    fb.set_clip(make_region([
        (0, [(8, 16), (12, 20)]),
        (0, [(18, 24)]),
    ]))
    fb.invert_span(0, 32, 0)
    eq(row_on(fb, 0), list(range(0, 8)) + list(range(24, 32)),
       "об'єднання [8,24) інвертовано рівно один раз")


# 16 ------------------------------------------------------------------------
@test
def test_large_row_width_arithmetic_does_not_overflow():
    """Розрахунок rowBytes безпечний для найбільшої додатної LongInt."""
    eq(row_bytes_for((1 << 31) - 1), 1 << 28,
       "rowBytes для High(LongInt)")
    eq(pixel_mask(-10, -1), 0, "маска повністю ліворуч від байта")
    eq(pixel_mask(9, 20), 0, "маска повністю праворуч від байта")
    eq(bit_for_x(-1), 0, "нормалізація від'ємного X")


# 17 ------------------------------------------------------------------------
@test
def test_odd_width_tail_bits_and_row_isolation():
    """Непарна ширина не забруднює padding bits або наступний рядок."""
    fb = Framebuffer(9, 2)
    fb.fill_span(0, 9, 0, True)
    eq(fb.row_bytes, 2, "rowBytes для width=9")
    eq(list(fb.data), [0xFF, 0x80, 0x00, 0x00],
       "padding bits останнього байта та межа рядка")
    fb.put_pixel(8, 1, True)
    eq(list(fb.data), [0xFF, 0x80, 0x00, 0x80],
       "останній піксель другого рядка")
    eq(fb.get_pixel(8, 1), 1, "дев'ятий піксель другого рядка")
    eq(fb.get_pixel(9, 1), 0, "піксель поза шириною")


# ---------------------------------------------------------------------------
# Запуск
# ---------------------------------------------------------------------------

def main():
    passed = 0
    failed = 0
    for fn in TESTS:
        name = fn.__name__
        try:
            fn()
        except AssertionError as exc:
            failed += 1
            print("FAIL %s: %s" % (name, exc))
        except Exception as exc:  # несподівана помилка — теж FAIL
            failed += 1
            print("FAIL %s: несподівана помилка %s: %s"
                  % (name, type(exc).__name__, exc))
        else:
            passed += 1
            print("PASS %s" % name)
    print("%d tests passed" % passed)
    if failed:
        print("%d tests FAILED" % failed)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
