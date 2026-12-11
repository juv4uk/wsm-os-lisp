# Apple Lisa / Classic Macintosh GUI — каталог і clean-room специфікація

**Дата перевірки:** 2026-12-11  
**Ціль:** незалежна піксельна GUI-підсистема Lisp-машини у `juv4uk/wsm-os-lisp`, Free Pascal як реалізаційний механізм, SENS як власник семантики.

> Це каталог перевірених публічних посилань і технічна специфікація, а не юридичний висновок. «Публічний репозиторій» не означає «open source». Не можна трактувати завантажуваність Apple-матеріалів як дозвіл на включення їх до продукту або повторне розповсюдження.

## 1. Каталог історичних джерел і сучасних інструментів

| Проєкт | Мова / вміст | Ліцензія або статус прав | Придатність |
|---|---|---|---|
| [azumanga/apple-lisa](https://github.com/azumanga/apple-lisa) | Lisa OS 3.1; `LISA_OS`, `Lisa_Toolkit`, `APPS`, `DICT`; Lisa Pascal, Clascal, MC68000 ASM | У корені лежить **Apple Academic License Agreement**: лише non-commercial academic research, education, personal study. Забороняє redistributing/publishing/sublicensing/selling/transferring; є license-back Apple на модифікації. Це **не OSI open source**. | Історичне вивчення в межах умов ліцензії. Не використовувати як донор файлів для продукту, що розповсюджується. |
| [Computer History Museum — MacPaint](https://github.com/computerhistory/Historical-Source-Code-MacPaint-Repository) | MacPaint 1.3; Apple Pascal і 68000 ASM. README вказує 5 822 рядки Pascal та 3 583 рядки ASM. | `COPYRIGHT.TXT`: © 1984 Apple Inc., тільки non-commercial use; CHM описує матеріал як educational/research, as-is. Не OSI license. | Вивчення алгоритмічних задач растрового редактора; не копіювати код у власний продукт. |
| [Computer History Museum — QuickDraw](https://github.com/computerhistory/Historical-Source-Code-Quick-Draw-Repository) | Оригінальний QuickDraw source archive; README CHM вказує 17 101 рядок у 36 файлах 68000 assembly. | `COPYRIGHT.TXT`: © 1984 Apple Inc., тільки non-commercial use. Не OSI license. | Історичне дослідження; не джерело для розповсюджуваної реалізації. |
| [jrk/QuickDraw](https://github.com/jrk/QuickDraw) | Дзеркало/реконструкція QuickDraw source tree, переважно ASM/Pascal. | Похідний від CHM/Apple матеріалу; не виявлено окремого дозволу, який скасовує початкові обмеження. | Лише навігаційна копія для дослідження. |
| [rochus-keller/LisaPascal](https://github.com/rochus-keller/LisaPascal) | C++/Qt/LeanQt; Lisa Pascal + Clascal + MC68000 assembler lexer/parser, preprocessor, overlay VFS, AST/code navigator, cross-reference. | У репозиторії є GPLv3, LGPLv2.1 та LGPLv3 license files. Перед повторним використанням перевіряти ліцензію конкретного файла й залежностей; не вважати весь tree однорідним без per-file audit. | Найкращий інструмент для розбору синтаксису/структури. README описує транспіляцію у Free Pascal як feature in evaluation, а не готовий підтримуваний компілятор. |
| [alexthecat123/LisaSourceCompilation](https://github.com/alexthecat123/LisaSourceCompilation) | Python/build scripts, патчі й інструкції компіляції Lisa OS. | README прямо пояснює, що оригінальний Lisa OS source не включений через Apple Academic License. Окремої ліцензії на весь набір скриптів не підтверджено. | Методика відтворення збірки; не вважати репозиторій відкритим дзеркалом вихідників. |
| [alexthecat123/LisaFPGA](https://github.com/alexthecat123/LisaFPGA) | SystemVerilog реконструкція апаратури Apple Lisa у FPGA: CPU/IO/плати, відео та HDMI, USB keyboard/mouse. | README називає проєкт fully open-source, але в перевіреному root tree немає `LICENSE`/SPDX; це **не підтверджений дозвіл на повторне використання**. Додатково перевіряти notices вкладених 6502/68k/HDMI IP. | Апаратна архітектура/емуляційний контрольний стенд, не Lisa Pascal GUI framework і не джерело алгоритмів вікон. |
| [brouhaha/lisaio](https://github.com/brouhaha/lisaio) | Assembly/disassembly прошивок I/O-процесора Lisa, Twiggy та Sony floppy. | У репозиторії не виявлено явної ліцензії на повторне використання; оригінальні firmware та авторські коментарі мають окреме походження. | Реверс-інжиніринг I/O; не GUI-код. |
| [steventroughtonsmith/InsideMacintosh](https://github.com/steventroughtonsmith/InsideMacintosh) | Невеликий репозиторій-приклад Pascal, не повний оцифрований корпус Inside Macintosh. | Окремої ліцензії/дозволу на документацію не виявлено. | Орієнтир для event/window/menu концепцій; не повний архів документації. |
| [rayarachelian/lisaem](https://github.com/rayarachelian/lisaem) | C/C++ Lisa emulator на wxWidgets; емуляція системи та пристроїв Lisa, дискові інструменти. | **Суперечливі notices:** `LICENSE.txt` називає власний код GPL v2, далі — GPL v3; `COPYING` містить текст GPL v2. Зовнішні компоненти мають власні умови. Не вважати весь tree однозначно ліцензованим однією версією без file-level audit. | Дуже корисний емулятор для системної перевірки; GUI LisaEm не замінює наш pixel compositor. ROM, disk images та Lisa OS мають окремі права. |
| [wiesmann/QuickDrawViewer](https://github.com/wiesmann/QuickDrawViewer) | Swift; PICT/QuickDraw v1/v2 parser, рендеринг через Core Graphics, export PDF; підтримує shapes, regions, text, patterns, bitmaps, MacPaint/PNTG і низку вкладених форматів. | Apache-2.0 (`License.txt`). | Вільний reference для формату/тестових fixtures. Автор прямо зазначає, що це не pixel-perfect QuickDraw renderer. |
| [defano/jmonet](https://github.com/defano/jmonet) | Java; paint tools для Swing/JavaFX: brushes, selections, transforms, copy/paste, undo/redo. | У відомому root tree є `LICENSE.txt`; не встановлено її текст у цій перевірці — перед reuse обов'язково звірити файл. | Концепти інструментів растрового редактора; не система вікон Lisa. |
| [dbrant/imageformats](https://github.com/dbrant/imageformats) | C#/.NET; decoder MacPaint `.MAC` та багатьох інших форматів, повертає pixel buffer. | README вказує MIT. | Корисний для незалежних MacPaint fixtures та тестів декодування; не GUI framework. |
| [fuzziqersoftware/resource_dasm](https://github.com/fuzziqersoftware/resource_dasm) | C++: resource-fork/MacBinary/AppleSingle parser, resource extractor, 68K assembler/disassembler/emulator, PICT decoder (із fallback на Netpbm для складних операцій). | MIT. | Один із найкорисніших відкритих інструментів для resource forks і PICT fixtures; не GUI toolkit. |
| [victorlobe/PICTomatic](https://github.com/victorlobe/PICTomatic) | Swift/Cocoa macOS app для пакетного перетворення PICT у PNG/JPEG/TIFF/HEIC/PDF; конвертацію делегує системній утиліті `sips`. | MIT. | Готовий приклад UX для файлового конвертера, але не переносний decoder і не реалізація QuickDraw. |
| [mbessey/p-system-tools](https://github.com/mbessey/p-system-tools) | Rust workspace із `p-filer` (читання/запис Apple Pascal disk image) і `p-code` (аналіз UCSD p-System linked code). | MIT; README позначає проєкт work-in-progress. | Найбільш прямий невеликий сучасний Apple Pascal disk/p-code utility у цій вибірці; не Lisa Pascal/Clascal compiler. |
| [slapdau/apple-pascal-time](https://github.com/slapdau/apple-pascal-time) | Apple Pascal для Apple II; Pascal interface/host program плюс зовнішні assembly-процедури RTC та системних global variables. | Apache-2.0 (`LICENSE`). | Малий приклад межі Pascal ↔ 6502 assembly та роботи з системними глобальними змінними; не GUI/toolkit. |
| [ivanizag/apple2-activities](https://github.com/ivanizag/apple2-activities) | Go-документація/сценарії для izapple2; має Apple Pascal guide та приклади `.pas` (включно з 2048), запуск/компіляцію в UCSD p-System. | Root `LICENSE` не знайдено у перевіреному tree; дозволу на reuse прикладів не підтверджено. | Навчальна документація й практичні сценарії Apple Pascal; це не компілятор і не GUI runtime. |
| [rochus-keller/FreePascal](https://github.com/rochus-keller/FreePascal) | C++/Qt; parser і code browser для Free Pascal 3.2.2 grammar. | Репозиторій має окремі license files; перевіряти файли і залежності перед reuse. | Інструментальний приклад parser pipeline, не FPC compiler і не Pascal code. |
| [rochus-keller/EbnfStudio](https://github.com/rochus-keller/EbnfStudio), [LeanQt](https://github.com/rochus-keller/LeanQt), [BUSY](https://github.com/rochus-keller/BUSY) | Grammar authoring/generation, Qt-compatible toolkit, build system; застосовуються LisaPascal toolchain. | Ліцензії та сторонні залежності перевіряти окремо перед включенням. | Допоміжні інструменти для аналізатора, а не частина GUI runtime. |
| [jdykstra/ucsd-psystem-xc](https://github.com/jdykstra/ucsd-psystem-xc) | C; UCSD Pascal cross-compiler, assembler, linker, disassembler, tools for p-code files. | GPL-3.0-or-later у README. | Референс p-code compiler/toolchain; не Apple Lisa compiler. |
| [jdykstra/ucsd-psystem-vm](https://github.com/jdykstra/ucsd-psystem-vm) | C; UCSD p-System virtual machine / p-code interpreter. | GPL-2.0 згідно з LICENSE. | Дослідницька VM для Apple II / UCSD p-System сумісності. |
| [jdykstra/ucsd-psystem-os](https://github.com/jdykstra/ucsd-psystem-os) | UCSD p-System self-hosting system sources. | У цьому огляді не завершено перевірку ліцензії всіх компонентів. | Історичний Pascal OS/toolchain, не графічний Lisa GUI. |
| [fpc/FPCSource — packages/fv](https://github.com/fpc/FPCSource/tree/main/packages/fv) | Free Pascal Free Vision: Pascal units, examples, text-mode views, windows, menus and events. | FPC RTL/package license: LGPL із linking exception (див. `COPYING.FPC`). Конкретні units можуть мати додаткові notices. | Прямий Pascal-приклад event/view/menu API, але це **текстовий TUI**, не піксельний compositor. |
| [unxed/TV3](https://github.com/unxed/TV3) | Free Pascal класова реалізація Turbo Vision, UTF-8, terminal backends. | MIT для власних файлів; перекладені файли похідні від `magiblot/tvision` мають зберігати його окремі notices/умови. | Дуже корисно для TUI/подій/вікон; не піксельна графіка. |
| [magiblot/tvision](https://github.com/magiblot/tvision) | C++; сучасний cross-platform Turbo Vision 2.0, terminal UI. | Перевіряти LICENSE/COPYRIGHT конкретної версії та Borland notices. | Еталон сучасного текстового TUI, не GUI framebuffer. |



### Додаткова межа Apple II та апаратних реконструкцій

`LisaFPGA` варто включити до історичного корпусу як незалежний HDL/board reconstruction reference; він може допомогти з перевіркою машинної поведінки Lisa, але не є програмною реалізацією QuickDraw, Lisa Toolkit або MacApp. `apple2-activities` корисний, щоб відтворювати Apple Pascal/UCSD p-System лабораторні сценарії та приклади, але його навчальні `.pas` listings треба трактувати як матеріал із невстановленими умовами reuse. `apple-pascal-time` має окрему Apache-2.0 ліцензію і демонструє вузьку Pascal/assembly інтеграцію Apple II, а не GUI архітектуру.

### MacApp і межа пошуку

Пошуком не підтверджено окремого GitHub-репозиторію, який надає оригінальний MacApp source як вільно ліцензоване ПЗ. Водночас Bitsavers має [MacApp 2.0b5 Source Listings](https://bitsavers.trailing-edge.com/pdf/apple/mac/developer/MacApp_2.0/MacApp_2.0b5_Source_Listings_19880920.pdf): 482-сторінкові cross-reference лістинги Pascal source з `TApplication`, `TDocument`, `TView`, `TWindow`, `TCommand`, `UMemory`, `UMenuSetup`, controls, scroller та ін. Супровідний лист Apple Licensing прямо каже, що ці лістинги не дають права на розповсюдження; історичний лист описує окрему щорічну угоду і внесок для поширення application object code у 1988 році. Це не свідчить, що така угода доступна або чинна сьогодні. Отже, MacApp — дослідницьке джерело, не донор реалізації.

Пошук не доводить, що перераховано абсолютно кожен GitHub fork/mirror. Це каталог перевірених основних збігів, а не гарантія глобальної повноти. Публічні копії без чіткої LICENSE позначені як такі, що не мають підтвердженого дозволу на reuse.

## 2. Юридично важливе розділення

1. **Publicly downloadable ≠ open source.** Apple Lisa OS, MacPaint і QuickDraw джерела доступні для дослідження під окремими обмежувальними умовами, а не за MIT/BSD/GPL.
2. Apple Academic License для Lisa дозволяє використання/модифікацію тільки для non-commercial academic research, education та personal study. Вона забороняє оприлюднювати й розповсюджувати Apple Software; зміни отримують ліцензію-back на користь Apple. Це несумісно з припущенням, що отриманий таким способом код можна покласти в загальнодоступний продукт.
3. CHM MacPaint/QuickDraw source має окремі notices: non-commercial use only. Доступність через GitHub не скасовує notice.
4. Якщо потрібен суворий clean-room процес для коду, який буде публічно розповсюджуватися, дослідницький опис має спиратися на незалежно доступні специфікації та загальновідомі алгоритми, а реалізатор не повинен отримувати заборонені вихідники чи їхні фрагменти. Цей документ не є сертифікатом clean-room separation і не замінює юридичної перевірки.
5. Цей документ сам по собі не встановлює юридично достатньої clean-room separation. Автор дослідження бачив матеріали з обмеженими умовами; перед подальшим незалежним розробленням потрібно визначити, хто саме буде implementer, не передавати йому Apple source/listings, а вимоги формулювати через відкриті інтерфейси, спостережувану поведінку та незалежно сформульовані абстрактні алгоритми. Це організаційний запобіжник, не юридична гарантія.

## 3. Незалежна архітектура піксельної GUI-машини

Не слід ототожнювати Lisa Toolkit, MacApp і Macintosh Toolbox: це споріднені історичні підходи, але різні API та реалізації. Нижче — власний узагальнений контракт, не копія класів або структур Apple.

### 3.1 Шари

```text
SENS / Lisp UI policy
        │ семантичні команди та ідентифікатори
        ▼
Window & View Manager ── Menu Context Manager
        │                         │
        ├──────── Event Router ────┘
        │
        ▼
Damage Tracker + Region Algebra
        │
        ▼
Software Compositor
        │
        ▼
Pixel Framebuffer (format, pitch, dimensions)
        │
        ├── Hosted backend: Lazarus/LCL test harness
        └── Target backend: UEFI GOP / hardware surface
```

Free Pascal реалізує механізми й тестовані структури. SENS задає дозволену політику/семантику; цей GUI-пакет не створює нових мовних законів. Lisp-машина викликає лише явно надані capabilities, а не сирі адреси framebuffer або heap.

### 3.2 Регіони / clipping

Внутрішня геометрія — цілочислова, прямокутники напіввідкриті: `[x1,x2) × [y1,y2)`. Порожній прямокутник має `x1 >= x2` або `y1 >= y2`.

```text
Region
  bounds: Rect
  bands: ordered array of Band

Band
  y1, y2: integer row range [y1,y2)
  spans: sorted, disjoint intervals [x1,x2)
```

Канонічні інваріанти:
- інтервали відсортовані, непорожні й не перетинаються;
- дотичні/перекриті інтервали злиті;
- смуги відсортовані за Y;
- суміжні смуги з однаковим набором X-інтервалів злиті;
- `bounds` точно охоплює всі смуги, порожній регіон має нульову площу.

Алгебра:
- `Union(A,B)`: злиття інтервалів у кожній смузі;
- `Intersect(A,B)`: перетин відсортованих інтервалів двома покажчиками;
- `Subtract(A,B)`: віднімання всіх інтервалів B з A, зберігаючи кілька залишкових spans;
- `Translate(R,dx,dy)`: зсув смуг та меж;
- нормалізація після кожної операції.

Для вікна `W`, впорядкованого за Z від заднього до переднього, видима область:

```text
visible(W) = frame(W)
for each window A in windows_above(W):
    visible(W) = Subtract(visible(W), frame(A))

paint_region(W) = Intersect(visible(W), damage_region(W))
```

Compositor обходить вікна від заднього до переднього і передає кожному view тільки перетин його clip з локальним damage. Після успішного paint оброблена ділянка вилучається з damage. При зміні геометрії вікна інвалідується `Union(old_frame,new_frame)`, а не лише нова рамка. Це працює на CPU без апаратного прискорення; оптимізація — в обсязі ділянок, які проходять до rasterizer.

**Важливо:** не копіювати QuickDraw region binary encoding. Зробити власний in-memory формат і власний серіалізатор, якщо він потрібен.

### 3.3 Framebuffer і software compositor

Перший формат — один піксельний масив, без подвійної буферизації:

```text
FrameBuffer {
  width, height: UInt32
  pitch_bytes: UInt32
  bytes_per_pixel: 1 | 2 | 4
  pixel_format: explicit enum
  pixels: bounded byte span
}
```

Усі адресні обчислення виконуються через `pitch_bytes`, не через припущення `width * bpp`. Перевіряти переповнення для `pitch * height`, межі прямокутника та розмір backing buffer до доступу. Растеризатор кожної примітивної операції отримує clip region; pixel write поза clip заборонений.

Початкові примітиви: fill rectangle, horizontal/vertical line, bit blit із маскою, glyph bitmap, 1-bit monochrome surface. Тільки після тестів — patterns, polygons, text layout, image blits. Зберігати логічні кольори окремо від конкретного pixel format.

### 3.4 View tree, event loop, миша і перетягування

У власній моделі view — вузол дерева, а не обов'язково окремий OS window:

```text
View {
  id, parent_id
  frame_local: Rect
  visible, enabled
  clip_region
  children: ordered list<ViewId>
  event_policy
  draw_handler_id
}
Window {
  root_view_id
  frame_screen: Rect
  z_index
  focused_view_id
  menu_context_id
}
```

- Hit-test: top-level windows спочатку від переднього до заднього; діти — від верхнього до нижнього Z; координати переводяться у локальний простір вузла.
- Подія спершу йде до найглибшого hit target. Якщо вузол не прийняв її, вона піднімається батьками за чіткою політикою bubbling.
- Для drag операцій створюється **pointer capture**: після mouse-down усі наступні move/up події маршрутизуються тому ж capture target, навіть коли курсор вийшов за межі view.
- Перетягування рамки/заголовка: зберігається `pointer_delta = mouse_down - frame_origin`; кожен рух оновлює frame; інвалідується union старої й нової області.
- Focus є окремим станом від hit-test. Після mouse-down активне вікно та focused view змінюються атомарною транзакцією; capture завершується на mouse-up/cancel.

Цикл подій:

```text
while running:
    drain bounded input queue
    update pointer/focus/capture state
    dispatch keyboard and pointer events
    apply queued UI state changes
    merge invalidated regions
    paint visible ∩ damage
    wait for next event or timer
```

Черга повинна мати обмеження розміру, overflow policy, монотонний sequence number, тип джерела (mouse/keyboard/timer/system) та явний cancel/shutdown. Paint не запускається рекурсивно з event handler: handler лише інвалідує область.

### 3.5 Глобальне меню і menu context

Глобальний рядок меню — один екранний view, але модель пунктів належить активному контексту застосунку/документа.

```text
MenuContext {
  owner_id
  revision
  menus: ordered list<Menu>
}
MenuItem {
  command_id
  label
  shortcut
  enabled
  checked
}
MenuBar {
  active_owner_id
  rendered_revision
}
```

На зміні focus:
1. від focused view підійматися до найближчого власника `MenuContext`;
2. якщо `owner_id` змінився — переключити модель меню;
3. якщо змінилась лише revision — оновити видиме представлення й інвалідувати тільки menu bar rectangle;
4. enabled/checked визначаються станом активного документа, не окремою копією меню в кожному вікні.

Пункти містять `command_id`, не довільний function pointer. Activation проходить через центральний command dispatcher, який повторно перевіряє enabled state і контекст. Keyboard shortcuts маршрутизуються тим самим шляхом. Це не дозволяє застарілому меню виконати команду, яка вже недоступна.

### 3.6 Movable heap / Handle

Не видавати користувачеві стабільну адресу блока. Видавати opaque handle (індекс + generation):

```text
Handle = {slot, generation}
MasterEntry = {
  generation
  offset
  length
  state: free | live
  pin_count
  flags
}
```

- Розв'язання handle перевіряє slot, generation і live state.
- `Lock(handle)` повертає тимчасовий pointer/span та збільшує pin count.
- `Unlock(handle)` зменшує pin count; compact заборонений, якщо є pinned block.
- `Release(handle)` позначає блок вільним, збільшує generation при повторному використанні slot, об'єднує сусідні вільні ділянки.
- `Compact()` працює лише коли немає pin; сортує live blocks за offset, копіює блоки вниз із overlap-safe `Move`, переписує master offsets, створює одну вільну ділянку в кінці.
- У кожній фазі перевіряти: блоки в межах heap, не перетинаються, живий handle вказує на один блок, вільні сусідні ділянки об'єднані, pin count невід'ємний.
- Перший allocator має бути однопотоковим; пізніше додати lock/critical section, якщо concurrency доведена.

Це надає стабільну ідентичність ресурсів за рухомого storage. Не передавати raw offset у SENS/Lisp; передавати тільки capability/handle.

## 4. Стикування з wsm-os-lisp та wsm-lazarus

### wsm-os-lisp

У репозиторії вже є reference-шари:
- **Region:** `region_ref.py`, `uregion.pas`, `region_test.pas`;
- **Menu model:** `menubar_ref.py`, `umenubar.pas`, `menubar_test.pas`;
- **Movable heap:** `heap_ref.py`, `uheap.pas`, `heap_test.pas`;
- **Window stack / occlusion / drag:** `windows_ref.py`, `uwindows.pas`, `windows_test.pas`;
- **1-bit framebuffer:** `framebuffer_ref.py`, `uframebuffer.pas`, `framebuffer_test.pas`.

Коміти `d751597…` і `bd3b48b…` додали віконний менеджер і 1-bit framebuffer; commit `4642f36…` виправив тип масиву/синтаксис у Pascal region unit. У host CI (FPC 3.3.1, x86_64 Linux) успішно виконані всі п'ять Pascal suites: Region 16/16, Menu 11/11, Heap 13/13, Windows 13/13, Framebuffer 14/14 — **67 Pascal assertions**. Той самий job виконав Python references: Region 14/14, Menu 11/11, Heap 13/13, Windows 13/13, Framebuffer 14/14 — **65 Python assertions**. [Початковий успішний host CI](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48866316165). Потім тест movement overlap виявив, що симетрична різниця old/new visible regions не перемальовує їхній спільний фрагмент після зсуву вікна. Виправлено: `move_window` тепер додає всю нову видиму область рухомого вікна до dirty, а підлеглі вікна й далі отримують зміни видимості; додано регресійні перевірки в Python і Pascal. [Оновлений зелений host CI](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48867223372) проходить після цього виправлення. FPC показує warnings про managed function-result arrays, але усі compile+run suites завершилися успішно. Це підтверджує host Free Pascal reference layer; це **не** доказ роботи embedded/UEFI target. Окремий `FPC embedded parity` залишається заблокованим: archive має SHA-256 `b576c3bf…`, який не відповідає pinned `06fade98…`, тому probe зупиняється до розпакування/компіляції.

**Поточні межі прототипів:** `uwindows` керує Z-order/visibility/dirty regions/drag, але ще не має View tree, hit-test або event loop; `uheap` має повторно використовуваний `Integer` handle slot без generation і без pin/unpin, тому ABA-захист та compaction під час pinned access не реалізовані; `uframebuffer` наразі лише 1-bit monochrome (байтова row alignment), не загальний RGB/BGRA buffer. `umenubar` має shared menu resources і focus switch, але її `PMenuItem` у динамічному масиві не є стабільним ID після reallocation. Це наступні hardening/integration задачі, а не готові властивості runtime.

README `wsm-os-lisp` зберігає межі повноважень: `sens` — семантика, `cml` — lowering/codegen, `wsm-os-lisp` — target/runtime/boot/QEMU evidence. GUI — окремий userspace/graphics subsystem; не змінювати перший boot milestone й не вводити нових SENS семантик заради GUI.

### wsm-lazarus

[juv4uk/wsm-lazarus](https://github.com/juv4uk/wsm-lazarus) вже має справжні Lazarus/LCL інструменти, GTK2/Xvfb GUI self-tests, `TStringGrid`, `TTreeView`, IDE-пакунок і native compiler forms. Використовувати його як **hosted test harness**:
- відображати піксельний буфер у спеціальній LCL формі/paint control;
- передавати mouse/key input в ту саму незалежну event-router API;
- зберігати весь compositor/region logic у спільному FPC core unit, який не залежить від LCL;
- тестувати GUI у Xvfb через наявну інфраструктуру;
- не дублювати SENS semantics і не переносити kernel framebuffer model усередину LCL.

Коли core API стабілізується, можна додати окремий Lazarus package/project, який підключатиме його як звичайний FPC unit або pinned package. До цього не треба додавати циклічну Git-залежність між репозиторіями.

## 5. Реалізаційні етапи й критерії приймання

1. **Compiler proof:** отримати зелений compile+run для region/menu/heap/windows/framebuffer Pascal units; закріпити toolchain reproducibly.
2. **Framebuffer hardening:** перевірити bounds, odd widths, rowBytes/pitch, MSB/LSB bit order, clipped fill/invert/copy та golden images.
3. **Compositor integration:** damage accumulator, visible region, overlap of 2/3/4 windows, invalidation old/new frames; property/fuzz tests.
4. **View/event manager:** hit-test, bubbling, capture, focus, drag, cancel; deterministic event transcript tests.
5. **Menu context:** focus-driven menu owner, enabled state, keyboard commands, only menu strip invalidation.
6. **Heap hardening:** generational handles, stale IDs, pin/unpin, compaction only when unpinned, fuzz tests; boundary audit before GC/runtime integration.
7. **Lazarus hosted harness:** after the Lazarus M0.8/M2 prerequisites, display framebuffer and route input through shared core; Xvfb GUI tests.
8. **UEFI backend:** only after host tests; expose a bounded framebuffer capability, never arbitrary physical addresses to Lisp/SENS.

Кожен етап має мати окремі unit tests, negative tests, reproducible CI witness і статус `NOT_VERIFIED` до отримання фактичного результату. Не використовувати workflow concurrency, який скасовує або замінює попередні запуски.

## 6. Первинні джерела

- Apple Lisa Academic License: [Computer History Museum download/license page](https://info.computerhistory.org/apple-lisa-code) і [license text mirrored in apple-lisa README](https://github.com/azumanga/apple-lisa/blob/main/README).
- MacPaint 1.3 source scope/copyright: [CHM repository README](https://github.com/computerhistory/Historical-Source-Code-MacPaint-Repository/blob/main/README.md).
- QuickDraw source copyright: [CHM repository](https://github.com/computerhistory/Historical-Source-Code-Quick-Draw-Repository).
- Modern resource / PICT tools: [resource_dasm](https://github.com/fuzziqersoftware/resource_dasm), [QuickDrawViewer](https://github.com/wiesmann/QuickDrawViewer), [PICTomatic](https://github.com/victorlobe/PICTomatic).
- Apple II Pascal / p-System tools: [p-system-tools](https://github.com/mbessey/p-system-tools), [ucsd-psystem-xc](https://github.com/jdykstra/ucsd-psystem-xc), [ucsd-psystem-vm](https://github.com/jdykstra/ucsd-psystem-vm).
- Lisa Pascal parser/compiler limitations: [LisaPascal README](https://github.com/rochus-keller/LisaPascal/blob/master/Readme.md).
- Lisa source build restrictions: [LisaSourceCompilation README](https://github.com/alexthecat123/LisaSourceCompilation).
- QuickDrawViewer format coverage/license: [README](https://github.com/wiesmann/QuickDrawViewer/blob/main/README.md), [Apache license](https://github.com/wiesmann/QuickDrawViewer/blob/main/License.txt).
- Free Vision source/license: [FPC packages/fv](https://github.com/fpc/FPCSource/tree/main/packages/fv), [FPC linking exception](https://github.com/fpc/FPCSource/blob/main/COPYING.FPC).
- Turbo Vision Pascal derivative: [TV3 README/LICENSE](https://github.com/unxed/TV3).
- UCSD cross-compiler and VM: [ucsd-psystem-xc](https://github.com/jdykstra/ucsd-psystem-xc), [ucsd-psystem-vm](https://github.com/jdykstra/ucsd-psystem-vm).
- MacApp source listings and restrictions: [MacApp 2.0b5 Source Listings PDF](https://bitsavers.trailing-edge.com/pdf/apple/mac/developer/MacApp_2.0/MacApp_2.0b5_Source_Listings_19880920.pdf).
