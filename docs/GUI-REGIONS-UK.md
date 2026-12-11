# Області (regions) — перший шар GUI

**Статус:** специфікація + Python reference (14 тестів) + Pascal reference unit і Pascal test. Pascal unit існує, але ще не в production core; успішну компіляцію в CI поки не підтверджено.
**Джерело ідеї:** загальні алгоритми регіонів/відсікання в ранніх графічних системах; див. [clean-room каталог і специфікацію](APPLE-CLASSIC-GUI-CLEANROOM-2026-12-11.md).
**Ліцензійна межа:** Apple Lisa/MacPaint/QuickDraw джерела не є permissive open source. Тут не зберігається код Apple; цей модуль — незалежна реалізація.

## Навіщо це в цьому репозиторії

**wsm-os-lisp** — це Lisp-машина. Графічний шар їй потрібен, але кадровий буфер без відсікання перемальовує весь екран на кожну подію. Області роблять перемальовування локальним, без апаратного прискорення.

Це найдешевший шар для старту: він тестується без екрана й без заліза.

## Структура даних

Область зберігається не як бітова карта, а як набір горизонтальних смуг:

    TRehion = record
      Ramka: TRect;
      Smuhy: array of record
        Y1, Y2: SmallInt;
        Intervaly: array of SmallInt;  // пари [початок, кінець), парна кількість
      end;
    end;

Парність координат означає «увімкнено / вимкнено». Інтервали в кожній смузі відсортовані, не перетинаються й нормалізовані.

## Інваріанти

1. **Нормалізація.** Після кожної операції сортувати інтервали, зливати перекриття/дотичні інтервали та викидати порожні.
2. **Склеювання сусідніх смуг.** Сусідні діапазони рядків з однаковими X-інтервалами мають бути одним записом.
3. **Порядок малювання — від нижнього вікна до верхнього.** Z-order має бути єдиним джерелом порядку.
4. **Напіввідкриті межі.** Прямокутник — [x1,x2) × [y1,y2); так площа, перетин і суміжність визначаються без подвійного обліку пікселів.

## Алгоритм перемальовування при перекритті

1. При будь-якій зміні геометрії або вмісту додається damage region.
2. Видима область вікна обчислюється як його frame мінус рамки всіх вікон вище в Z-order.
3. Фактичне малювання: paint = visible ∩ damage.
4. Після успішного paint оброблена ділянка вилучається з damage.
5. При переміщенні/зміні розміру інвалідується об'єднання старої й нової рамок.

## Наявні reference-файли

- docs/reference/region_ref.py — незалежний Python oracle, 14 тестів.
- docs/reference/uregion.pas — Pascal reference unit.
- docs/reference/region_test.pas — Pascal tests.
- docs/reference/umenubar.pas, menubar_test.pas, menubar_ref.py — окремий prototype menu model.
- docs/reference/uheap.pas, heap_test.pas, heap_ref.py — Handle/movable heap prototype (13 тестів у Python oracle).

**NOT_VERIFIED:** останній workflow FPC embedded parity зупинився на перевірці SHA-256 завантаженого FPC snapshot archive (archive_checksum_mismatch) перед запуском Pascal GUI tests. Отже, unit tests не пройшли й не провалилися — вони не були виконані. Потрібен справжній успішний CI прогін.

## Наступні кроки

| # | Крок | Статус / ризик |
|---|---|---|
| 1 | Відновити pinned FPC toolchain gate і реально скомпілювати region/menu/heap Pascal tests | BLOCKED / середній |
| 2 | Framebuffer: bounded linear pixel array, pitch, pixel format, clipped fill/copy | наступний механізм |
| 3 | Compositor: damage tracking + visible-region clipping для перекриття вікон | середній |
| 4 | View tree та event routing: hit-test, bubbling, pointer capture, focus, drag | середній |
| 5 | Menu context: глобальний рядок меню, власник активного документа, command IDs | середній |
| 6 | Інтеграція Handle heap із runtime після pin/unpin та compaction tests | високий |

## Межа SENS

SENS лишається власником семантики. GUI не вводить нових мовних законів і не обходить authority sens/cml. Lisp/SENS політика не отримує raw framebuffer address або raw heap offset — тільки явні обмежені capabilities/handles. Будь-які surface names та проєкції мають пройти канонічну перевірку SENS Contract 12.0; приклади імен у прототипах не є ратифікованим API.

## Межа Lazarus

wsm-lazarus використовується як hosted LCL harness: показати піксельний буфер і передавати події у спільний FPC core. Compositor/region/event logic не залежить від LCL і має збиратися поза IDE; UEFI backend додається лише після host tests.

## Чого тут немає

- Оригінального коду Apple або копій Apple-структур/бінарних форматів.
- Доказів pixel-perfect сумісності з QuickDraw.
- Доказу, що Pascal reference units уже скомпільовані на CI.
- Доказу продуктивності на фізичному framebuffer.
