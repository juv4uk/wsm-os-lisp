# Області (regions) — перший шар GUI

**Статус:** Python references і п'ять Pascal reference suites успішно пройшли host CI на FPC 3.3.1 (x86_64 Linux). Ці units ще не є production core і не доводять embedded/UEFI сумісність.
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
- docs/reference/umenubar.pas, menubar_test.pas, menubar_ref.py — окремий prototype menu model (11 Python + 11 Pascal tests).
- docs/reference/uwindows.pas, windows_test.pas, windows_ref.py — Z-order, occlusion, drag and dirty-region manager (13 Python + 13 Pascal tests).
- docs/reference/uframebuffer.pas, framebuffer_test.pas, framebuffer_ref.py — 1-bit framebuffer and clipped drawing primitives (14 Python + 14 Pascal tests).
- docs/reference/uheap.pas, heap_test.pas, heap_ref.py — Handle/movable heap prototype (13 Python + 13 Pascal tests).

**Host CI: PASS.** У [успішному GitHub Actions run](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48866316165) FPC 3.3.1 скомпілював і виконав Region 16/16, Menu 11/11, Heap 13/13, Windows 13/13, Framebuffer 14/14 — 67 Pascal assertions. П'ять Python oracle suites також пройшли (65 assertions). Залишилися warnings про managed function-result arrays; це окрема задача hardening.

**Embedded/UEFI: NOT_VERIFIED.** workflow `fpc-parity` зупиняється до compile, оскільки snapshot archive дає SHA-256 `b576c3bf…`, а контрактний pin очікує `06fade98…`. Host success не доводить embedded ABI або QEMU boot.

## Наступні кроки

| # | Крок | Статус / ризик |
|---|---|---|
| 1 | Зберегти host compile+run CI для п'яти reference suites | PASS / виконано |
| 2 | Hardening 1-bit framebuffer: bounds, odd widths, rowBytes, bit order, additional golden tests | наступний механізм |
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
- Доказу embedded/UEFI compilation, physical framebuffer output або QEMU GUI.
- Доказу продуктивності на фізичному framebuffer.
