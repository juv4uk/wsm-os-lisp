#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ulisp_ffi_ref.py -- незалежна Python-модель семантики ulisp_ffi.pas.

Це НЕ трансляція Pascal: модель написана на об'єктах і з іншим поданням
даних (регіон -- словник рядків, купа -- список блоків з об'єктом Handle),
але з ТІЄЮ САМОЮ зовнішньою семантикою, що й 27 FFI-входів у ulisp_ffi.pas:

  * 0 -- успіх, від'ємне -- код помилки, творці повертають ідентифікатор;
  * жодного покажчика через межу: вікно, регіон, буфер, блок купи й ресурс
    меню адресуються цілими id;
  * межі перевіряються ПЕРЕД доступом до таблиці, тому вихід за межі дає
    ERR_BAD_RANGE, а не виняток.

Запуск:  python3 ulisp_ffi_ref.py
Друк:    PASS/FAIL на кожен тест і підсумок "N tests passed"; код виходу 1,
         якщо хоч один тест не пройшов.

КОМПІЛЯЦІЯ/ЗАПУСК: цей файл запускався (див. підсумок у кінці виводу).
"""

import sys

# ── коди помилок (дзеркало констант ulisp_ffi.pas) ────────────────────────
ERR_NOT_FOUND = -1
ERR_BAD_RANGE = -2
ERR_DEAD_HANDLE = -3
ERR_NO_MEMORY = -4
ERR_BUFFER_LOCKED = -5
ERR_NOT_INIT = -6

# ── напрямок передачі байтів ──────────────────────────────────────────────
DIR_TO_HEAP = 0     # буфер -> блок купи
DIR_FROM_HEAP = 1   # блок купи -> буфер

# ── межі таблиць ─────────────────────────────────────────────────────────
MAX_REHIONS = 64
MAX_BUFS = 32
MAX_MENUS = 16
MAX_MENUS_PER_RESOURCE = 16

SEPARATOR_TITLE = '-'


# ══════════════════════════════════════════════════════════════════════════
#  Регіон: набір смуг, поданий як словник "рядок -> список інтервалів [x1,x2)"
# ══════════════════════════════════════════════════════════════════════════

def _merge(intervals):
    """Нормалізувати: відкинути порожні, відсортувати, злити перекриття."""
    out = []
    for x1, x2 in sorted(i for i in intervals if i[0] < i[1]):
        if out and x1 <= out[-1][1]:
            if x2 > out[-1][1]:
                out[-1] = (out[-1][0], x2)
        else:
            out.append((x1, x2))
    return out


class Region:
    """Область як відображення Y -> відсортовані несуміжні інтервали X."""

    def __init__(self, rows=None):
        self.rows = {}
        if rows:
            for y, spans in rows.items():
                m = _merge(spans)
                if m:
                    self.rows[y] = m

    # ── побудова ────────────────────────────────────────────────────────
    @classmethod
    def rect(cls, x1, y1, x2, y2):
        if x1 >= x2 or y1 >= y2:
            return cls()
        return cls({y: [(x1, x2)] for y in range(y1, y2)})

    # ── властивості ─────────────────────────────────────────────────────
    def is_empty(self):
        return not self.rows

    def area(self):
        return sum(x2 - x1 for spans in self.rows.values() for x1, x2 in spans)

    def rows_list(self):
        return sorted(self.rows)

    def spans_at(self, y):
        return list(self.rows.get(y, ()))

    def contains(self, x, y):
        return any(x1 <= x < x2 for x1, x2 in self.rows.get(y, ()))

    # ── алгебра ─────────────────────────────────────────────────────────
    def union(self, other):
        rows = {}
        for y in set(self.rows) | set(other.rows):
            rows[y] = self.rows.get(y, []) + other.rows.get(y, [])
        return Region(rows)

    def intersect(self, other):
        rows = {}
        for y in set(self.rows) & set(other.rows):
            a, b = self.rows[y], other.rows[y]
            i = j = 0
            pieces = []
            while i < len(a) and j < len(b):
                lo = max(a[i][0], b[j][0])
                hi = min(a[i][1], b[j][1])
                if lo < hi:
                    pieces.append((lo, hi))
                if a[i][1] < b[j][1]:
                    i += 1
                else:
                    j += 1
            m = _merge(pieces)
            if m:
                rows[y] = m
        return Region(rows)

    def diff(self, other):
        rows = {}
        for y in self.rows:
            pieces = list(self.rows[y])
            for cx1, cx2 in other.rows.get(y, ()):
                nxt = []
                for x1, x2 in pieces:
                    if cx2 <= x1 or cx1 >= x2:      # не перетинаються
                        nxt.append((x1, x2))
                        continue
                    if x1 < cx1:                     # лівий обрізок
                        nxt.append((x1, cx1))
                    if cx2 < x2:                     # правий обрізок
                        nxt.append((cx2, x2))
                pieces = nxt
            m = _merge(pieces)
            if m:
                rows[y] = m
        return Region(rows)


# ══════════════════════════════════════════════════════════════════════════
#  Кадровий буфер: 1 біт на піксель, старший біт -- лівий піксель
# ══════════════════════════════════════════════════════════════════════════

class Framebuffer:
    def __init__(self, width, height):
        self.width = width
        self.height = height
        self.row_bytes = (width + 7) // 8
        self.data = bytearray(self.row_bytes * height)
        self.clip = None            # None == відсікання немає (весь екран)

    # ── регіон відсікання ───────────────────────────────────────────────
    def set_clip(self, region):
        self.clip = region

    def _clip_spans(self, y):
        if self.clip is None:
            return [(0, self.width)]
        return self.clip.spans_at(y)

    # ── біти ────────────────────────────────────────────────────────────
    def get_pixel(self, x, y):
        if not (0 <= x < self.width and 0 <= y < self.height):
            return 0
        idx = y * self.row_bytes + (x // 8)
        return (self.data[idx] >> (7 - x % 8)) & 1

    def _apply(self, y, a, b, mode):
        for x in range(a, b):
            idx = y * self.row_bytes + (x // 8)
            bit = 1 << (7 - x % 8)
            if mode == 'set':
                self.data[idx] |= bit
            elif mode == 'clear':
                self.data[idx] &= (~bit) & 0xFF
            else:
                self.data[idx] ^= bit

    def put_pixel(self, x, y, on):
        if not (0 <= x < self.width and 0 <= y < self.height):
            return
        if self.clip is not None and not self.clip.contains(x, y):
            return
        self._apply(y, x, x + 1, 'set' if on else 'clear')

    def fill_span(self, x1, x2, y, on):
        if not (0 <= y < self.height):
            return
        a, b = max(x1, 0), min(x2, self.width)
        if a >= b:
            return
        for cx1, cx2 in self._clip_spans(y):
            lo, hi = max(a, cx1), min(b, cx2)
            if lo < hi:
                self._apply(y, lo, hi, 'set' if on else 'clear')

    def invert_span(self, x1, x2, y):
        if not (0 <= y < self.height):
            return
        a, b = max(x1, 0), min(x2, self.width)
        if a >= b:
            return
        for cx1, cx2 in self._clip_spans(y):
            lo, hi = max(a, cx1), min(b, cx2)
            if lo < hi:
                self._apply(y, lo, hi, 'xor')

    def clear(self):
        self.data = bytearray(self.row_bytes * self.height)


# ══════════════════════════════════════════════════════════════════════════
#  Купа з переміщуваними блоками: Handle -> блок
# ══════════════════════════════════════════════════════════════════════════

class Handle:
    """Те, що клієнт тримає замість адреси. offset оновлює лише стиснення."""

    __slots__ = ('id', 'offset', 'length', 'alive')

    def __init__(self, hid, offset, length):
        self.id = hid
        self.offset = offset
        self.length = length
        self.alive = True


class Heap:
    def __init__(self, size):
        self.size = size
        self.mem = bytearray(size)
        # блоки: (offset, len, handle_id або 0)
        self.blocks = [[0, size, 0]]
        self.handles = {}           # id -> Handle (живі)
        self.dead = set()           # id звільнених handle
        self._next_id = 1

    # ── внутрішнє ───────────────────────────────────────────────────────
    def _coalesce(self):
        out = []
        for blk in self.blocks:
            if out and out[-1][2] == 0 and blk[2] == 0:
                out[-1][1] += blk[1]
            else:
                out.append(blk)
        self.blocks = out

    def _block_of(self, h):
        return self.handles.get(h)

    # ── операції ────────────────────────────────────────────────────────
    def alloc(self, length):
        """Повертає Handle або None, якщо місця немає навіть після стиснення."""
        if length <= 0 or length > self.size:
            return None
        idx = next((i for i, b in enumerate(self.blocks)
                    if b[2] == 0 and b[1] >= length), None)
        if idx is None:
            self.compact()
            idx = next((i for i, b in enumerate(self.blocks)
                        if b[2] == 0 and b[1] >= length), None)
            if idx is None:
                return None
        off, blen, _ = self.blocks[idx]
        hid = self._next_id
        self._next_id += 1
        self.blocks[idx] = [off, length, hid]
        if blen > length:
            self.blocks.insert(idx + 1, [off + length, blen - length, 0])
        h = Handle(hid, off, length)
        self.handles[hid] = h
        return h

    def release(self, h):
        h = self._block_of(h)
        if h is None:
            return ERR_DEAD_HANDLE
        for blk in self.blocks:
            if blk[2] == h.id:
                blk[2] = 0
                break
        h.alive = False
        del self.handles[h.id]
        self.dead.add(h.id)
        self._coalesce()
        return 0

    def compact(self):
        """Зсунути живі блоки вниз; handle і вміст не змінюються.
        Повертає кількість реальних переміщень."""
        dest = 0
        moved = 0
        live = [b for b in self.blocks if b[2] != 0]
        for off, blen, hid in live:
            if off != dest:
                self.mem[dest:dest + blen] = self.mem[off:off + blen]
                self.handles[hid].offset = dest
                moved += 1
            else:
                self.handles[hid].offset = dest
            dest += blen
        self.blocks = [list(b) for b in live]
        # перерахувати offset-и у списку блоків (порядок збережено)
        pos = 0
        for blk in self.blocks:
            blk[0] = pos
            pos += blk[1]
        if dest < self.size:
            self.blocks.append([dest, self.size - dest, 0])
        return moved

    def read(self, h, offset, count):
        if h is None or not h.alive:
            return None
        if offset < 0 or count < 0 or offset + count > h.length:
            return None
        return bytes(self.mem[h.offset + offset: h.offset + offset + count])

    def write(self, h, offset, data):
        if h is None or not h.alive:
            return False
        if offset < 0 or offset + len(data) > h.length:
            return False
        self.mem[h.offset + offset: h.offset + offset + len(data)] = data
        return True


# ══════════════════════════════════════════════════════════════════════════
#  Вікна: стос, видима область = прямокутник мінус вищі видимі вікна
# ══════════════════════════════════════════════════════════════════════════

class Window:
    def __init__(self, wid, x1, y1, x2, y2):
        self.id = wid
        self.rect = (x1, y1, x2, y2)
        self.visible = True
        self.z = 0


class WindowManager:
    def __init__(self):
        self.stack = []             # індекс 0 -- найнижче

    def _index(self, wid):
        for i, w in enumerate(self.stack):
            if w.id == wid:
                return i
        return -1

    def has(self, wid):
        return self._index(wid) >= 0

    def add(self, wid, x1, y1, x2, y2):
        if self.has(wid):
            return False
        w = Window(wid, x1, y1, x2, y2)
        self.stack.append(w)
        for i, item in enumerate(self.stack):
            item.z = i
        return True

    def destroy(self, wid):
        i = self._index(wid)
        if i < 0:
            return False
        self.stack.pop(i)
        for k, item in enumerate(self.stack):
            item.z = k
        return True

    def move(self, wid, x1, y1, x2, y2):
        i = self._index(wid)
        if i < 0:
            return False
        self.stack[i].rect = (x1, y1, x2, y2)
        return True

    def raise_to_top(self, wid):
        i = self._index(wid)
        if i < 0:
            return False
        w = self.stack.pop(i)
        self.stack.append(w)
        for k, item in enumerate(self.stack):
            item.z = k
        return True

    def visible_region(self, wid):
        i = self._index(wid)
        if i < 0 or not self.stack[i].visible:
            return Region()
        w = self.stack[i]
        x1, y1, x2, y2 = w.rect
        reg = Region.rect(x1, y1, x2, y2)
        for other in self.stack:
            if other.z > w.z and other.visible:
                reg = reg.diff(Region.rect(*other.rect))
                if reg.is_empty():
                    break
        return reg


# ══════════════════════════════════════════════════════════════════════════
#  Меню: ресурс -> меню -> пункти
# ══════════════════════════════════════════════════════════════════════════

ACT_NONE = 0


class MenuItem:
    def __init__(self, title, action_id, enabled=True):
        self.title = title
        self.action_id = action_id
        self.enabled = enabled
        self.separator = False


class Menu:
    def __init__(self, title):
        self.title = title
        self.items = []


class MenuResource:
    def __init__(self, rid):
        self.id = rid
        self.menus = []


class MenuBarState:
    def __init__(self):
        self.current = None
        self.active_window = 0
        self.needs_redraw = False


# ══════════════════════════════════════════════════════════════════════════
#  Сам FFI: таблиці й 27 + 3 службові входи
# ══════════════════════════════════════════════════════════════════════════

class Ffi:
    def __init__(self):
        self.windows = WindowManager()
        self.next_window_id = 1

        self.fb = None
        self.heap = None

        self.regions = [None] * MAX_REHIONS      # None == вільний запис
        self.bufs = [None] * MAX_BUFS
        self.locked_buf = None

        self.menus = [None] * MAX_MENUS          # список MenuResource
        self.menubar = MenuBarState()

        # для перевірки ERR_BUFFER_LOCKED у моделі: хук, який викликається,
        # поки буфер зайнятий передачею (у Pascal такого хука немає)
        self.transfer_hook = None

    # ── службове ────────────────────────────────────────────────────────
    def _region_slot(self, rid):
        """Повертає Region або код помилки (int < 0)."""
        if rid < 0 or rid >= MAX_REHIONS:
            return ERR_BAD_RANGE
        r = self.regions[rid]
        if r is None:
            return ERR_NOT_FOUND
        return r

    def _store_region(self, region):
        for i in range(MAX_REHIONS):
            if self.regions[i] is None:
                self.regions[i] = region
                return i
        return ERR_NO_MEMORY

    def _menu_of(self, rid):
        for m in self.menus:
            if m is not None and m.id == rid:
                return m
        return None

    # ── 1..4 вікна ──────────────────────────────────────────────────────
    def sens_window_create(self, x1, y1, x2, y2):
        if x2 <= x1 or y2 <= y1:
            return ERR_BAD_RANGE
        wid = self.next_window_id
        self.next_window_id += 1
        if not self.windows.add(wid, x1, y1, x2, y2):
            return ERR_BAD_RANGE
        return wid

    def sens_window_move(self, wid, x1, y1, x2, y2):
        if not self.windows.has(wid):
            return ERR_NOT_FOUND
        if x2 <= x1 or y2 <= y1:
            return ERR_BAD_RANGE
        return 0 if self.windows.move(wid, x1, y1, x2, y2) else ERR_NOT_FOUND

    def sens_window_raise(self, wid):
        return 0 if self.windows.raise_to_top(wid) else ERR_NOT_FOUND

    def sens_window_destroy(self, wid):
        return 0 if self.windows.destroy(wid) else ERR_NOT_FOUND

    # ── 5..11 регіони ───────────────────────────────────────────────────
    def sens_region_new(self):
        return self._store_region(Region())

    def sens_region_rect(self, x1, y1, x2, y2):
        if x2 < x1 or y2 < y1:
            return ERR_BAD_RANGE
        return self._store_region(Region.rect(x1, y1, x2, y2))

    def _region_op(self, dst, src, op):
        a = self._region_slot(dst)
        if isinstance(a, int):
            return a
        b = self._region_slot(src)
        if isinstance(b, int):
            return b
        return self._store_region(op(a, b))

    def sens_region_union(self, dst, src):
        return self._region_op(dst, src, Region.union)

    def sens_region_intersect(self, dst, src):
        return self._region_op(dst, src, Region.intersect)

    def sens_region_diff(self, dst, src):
        return self._region_op(dst, src, Region.diff)

    def sens_region_area(self, rid):
        r = self._region_slot(rid)
        if isinstance(r, int):
            return r
        area = r.area()
        return min(area, 2 ** 31 - 1)

    def sens_window_visible_region(self, wid):
        if not self.windows.has(wid):
            return ERR_NOT_FOUND
        return self._store_region(self.windows.visible_region(wid))

    # ── 12..18 кадр ─────────────────────────────────────────────────────
    def sens_fb_init(self, w, h):
        if w <= 0 or h <= 0:
            return ERR_BAD_RANGE
        self.fb = Framebuffer(w, h)
        return 0

    def sens_fb_set_clip(self, rid):
        if self.fb is None:
            return ERR_NOT_INIT
        r = self._region_slot(rid)
        if isinstance(r, int):
            return r
        self.fb.set_clip(r)
        return 0

    def sens_fb_fill_span(self, x1, x2, y, on):
        if self.fb is None:
            return ERR_NOT_INIT
        if x2 < x1:
            return ERR_BAD_RANGE
        self.fb.fill_span(x1, x2, y, bool(on))
        return 0

    def sens_fb_invert_span(self, x1, x2, y):
        if self.fb is None:
            return ERR_NOT_INIT
        if x2 < x1:
            return ERR_BAD_RANGE
        self.fb.invert_span(x1, x2, y)
        return 0

    def sens_fb_put_pixel(self, x, y, on):
        if self.fb is None:
            return ERR_NOT_INIT
        self.fb.put_pixel(x, y, bool(on))
        return 0

    def sens_fb_get_pixel(self, x, y):
        if self.fb is None:
            return ERR_NOT_INIT
        return self.fb.get_pixel(x, y)

    def sens_fb_clear(self):
        if self.fb is None:
            return ERR_NOT_INIT
        self.fb.clear()
        return 0

    # ── 19..22 меню ─────────────────────────────────────────────────────
    def sens_menu_new(self, rid):
        if rid < 0:
            return ERR_BAD_RANGE
        if self._menu_of(rid) is not None:
            return ERR_BAD_RANGE
        for i in range(MAX_MENUS):
            if self.menus[i] is None:
                self.menus[i] = MenuResource(rid)
                return rid
        return ERR_NO_MEMORY

    def sens_menu_add_item(self, rid, menu_idx, title, action_id):
        res = self._menu_of(rid)
        if res is None:
            return ERR_NOT_FOUND
        if menu_idx < 0 or menu_idx >= MAX_MENUS_PER_RESOURCE:
            return ERR_BAD_RANGE
        if menu_idx > len(res.menus):
            return ERR_BAD_RANGE          # перескочити меню не можна
        if menu_idx == len(res.menus):
            res.menus.append(Menu('Menu%d' % menu_idx))
        if title == SEPARATOR_TITLE:
            item = MenuItem(title, ACT_NONE, False)
            item.separator = True
        else:
            item = MenuItem(title, action_id, True)
        res.menus[menu_idx].items.append(item)
        return 0

    def sens_menu_focus(self, rid, wid):
        res = self._menu_of(rid)
        if res is None:
            return ERR_NOT_FOUND
        changed = res is not self.menubar.current
        self.menubar.active_window = wid
        self.menubar.current = res
        if changed:
            self.menubar.needs_redraw = True
        return 1 if changed else 0

    def sens_menu_enable(self, rid, menu_idx, item_idx, on):
        res = self._menu_of(rid)
        if res is None:
            return ERR_NOT_FOUND
        if menu_idx < 0 or menu_idx >= len(res.menus):
            return ERR_BAD_RANGE
        items = res.menus[menu_idx].items
        if item_idx < 0 or item_idx >= len(items):
            return ERR_BAD_RANGE
        if items[item_idx].separator:
            return 0                     # роздільник лишається недоступним
        items[item_idx].enabled = bool(on)
        return 0

    # ── 23..27 купа ─────────────────────────────────────────────────────
    def sens_heap_init(self, size):
        if size <= 0:
            return ERR_BAD_RANGE
        self.heap = Heap(size)
        self.locked_buf = None
        return 0

    def sens_heap_alloc(self, length):
        if self.heap is None:
            return ERR_NOT_INIT
        if length <= 0:
            return ERR_BAD_RANGE
        h = self.heap.alloc(length)
        if h is None:
            return ERR_NO_MEMORY
        return h.id

    def sens_heap_release(self, hid):
        if self.heap is None:
            return ERR_NOT_INIT
        return self.heap.release(hid)

    def sens_heap_compact(self):
        if self.heap is None:
            return ERR_NOT_INIT
        if self.locked_buf is not None:
            return ERR_BUFFER_LOCKED
        return self.heap.compact()

    def sens_heap_transfer(self, hid, offset, count, buf_id, direction):
        if self.heap is None:
            return ERR_NOT_INIT
        if buf_id < 0 or buf_id >= MAX_BUFS or self.bufs[buf_id] is None:
            return ERR_BAD_RANGE
        if offset < 0 or count < 0:
            return ERR_BAD_RANGE
        h = self.heap.handles.get(hid)
        if h is None:
            return ERR_DEAD_HANDLE
        if offset + count > h.length:
            return ERR_BAD_RANGE
        if count > len(self.bufs[buf_id]):
            return ERR_BAD_RANGE
        if self.locked_buf is not None:
            return ERR_BUFFER_LOCKED
        self.locked_buf = buf_id
        try:
            if self.transfer_hook is not None:
                self.transfer_hook(self)
            if direction == DIR_TO_HEAP:
                data = bytes(self.bufs[buf_id][:count])
                if not self.heap.write(h, offset, data):
                    return ERR_BAD_RANGE
            elif direction == DIR_FROM_HEAP:
                data = self.heap.read(h, offset, count)
                if data is None:
                    return ERR_BAD_RANGE
                self.bufs[buf_id][:count] = data
            else:
                return ERR_BAD_RANGE
            return 0
        finally:
            self.locked_buf = None

    # ── службові (поза 27, згадані в правилах специфікації) ─────────────
    def sens_buf_new(self, size):
        if size <= 0:
            return ERR_BAD_RANGE
        for i in range(MAX_BUFS):
            if self.bufs[i] is None:
                self.bufs[i] = bytearray(size)
                return i
        return ERR_NO_MEMORY

    def sens_buf_put_byte(self, buf_id, pos, value):
        if buf_id < 0 or buf_id >= MAX_BUFS or self.bufs[buf_id] is None:
            return ERR_BAD_RANGE
        if pos < 0 or pos >= len(self.bufs[buf_id]):
            return ERR_BAD_RANGE
        if value < 0 or value > 255:
            return ERR_BAD_RANGE
        self.bufs[buf_id][pos] = value
        return 0

    def sens_buf_get_byte(self, buf_id, pos):
        if buf_id < 0 or buf_id >= MAX_BUFS or self.bufs[buf_id] is None:
            return ERR_BAD_RANGE
        if pos < 0 or pos >= len(self.bufs[buf_id]):
            return ERR_BAD_RANGE
        return self.bufs[buf_id][pos]


# ══════════════════════════════════════════════════════════════════════════
#  Тести: ті самі 19 сценаріїв, що в ulisp_ffi_test.pas, плюс 1 (locked)
# ══════════════════════════════════════════════════════════════════════════

class Runner:
    def __init__(self):
        self.total = 0
        self.passed = 0
        self.failed = 0

    def check(self, cond, name):
        self.total += 1
        if cond:
            self.passed += 1
            print('PASS  ' + name)
        else:
            self.failed += 1
            print('FAIL  ' + name)

    def eq(self, actual, expected, name):
        ok = actual == expected
        self.total += 1
        if ok:
            self.passed += 1
            print('PASS  ' + name)
        else:
            self.failed += 1
            print('FAIL  %s (отримано %r, очікувалось %r)' % (name, actual, expected))


def run_tests():
    t = Runner()
    f = Ffi()

    # 1. до ініціалізації кадру -- ERR_NOT_INIT
    t.eq(f.sens_fb_clear(), ERR_NOT_INIT, 'T01 fb_clear до fb_init -> ERR_NOT_INIT')
    t.eq(f.sens_heap_alloc(8), ERR_NOT_INIT, 'T02 heap_alloc до heap_init -> ERR_NOT_INIT')

    # 2. вікно й видима область
    t.eq(f.sens_fb_init(64, 48), 0, 'T03 fb_init(64,48) -> 0')
    wid = f.sens_window_create(0, 0, 32, 16)
    t.check(wid > 0, 'T04 window_create повертає додатний id')
    rid = f.sens_window_visible_region(wid)
    t.check(rid >= 0, 'T05 visible_region повертає id регіону')
    t.eq(f.sens_region_area(rid), 32 * 16, 'T06 площа видимої області = 512')

    # 3. пересування невідомого вікна
    t.eq(f.sens_window_move(9999, 0, 0, 10, 10), ERR_NOT_FOUND,
         'T07 window_move з невідомим id -> ERR_NOT_FOUND')

    # 4. площа, об\'єднання, перетин, різниця
    a = f.sens_region_rect(0, 0, 10, 10)          # 100
    b = f.sens_region_rect(20, 0, 30, 10)         # 100
    c = f.sens_region_rect(5, 5, 15, 15)          # 100
    t.eq(f.sens_region_area(a), 100, 'T08 площа прямокутника 10x10 = 100')
    u = f.sens_region_union(a, b)
    t.eq(f.sens_region_area(u), 200, 'T09 об\'єднання двох прямокутників = 200')
    it = f.sens_region_intersect(a, c)
    t.eq(f.sens_region_area(it), 25, 'T10 перетин = 25')
    d = f.sens_region_diff(a, f.sens_region_rect(0, 0, 4, 10))
    t.eq(f.sens_region_area(d), 60, 'T11 різниця 100 - 40 = 60')

    # 5. заповнення відрізка з відсіканням
    clip = f.sens_region_rect(0, 0, 10, 10)
    t.eq(f.sens_fb_set_clip(clip), 0, 'T12 fb_set_clip -> 0')
    t.eq(f.sens_fb_clear(), 0, 'T13 fb_clear -> 0')
    t.eq(f.sens_fb_fill_span(0, 32, 2, 1), 0, 'T14 fill_span(0,32,2) -> 0')
    ok = (f.sens_fb_get_pixel(0, 2) == 1 and f.sens_fb_get_pixel(9, 2) == 1
          and f.sens_fb_get_pixel(10, 2) == 0 and f.sens_fb_get_pixel(31, 2) == 0
          and f.sens_fb_get_pixel(0, 3) == 0 and f.sens_fb_get_pixel(0, 12) == 0)
    t.check(ok, 'T15 відрізок обрізано регіоном і рядком')
    t.eq(f.sens_fb_get_pixel(1000, 0), 0, 'T16 get_pixel поза екраном -> 0')
    t.eq(f.sens_fb_fill_span(10, 4, 0, 1), ERR_BAD_RANGE,
         'T17 fill_span з x2 < x1 -> ERR_BAD_RANGE')

    # 6. подвійна інверсія відновлює стан
    whole = f.sens_region_rect(0, 0, 64, 48)
    f.sens_fb_set_clip(whole)
    f.sens_fb_clear()
    f.sens_fb_fill_span(0, 16, 0, 1)
    before = [f.sens_fb_get_pixel(x, 0) for x in range(16)]
    f.sens_fb_invert_span(0, 16, 0)
    mid = [f.sens_fb_get_pixel(x, 0) for x in range(16)]
    f.sens_fb_invert_span(0, 16, 0)
    after = [f.sens_fb_get_pixel(x, 0) for x in range(16)]
    t.check(mid != before and after == before,
            'T18 інверсія двічі поспіль -> початковий стан')

    # 7. купа: виділення й звільнення
    t.eq(f.sens_heap_init(512), 0, 'T19 heap_init(512) -> 0')
    h1 = f.sens_heap_alloc(16)
    t.check(h1 > 0, 'T20 heap_alloc(16) повертає handle')
    t.eq(f.sens_heap_release(h1), 0, 'T21 heap_release живого handle -> 0')
    t.eq(f.sens_heap_release(h1), ERR_DEAD_HANDLE,
         'T22 heap_release звільненого handle -> ERR_DEAD_HANDLE')

    # 8. байти в буфер і назад
    h2 = f.sens_heap_alloc(8)
    src = f.sens_buf_new(8)
    for i in range(4):
        f.sens_buf_put_byte(src, i, 0xA0 + i)
    t.eq(f.sens_heap_transfer(h2, 0, 4, src, DIR_TO_HEAP), 0,
         'T23 transfer буфер -> купа -> 0')
    dst = f.sens_buf_new(4)
    t.eq(f.sens_heap_transfer(h2, 0, 4, dst, DIR_FROM_HEAP), 0,
         'T24 transfer купа -> буфер -> 0')
    back = [f.sens_buf_get_byte(dst, i) for i in range(4)]
    t.check(back == [0xA0, 0xA1, 0xA2, 0xA3], 'T25 байти повернулися тими самими')
    t.eq(f.sens_heap_transfer(h2, 0, 9, dst, DIR_FROM_HEAP), ERR_BAD_RANGE,
         'T26 transfer за межами блоку -> ERR_BAD_RANGE')

    # 9. стиснення не рве handle
    t.eq(f.sens_heap_init(256), 0, 'T27 heap_init(256) -> 0')
    ha = f.sens_heap_alloc(16)
    hb = f.sens_heap_alloc(16)
    hc = f.sens_heap_alloc(16)
    b4 = f.sens_buf_new(4)
    for i in range(4):
        f.sens_buf_put_byte(b4, i, 0x11 * (i + 1))
    f.sens_heap_transfer(hb, 0, 4, b4, DIR_TO_HEAP)
    f.sens_heap_release(ha)
    moves = f.sens_heap_compact()
    t.check(moves >= 1, 'T28 compact перемістив хоча б один блок')
    chk = f.sens_buf_new(4)
    t.eq(f.sens_heap_transfer(hb, 0, 4, chk, DIR_FROM_HEAP), 0,
         'T29 після compact handle hb ще живий')
    got = [f.sens_buf_get_byte(chk, i) for i in range(4)]
    t.check(got == [0x11, 0x22, 0x33, 0x44], 'T30 вміст блоку після compact той самий')
    f.sens_heap_release(hb)
    f.sens_heap_release(hc)

    # 10. меню
    res = f.sens_menu_new(100)
    t.eq(res, 100, 'T31 menu_new(100) -> id 100')
    t.eq(f.sens_menu_add_item(res, 0, 'About...', 1), 0,
         'T32 menu_add_item -> 0')
    t.eq(f.sens_menu_add_item(res, 0, '-', 0), 0, 'T33 menu_add_item(роздільник) -> 0')
    t.eq(f.sens_menu_enable(res, 0, 0, 0), 0, 'T34 menu_enable -> 0')
    t.eq(f.sens_menu_enable(res, 5, 0, 1), ERR_BAD_RANGE,
         'T35 menu_enable з поганим menuIdx -> ERR_BAD_RANGE')
    t.eq(f.sens_menu_focus(res, wid), 1, 'T36 menu_focus першого разу -> 1')
    t.eq(f.sens_menu_focus(res, wid), 0, 'T37 menu_focus на той самий ресурс -> 0')
    t.eq(f.sens_menu_focus(777, wid), ERR_NOT_FOUND,
         'T38 menu_focus на невідомий ресурс -> ERR_NOT_FOUND')

    # 11. межі таблиці регіонів
    t.eq(f.sens_region_area(-1), ERR_BAD_RANGE, 'T39 area(-1) -> ERR_BAD_RANGE')
    t.eq(f.sens_region_area(10 ** 6), ERR_BAD_RANGE,
         'T40 area(величезний id) -> ERR_BAD_RANGE')
    t.eq(f.sens_region_area(MAX_REHIONS - 1), ERR_NOT_FOUND,
         'T41 area(вільного запису) -> ERR_NOT_FOUND')
    t.eq(f.sens_region_area(f.sens_region_new()), 0,
         'T42 площа порожнього регіону = 0')

    # 12. ERR_BUFFER_LOCKED: compact під час передачі (модель дає хук)
    hd = f.sens_heap_alloc(8)
    b8 = f.sens_buf_new(8)
    f.sens_buf_put_byte(b8, 0, 7)
    seen = {}

    def hook(model):
        seen['compact'] = model.sens_heap_compact()

    f.transfer_hook = hook
    rc = f.sens_heap_transfer(hd, 0, 1, b8, DIR_TO_HEAP)
    f.transfer_hook = None
    t.check(seen.get('compact') == ERR_BUFFER_LOCKED,
            'T43 compact під час передачі -> ERR_BUFFER_LOCKED')
    t.eq(rc, 0, 'T44 передача попри спробу стиснення -> 0')
    t.eq(f.sens_heap_compact(), 0, 'T45 після передачі буфер розблоковано')

    # 13. піксель і стос вікон
    t.eq(f.sens_fb_put_pixel(3, 3, 1), 0, 'T46 put_pixel -> 0')
    t.eq(f.sens_fb_get_pixel(3, 3), 1, 'T47 піксель увімкнено')
    t.eq(f.sens_fb_put_pixel(3, 3, 0), 0, 'T48 put_pixel(вимкнути) -> 0')
    t.eq(f.sens_fb_get_pixel(3, 3), 0, 'T49 піксель вимкнено')
    wa = f.sens_window_create(0, 0, 20, 10)
    wb = f.sens_window_create(10, 0, 30, 10)
    t.eq(f.sens_region_area(f.sens_window_visible_region(wa)), 100,
         'T50 нижнє вікно перекрите наполовину -> 100')
    t.eq(f.sens_window_raise(wa), 0, 'T51 window_raise -> 0')
    t.eq(f.sens_region_area(f.sens_window_visible_region(wa)), 200,
         'T52 після підняття видно весь прямокутник -> 200')
    t.eq(f.sens_window_destroy(wb), 0, 'T53 window_destroy -> 0')
    t.eq(f.sens_window_move(wb, 0, 0, 5, 5), ERR_NOT_FOUND,
         'T54 move знищеного вікна -> ERR_NOT_FOUND')
    t.eq(f.sens_window_raise(9999), ERR_NOT_FOUND,
         'T55 window_raise з невідомим id -> ERR_NOT_FOUND')

    print('')
    print('%d tests passed' % t.passed)
    if t.failed:
        print('%d tests FAILED' % t.failed)
    return t.failed == 0


if __name__ == '__main__':
    ok = run_tests()
    sys.exit(0 if ok else 1)
