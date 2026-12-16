# Області (regions) — перший шар GUI

**Статус:** Region/Menu/Heap/Windows/Framebuffer/Compositor/View tree host suites пройшли FPC 3.3.1 CI. Це незалежний headless reference core, не production GUI; інтеграція з event loop, LCL та embedded/UEFI залишається окремими gate-ами.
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
- docs/reference/uframebuffer.pas, framebuffer_test.pas, framebuffer_ref.py — 1-bit framebuffer and clipped drawing primitives (17 Python + 17 Pascal tests after odd-width/padding coverage).
- docs/reference/uheap.pas, heap_test.pas, heap_ref.py — Handle/movable heap prototype (13 Python + 13 Pascal tests).
- docs/reference/ucompositor.pas, compositor_test.pas, compositor_ref.py — headless damage compositor (25 Pascal assertions + 5 Python reference tests / 550 deterministic scenarios).
- docs/reference/uviewtree.pas, viewtree_test.pas, viewtree_ref.py — nested View tree, clipping, hit-test, bubbling, capture/focus/cancel (30 Pascal assertions + 7 Python reference suites / 20,051 pixel comparisons).
- docs/reference/uviewdrag.pas, viewdrag_test.pas, viewdrag_ref.py — pointer-capture → window-manager drag → damage → compositor redraw/cancel (18 Pascal assertions + 4 Python reference tests).

**Host CI: PASS.** [Run 48883187703](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883187703) на x86_64 Linux/FPC 3.3.1 пройшов незалежні Python references та всі Pascal GUI suites; View tree має 30/30 Pascal assertions, 7/7 Python suites і 20,051 deterministic pixel comparisons. Попередні окремі host докази compositor-а та artifact policy залишаються прив'язаними до своїх commit SHA. Warnings про managed function-result arrays у базових region/window units — окрема hardening задача.

**Embedded/UEFI: NOT_VERIFIED.** workflow `fpc-parity` зупиняється до compile, оскільки snapshot archive дає SHA-256 `b576c3bf…`, а контрактний pin очікує `06fade98…`. Host success не доводить embedded ABI або QEMU boot.

## Наступні кроки

| # | Крок | Статус / ризик |
|---|---|---|
| 1 | Зберегти host compile+run CI для п'яти reference suites | PASS / виконано |
| 2 | Hardening 1-bit framebuffer: bounds, odd widths, rowBytes, bit order, additional golden tests | bounds + odd-width tail bits перевірено; повний golden/stride acceptance ще відкритий |
| 3 | Compositor: damage tracking + visible-region clipping для перекриття вікон | HOST PASS: 25 Pascal assertions + 550 deterministic Python scenarios; [CI run](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48880977969) |

| 4 | View tree та event routing: hit-test, bubbling, pointer capture, focus, drag | HOST PASS: View 30/30 + drag 18/18 Pascal; event-loop/LCL/UEFI інтеграція відкрита |
| 5 | Menu context: глобальний рядок меню, власник активного документа, command IDs | середній |
| 6 | Інтеграція Handle heap із runtime після pin/unpin та compaction tests | високий |

## Compositor: поєднання damage і видимих шарів

`docs/reference/ucompositor.pas` — headless compositor поверх `uwindows`, `uregion` та `uframebuffer`. Він працює знизу вгору за Z-order і для кожного шару малює лише:

    paint = (window_damage ∩ visible_region)
          ∪ (desktop_damage ∩ visible_region)

Desktop damage спочатку очищається (або обробляється окремим background painter), потім видимі вікна перемальовуються поверх нього. Painter отримує WindowId і bounded row rectangle; реальний clip застосовує compositor через framebuffer. Один рядок кліпу використовується за раз, тому висота damage не обмежена `MAX_BANDS`; рядок з більш ніж `MAX_SPANS` не приймається частково.

Прихована або позаекранна частина window damage зберігається до моменту, коли вона стане видимою. Якщо painter кидає виняток, повний damage поточного вікна ставиться назад у чергу, clip framebuffer відновлюється, а desktop damage не очищається. Перед видаленням останнього вікна у ділянці caller має додати його стару рамку через `CompositorInvalidateDesktop`; це очищає відкритий desktop.

Незалежний `compositor_ref.py` моделює пікселі множинами, а не Pascal region bands: 550 детермінованих випадків перекриття та partial damage. Pascal `compositor_test.pas` перевіряє overlap, clip confinement, deferred occluded damage, desktop redraw, remove/clear, painter failure/retry та off-screen frames (25 assertions). [Hosted CI на commit `2b4ac7e`](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48880977969) пройшов; FPC 3.3.1 компілює `ucompositor.pas` і виконує Pascal suite, Python oracle — 5/5 наборів. Сам compositor не залежить від View tree; окремий View/event шар описаний нижче.
## View tree та маршрутизація подій

`docs/reference/uviewtree.pas` додає nested View tree поверх `uwindows`: один root на вікно, дочірні views, локальні координати відносно батька та порядок додавання як sibling Z-order. `NodeClip` обмежує кожний view його рамкою, усіма рамками предків і рамкою вікна; hit-test також враховує реальну видиму область вікна після перекриття іншими вікнами.

`ViewHitTest` вибирає найглибший видимий view, спочатку за верхнім вікном, потім за найпізніше доданим sibling. `ViewDispatch` маршрутизує pointer down/move/up/cancel, key down/up та focus in/out. Bubbling іде від target до root; handler може зупинити поширення, запросити pointer capture, відпустити capture, запросити focus або заборонити автоматичний focus. Після pointer down автоматично фокусується найглибший focusable view; зміна фокуса породжує focus-out/focus-in, що теж bubble-яться.

Pointer capture зберігає адресата pointer move/up/cancel поза його прямокутником; up/cancel завершує capture. Видалення/приховування/вимкнення піддерева, приховування вікна або повне перекриття не залишають активного keyboard focus чи capture. Клавіатурні події надходять до focused view і bubble-яться до предків.

`viewtree_ref.py` — незалежна геометрична модель через піксельні множини й координатний oracle; вона звірила 20,051 точки у випадкових nested layouts. `viewtree_test.pas` пройшов 30/30 assertions на FPC 3.3.1; Python — 7/7 suites. [Hosted proof](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48883187703).

Window drag інтегровано через `uviewdrag.pas`: явно зареєстрований title-bar handle починає `uwindows` drag, pointer capture зберігає ціль поза старою рамкою, кожний move передає нову рамку в менеджер вікон, а його damage споживає compositor. `pointer-up` завершує drag; `pointer-cancel` повертає початкову рамку і також залишає damage для redraw. Pascal `viewdrag_test.pas` проходить 18/18 assertions; незалежний `viewdrag_ref.py` — 4/4 тести, де incremental redraw порівнюється з full-scene oracle. [Hosted proof](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48884382139).

Межі цього slice: один pointer (без multi-touch IDs), один root на вікно, без повного event loop, hover/click synthesis або accessibility tree. LCL/UEFI backend не входить у host proof.
## Межа SENS

SENS лишається власником семантики. GUI не вводить нових мовних законів і не обходить authority sens/cml. Lisp/SENS політика не отримує raw framebuffer address або raw heap offset — тільки явні обмежені capabilities/handles. Будь-які surface names та проєкції мають пройти канонічну перевірку SENS Contract 12.0; приклади імен у прототипах не є ратифікованим API.

## Межа Lazarus

wsm-lazarus використовується як hosted LCL harness: показати піксельний буфер і передавати події у спільний FPC core. Compositor/region/event logic не залежить від LCL і має збиратися поза IDE; UEFI backend додається лише після host tests.

## Чого тут немає

- Оригінального коду Apple або копій Apple-структур/бінарних форматів.
- Доказів pixel-perfect сумісності з QuickDraw.
- Доказу embedded/UEFI compilation, physical framebuffer output або QEMU GUI.
- Доказу продуктивності на фізичному framebuffer.

## Global Menu Bar host verification — 2026-12-17

`docs/reference/umenubar.pas` and `menubar_test.pas` were compiled and executed
by hosted FPC 3.3.1 on x86_64 Linux in
[workflow 49926929484](https://github.com/juv4uk/wsm-os-lisp/actions/runs/49926929484),
job 153880116664. The Pascal menu suite passed **11/11** tests, including
shared document resources, focus switching without rebuilding, availability
updates, submenu action lookup, separator invariants, and duplicate-action
rejection. The same run passed `windows_test` 13/13 and `heap_test` 13/13.

This remains a **reference-layer host witness**. The global menu is not yet
wired into the production UEFI event loop or compositor; event routing,
command dispatch, and embedded execution remain separate acceptance work.
