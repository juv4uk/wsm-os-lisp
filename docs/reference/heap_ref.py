#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""heap_ref.py — еталонна (clean-room) реалізація купи з переміщуваними
блоками пам'яті (Handle / heap compaction) для GUI Lisp-машини.

ІДЕЯ
----
Купа — лінійний масив байтів фіксованого розміру. Блоки лежать у ньому
підряд і ніколи не перекриваються. Програма (клієнт купи) НІКОЛИ не тримає
сирий offset блоку — тільки Handle. Handle — це індекс у таблиці master
pointers; master pointer зберігає offset блоку. Коли купа збирає
фрагментацію (compact), вона фізично зсуває блоки вниз і оновлює кожен
master pointer. Handle при цьому не змінюється, тому всі посилання
клієнта лишаються валідними — саме це і є головна властивість структури.

    Handle  ->  master pointer (offset)  ->  байти блоку в купі

Ліцензійна примітка: це clean-room реалізація за власним описом структури.
Жодного рядка з оригінального коду Apple (Inside Macintosh, Lisa OS,
MacPaint) не використано і не може бути використано: ліцензія Apple
забороняє копіювання.

ЗАПУСК
------
    python3 heap_ref.py

Друкує `PASS <назва>` для кожного тесту і в кінці `N tests passed`.
Код виходу 1, якщо хоч один тест провалився.
"""

from __future__ import annotations

# ---------------------------------------------------------------------------
# Помилки
# ---------------------------------------------------------------------------


class HeapError(Exception):
    """Базова помилка купи."""


class InvalidHandle(HeapError):
    """Handle не існує, вже звільнений або ніколи не видавався."""


class HeapOverflow(HeapError, MemoryError):
    """У купі немає місця навіть після compact.

    Успадковує MemoryError, щоб клієнт міг ловити звичайний MemoryError,
    як того вимагає специфікація (переповнення -> MemoryError).
    """


# ---------------------------------------------------------------------------
# Блок
# ---------------------------------------------------------------------------


class Block:
    """Опис блоку в купі.

    offset  — зсув першого байта блоку в масиві купи;
    length  — довжина блоку в байтах (не змінюється після alloc);
    handle  — handle власника, 0 якщо блок вільний;
    free    — True, якщо блок є діркою (вільною ділянкою).
    """

    __slots__ = ("offset", "length", "handle", "free")

    def __init__(self, offset: int, length: int, handle: int = 0, free: bool = True):
        self.offset = offset
        self.length = length
        self.handle = handle
        self.free = free

    def __repr__(self) -> str:  # лише для діагностики в тестах
        kind = "free" if self.free else f"h{self.handle}"
        return f"Block({self.offset}..{self.offset + self.length}, {kind})"


# ---------------------------------------------------------------------------
# Купа
# ---------------------------------------------------------------------------


class Heap:
    """Купа з переміщуваними блоками.

    Інваріанти, які тримає клас (перевіряються check_invariants()):
      1. Блоки впорядковані за offset, ідуть підряд і покривають усю купу
         [0, size) без щілин і перекриттів.
      2. Сусідні вільні блоки завжди злиті в один (немає двох дірок підряд).
      3. Для кожного виданого handle: master[handle] == offset його блоку,
         і цей блок має free == False та handle == цей handle.
      4. Для кожного вільного handle: master[handle] is None.
    """

    def __init__(self, size: int):
        if size <= 0:
            raise ValueError("Heap: розмір купи має бути > 0")
        self.size = size
        self.mem = bytearray(size)
        # спочатку вся купа — одна велика дірка
        self.blocks: list[Block] = [Block(0, size, 0, True)]
        # таблиця master pointers: індекс = handle, значення = offset блоку.
        # Індекс 0 зарезервований як "жодного handle".
        self.master: list[int | None] = [None]
        # стек вільних індексів таблиці master pointers (щоб handle не росли)
        self.free_handles: list[int] = []

    # -- внутрішнє ---------------------------------------------------------

    def _first_fit(self, length: int) -> int:
        """Індекс першої дірки, що вміщає length байтів, або -1."""
        for i, b in enumerate(self.blocks):
            if b.free and b.length >= length:
                return i
        return -1

    def _block_of(self, handle: int) -> Block:
        """Блок, який належить handle. Кидає InvalidHandle, якщо handle мертвий."""
        if (
            not isinstance(handle, int)
            or isinstance(handle, bool)
            or handle <= 0
            or handle >= len(self.master)
            or self.master[handle] is None
        ):
            raise InvalidHandle(f"недійсний handle: {handle!r}")
        for b in self.blocks:
            if not b.free and b.handle == handle:
                return b
        # сюди потрапляємо лише при розсинхронізації таблиці й блоків
        raise InvalidHandle(f"handle {handle} не має блоку (купа розсинхронізована)")

    def _new_handle(self) -> int:
        """Видати новий handle (перевикористати звільнений індекс, якщо є)."""
        if self.free_handles:
            h = self.free_handles.pop()
            self.master[h] = 0
            return h
        h = len(self.master)
        self.master.append(0)
        return h

    def _coalesce(self) -> None:
        """Злити сусідні вільні блоки. Гарантує: немає двох дірок підряд."""
        merged: list[Block] = []
        for b in self.blocks:
            if merged and merged[-1].free and b.free:
                merged[-1].length += b.length
            else:
                merged.append(b)
        self.blocks = merged

    # -- публічний API -----------------------------------------------------

    def alloc(self, length: int) -> int:
        """Виділити блок довжиною length байтів, повернути Handle.

        Гарантує: повернутий handle валідний; блок зайнятий; у купі на один
        зайнятий блок більше; інваріанти купи виконані.
        Стратегія: перша достатня дірка (first fit). Якщо такої немає —
        спробувати compact() і повторити пошук. Якщо і після цього немає —
        HeapOverflow (він же MemoryError).
        """
        if length <= 0:
            raise ValueError("alloc: довжина має бути > 0")
        if length > self.size:
            raise HeapOverflow(f"alloc({length}): блок більший за всю купу ({self.size})")

        idx = self._first_fit(length)
        if idx < 0:
            self.compact()          # спроба зібрати фрагментацію
            idx = self._first_fit(length)
            if idx < 0:
                raise HeapOverflow(
                    f"alloc({length}): немає місця навіть після compact"
                )

        blk = self.blocks[idx]
        if blk.length > length:
            # відрізаємо хвіст дірки в окремий вільний блок
            rest = Block(blk.offset + length, blk.length - length, 0, True)
            blk.length = length
            self.blocks.insert(idx + 1, rest)

        h = self._new_handle()
        blk.free = False
        blk.handle = h
        self.master[h] = blk.offset
        return h

    def release(self, handle: int) -> None:
        """Звільнити блок за handle: блок стає діркою, master pointer стирається.

        Гарантує: handle після цього недійсний (повторний release або read
        дасть InvalidHandle); сусідні дірки злиті; дані в купі не читаються.
        """
        blk = self._block_of(handle)
        blk.free = True
        blk.handle = 0
        self.master[handle] = None
        self.free_handles.append(handle)
        self._coalesce()

    def compact(self) -> list[tuple[int, int, int]]:
        """Зсунути всі зайняті блоки вниз, до початку купи.

        Гарантує:
          * зайняті блоки йдуть підряд від offset 0, у тому самому порядку;
          * кожен master pointer оновлено (не лише перший) — для КОЖНОГО
            зсунутого блоку master[handle] дорівнює новому offset;
          * вміст блоків не змінився (копіювання через тимчасовий буфер,
            бо ділянки можуть перекриватися);
          * handle не змінюються, тому посилання клієнта лишаються валідними.
        Повертає список переміщень [(handle, from_offset, to_offset), ...]
        лише для блоків, які справді зсунулися.
        """
        moves: list[tuple[int, int, int]] = []
        dest = 0
        kept: list[Block] = []

        for blk in self.blocks:
            if blk.free:
                continue
            if blk.offset != dest:
                # тимчасовий буфер: dest..dest+len може перекриватися з
                # from..from+len, тому копіюємо спочатку назовні
                tmp = bytes(self.mem[blk.offset:blk.offset + blk.length])
                self.mem[dest:dest + blk.length] = tmp
                moves.append((blk.handle, blk.offset, dest))
                blk.offset = dest
            # master pointer оновлюємо завжди — навіть якщо блок уже на місці
            self.master[blk.handle] = dest
            dest += blk.length
            kept.append(blk)

        if dest < self.size:
            kept.append(Block(dest, self.size - dest, 0, True))

        self.blocks = kept
        return moves

    def write(self, handle: int, data) -> int:
        """Записати байти у блок handle з його початку.

        Гарантує: у купу записано рівно len(data) байтів; сусідні блоки не
        зачеплені; повертає кількість записаних байтів. Якщо data довші за
        блок — ValueError (дані не обрізаються мовчки).
        """
        blk = self._block_of(handle)
        data = bytes(data)
        if len(data) > blk.length:
            raise ValueError(
                f"write: {len(data)} байтів не влазить у блок {handle} "
                f"(довжина {blk.length})"
            )
        self.mem[blk.offset:blk.offset + len(data)] = data
        return len(data)

    def read(self, handle: int, count: int | None = None) -> bytes:
        """Прочитати count байтів блоку handle (за замовчуванням — увесь блок).

        Гарантує: повернуто копію байтів; читання за межі блоку неможливе
        (ValueError); після release читання дає InvalidHandle.
        """
        blk = self._block_of(handle)
        if count is None:
            count = blk.length
        if count < 0 or count > blk.length:
            raise ValueError(
                f"read: {count} байтів поза блоком {handle} (довжина {blk.length})"
            )
        return bytes(self.mem[blk.offset:blk.offset + count])

    # -- допоміжне для тестів і діагностики --------------------------------

    def offset_of(self, handle: int) -> int:
        """Поточний offset блоку за master pointer. Гарантує: handle валідний."""
        self._block_of(handle)          # перевірка валідності handle
        off = self.master[handle]
        assert off is not None
        return off

    def free_bytes(self) -> int:
        """Скільки байтів купи вільно загалом (сума всіх дірок)."""
        return sum(b.length for b in self.blocks if b.free)

    def largest_hole(self) -> int:
        """Розмір найбільшої дірки — стільки можна виділити без compact."""
        return max((b.length for b in self.blocks if b.free), default=0)

    def used_bytes(self) -> int:
        """Скільки байтів купи зайнято."""
        return sum(b.length for b in self.blocks if not b.free)

    def check_invariants(self) -> None:
        """Перевірити всі інваріанти купи. Кидає AssertionError на порушенні."""
        pos = 0
        for b in self.blocks:
            assert b.offset == pos, f"блоки не йдуть підряд: {self.blocks}"
            assert b.length > 0, f"блок нульової довжини: {self.blocks}"
            pos += b.length
        assert pos == self.size, f"блоки покривають {pos} з {self.size} байтів"

        for i in range(len(self.blocks) - 1):
            assert not (self.blocks[i].free and self.blocks[i + 1].free), \
                f"дві дірки підряд не злиті: {self.blocks}"

        live = set()
        for b in self.blocks:
            if b.free:
                assert b.handle == 0, "вільний блок має handle != 0"
            else:
                assert b.handle > 0, "зайнятий блок без handle"
                live.add(b.handle)

        for h in range(1, len(self.master)):
            off = self.master[h]
            if off is None:
                assert h not in live, f"handle {h} без master pointer, але блок живий"
                continue
            assert h in live, f"master pointer {h} вказує на неіснуючий блок"
            blk = self._block_of(h)
            assert blk.offset == off, (
                f"master pointer {h} = {off}, а блок лежить на {blk.offset}"
            )
        assert live == {h for h in range(1, len(self.master)) if self.master[h] is not None}


# ---------------------------------------------------------------------------
# Тести
# ---------------------------------------------------------------------------

TESTS: list = []


def test(fn):
    """Декоратор: зареєструвати тест."""
    TESTS.append(fn)
    return fn


def _heap(size: int) -> Heap:
    h = Heap(size)
    h.check_invariants()
    return h


@test
def test_01_alloc_write_read():
    """alloc + write + read повертає ті самі байти."""
    h = _heap(64)
    p = h.alloc(16)
    payload = bytes(range(16))
    assert h.write(p, payload) == 16
    assert h.read(p) == payload
    assert h.read(p, 4) == payload[:4]
    assert h.offset_of(p) == 0
    assert h.used_bytes() == 16 and h.free_bytes() == 48
    h.check_invariants()


@test
def test_02_two_blocks_independent():
    """Два блоки незалежні: запис в один не зачіпає другий."""
    h = _heap(64)
    a = h.alloc(8)
    b = h.alloc(8)
    assert a != b
    h.write(a, b"AAAAAAAA")
    h.write(b, b"BBBBBBBB")
    assert h.read(a) == b"AAAAAAAA"
    assert h.read(b) == b"BBBBBBBB"
    # перезапис частини першого блоку не псує другий
    h.write(a, b"zz")
    assert h.read(a, 2) == b"zz"
    assert h.read(b) == b"BBBBBBBB"
    # і блоки не перекриваються
    assert h.offset_of(b) >= h.offset_of(a) + 8
    h.check_invariants()


@test
def test_03_handle_survives_compact():
    """Handle лишається валідним ПІСЛЯ compact: адреса змінилась, дані цілі."""
    h = _heap(32)
    a = h.alloc(8)
    b = h.alloc(8)
    h.write(a, b"01234567")
    h.write(b, b"abcdefgh")
    old_off_b = h.offset_of(b)
    assert old_off_b == 8

    h.release(a)                 # дірка на початку купи
    moves = h.compact()

    new_off_b = h.offset_of(b)
    assert new_off_b == 0, f"блок b мав зсунутись на 0, а він на {new_off_b}"
    assert new_off_b != old_off_b, "адреса блоку мала змінитись"
    assert (b, old_off_b, new_off_b) in moves, f"немає переміщення b у {moves}"
    # handle той самий, дані ті самі
    assert h.read(b) == b"abcdefgh"
    h.check_invariants()


@test
def test_04_compact_updates_all_master_pointers():
    """compact оновлює master pointer для ВСІХ зсунутих блоків, не лише першого."""
    h = _heap(32)
    a = h.alloc(4)      # 0..4
    b = h.alloc(4)      # 4..8
    c = h.alloc(4)      # 8..12
    d = h.alloc(4)      # 12..16
    for i, p in enumerate((a, b, c, d)):
        h.write(p, bytes([0x10 + i]) * 4)

    h.release(a)        # дірка 0..4
    h.release(c)        # дірка 8..12
    moves = h.compact()

    # зсунулись саме b (4 -> 0) і d (12 -> 4), тобто два блоки, не один
    moved = {m[0] for m in moves}
    assert moved == {b, d}, f"очікували переміщення {b, d}, отримали {moves}"
    # живих блоків лишилось два (b і d), по 4 байти, тому вони пакуються
    # щільно: b на 0, d на 4
    assert h.offset_of(b) == 0, f"b на {h.offset_of(b)}, очікували 0"
    assert h.offset_of(d) == 4, f"d на {h.offset_of(d)}, очікували 4"
    # master pointers усіх живих handle вказують на нові місця
    assert h.master[b] == 0 and h.master[d] == 4, h.master
    # і дані поїхали разом з блоками
    assert h.read(b) == bytes([0x11]) * 4
    assert h.read(d) == bytes([0x13]) * 4
    # зайняті блоки йдуть підряд від нуля
    assert h.blocks[0].offset == 0 and h.blocks[0].length == 4
    assert h.blocks[1].offset == 4 and h.blocks[1].length == 4
    assert h.largest_hole() == 24
    h.check_invariants()


@test
def test_05_fragmentation_compaction_enables_alloc():
    """Фрагментація: 4 блоки по 8 у купі 32; звільнити 2-й і 4-й -> alloc(16)
    не влазить; після compact влазить."""
    h = _heap(32)
    blocks = [h.alloc(8) for _ in range(4)]
    assert [h.offset_of(p) for p in blocks] == [0, 8, 16, 24]

    h.release(blocks[1])        # 8..16
    h.release(blocks[3])        # 24..32
    h.check_invariants()

    # вільно 16 байтів, але єдиним шматком лише 8 — 16 не влазить
    assert h.free_bytes() == 16
    assert h.largest_hole() == 8, "найбільша дірка має бути 8"
    assert h.largest_hole() < 16

    moves = h.compact()
    assert len(moves) == 1, f"мав зсунутись рівно один блок, отримали {moves}"
    assert h.largest_hole() == 16

    big = h.alloc(16)           # тепер влазить
    assert h.offset_of(big) == 16
    assert h.free_bytes() == 0
    h.check_invariants()


@test
def test_05b_alloc_auto_compacts():
    """alloc сам викликає compact, якщо дірки немає (без явного compact)."""
    h = _heap(32)
    blocks = [h.alloc(8) for _ in range(4)]
    h.release(blocks[1])
    h.release(blocks[3])
    assert h.largest_hole() == 8
    big = h.alloc(16)           # має пройти завдяки автоматичному compact
    assert h.read(big) == b"\x00" * 16
    h.check_invariants()


@test
def test_06_overflow_raises():
    """Переповнення -> MemoryError (і після невдалого alloc купа не зіпсована)."""
    h = _heap(32)
    p = h.alloc(24)
    h.write(p, b"x" * 24)
    assert h.largest_hole() == 8

    raised = False
    try:
        h.alloc(16)             # compact не допоможе: 8 < 16
    except MemoryError:
        raised = True
    assert raised, "alloc(16) у купі на 32 з одним блоком 24 мав кинути MemoryError"

    # блок більший за всю купу
    raised = False
    try:
        h.alloc(33)
    except MemoryError:
        raised = True
    assert raised, "alloc(33) у купі на 32 мав кинути MemoryError"

    # купа після невдач не зіпсована
    assert h.read(p) == b"x" * 24
    h.check_invariants()


@test
def test_07_data_survives_repeated_compacts():
    """Дані блоків не псуються після кількох compact поспіль."""
    h = _heap(64)
    handles = []
    for i in range(8):
        p = h.alloc(4)
        h.write(p, bytes([0xA0 + i]) * 4)
        handles.append(p)
    # звільняємо кожен другий -> багато дрібних дірок
    for i in (0, 2, 4, 6):
        h.release(handles[i])
    h.check_invariants()

    for round_no in range(3):
        h.compact()
        h.check_invariants()
        for i in (1, 3, 5, 7):
            assert h.read(handles[i]) == bytes([0xA0 + i]) * 4, (
                f"дані блоку {i} зіпсовано на compact #{round_no + 1}"
            )
        # зайняті блоки підряд: 4 блоки по 4 = 16 байтів на початку
        assert h.used_bytes() == 16
        assert h.largest_hole() == 48
        assert [h.offset_of(handles[i]) for i in (1, 3, 5, 7)] == [0, 4, 8, 12]

    # після кількох compact купа все ще працює
    p = h.alloc(32)
    h.write(p, b"Q" * 32)
    assert h.read(p) == b"Q" * 32
    h.check_invariants()


@test
def test_08_release_unknown_handle_raises():
    """release неіснуючого handle -> помилка."""
    h = _heap(32)
    for bad in (0, 1, 999):
        raised = False
        try:
            h.release(bad)
        except InvalidHandle:
            raised = True
        assert raised, f"release({bad}) мав кинути InvalidHandle"

    # після звільнення handle стає недійсним, повторний release — помилка
    p = h.alloc(8)
    h.release(p)
    raised = False
    try:
        h.release(p)
    except InvalidHandle:
        raised = True
    assert raised, "повторний release того самого handle мав кинути InvalidHandle"
    h.check_invariants()


@test
def test_09_read_write_after_release_fails():
    """Після release handle мертвий: read і write дають помилку."""
    h = _heap(32)
    p = h.alloc(8)
    h.release(p)
    for op in (lambda: h.read(p), lambda: h.write(p, b"x")):
        raised = False
        try:
            op()
        except InvalidHandle:
            raised = True
        assert raised, "звернення до звільненого handle мало кинути InvalidHandle"


@test
def test_10_write_read_bounds_checked():
    """write/read за межі блоку -> ValueError (без мовчазного обрізання)."""
    h = _heap(32)
    p = h.alloc(4)
    for op in (lambda: h.write(p, b"12345"), lambda: h.read(p, 5), lambda: h.read(p, -1)):
        raised = False
        try:
            op()
        except ValueError:
            raised = True
        assert raised, "вихід за межі блоку мав кинути ValueError"
    # рівно в межах — можна
    h.write(p, b"1234")
    assert h.read(p, 4) == b"1234"


@test
def test_11_free_blocks_coalesce_and_handles_reuse():
    """Сусідні дірки зливаються; звільнений handle перевикористовується."""
    h = _heap(32)
    a = h.alloc(8)
    b = h.alloc(8)
    c = h.alloc(8)
    assert len(h.blocks) == 4        # 3 зайняті + хвіст 8
    h.release(a)
    h.release(b)                     # a і b сусідні -> одна дірка 16
    h.check_invariants()
    assert h.blocks[0].free and h.blocks[0].length == 16, h.blocks
    # три блоки: дірка 0..16, зайнятий c 16..24, хвіст-дірка 24..32
    assert len(h.blocks) == 3, h.blocks
    assert h.blocks[2].free and h.blocks[2].offset == 24

    master_len_before = len(h.master)
    d = h.alloc(16)                  # має взяти дірку без compact
    assert h.offset_of(d) == 0
    # handle перевикористано зі стека вільних (LIFO: останній звільнений —
    # b — видається першим), таблиця master pointers не виросла
    assert d in (a, b), f"handle мав бути перевикористаний ({a} або {b}), отримали {d}"
    assert d == b, f"очікували LIFO-перевикористання handle {b}, отримали {d}"
    assert len(h.master) == master_len_before, "таблиця master pointers не мала вирости"
    assert h.read(c) == b"\x00" * 8
    h.check_invariants()


@test
def test_12_empty_heap_after_release_all():
    """Після звільнення всіх блоків купа — одна дірка на весь розмір."""
    h = _heap(32)
    ps = [h.alloc(8) for _ in range(4)]
    for p in ps:
        h.release(p)
    h.check_invariants()
    assert len(h.blocks) == 1 and h.blocks[0].free and h.blocks[0].length == 32
    assert h.free_bytes() == 32 and h.used_bytes() == 0
    assert h.compact() == [], "compact порожньої купи не має нічого зсувати"


# ---------------------------------------------------------------------------
# Раннер
# ---------------------------------------------------------------------------


def main() -> int:
    print("heap_ref: еталонна купа з переміщуваними блоками (Handle)")
    print(f"тестів зареєстровано: {len(TESTS)}")
    print("-" * 60)

    passed = 0
    failed = 0
    for fn in TESTS:
        name = fn.__name__
        try:
            fn()
        except Exception as exc:  # noqa: BLE001 — раннер має показати будь-яку помилку
            failed += 1
            print(f"FAIL {name}")
            print(f"     {type(exc).__name__}: {exc}")
        else:
            passed += 1
            print(f"PASS {name}")

    print("-" * 60)
    if failed:
        print(f"{passed} passed, {failed} FAILED")
        return 1
    print(f"{passed} tests passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
