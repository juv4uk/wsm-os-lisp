# Перевикористання коду з wsm-lazarus

**Джерело:** `external/wsm-lazarus`  
**Точний upstream commit:** `39c2943b4ccde48aa0ff8af493871a63d33fe732` (main, 2026-12-02)  
**Ліцензія:** власний license notice «ВОЛЬНІСТЬ» (це не MIT).  
**Вкладені gitlink-и:** `external/sens` = `2c498b35af53c085450eac6f51b87facf7f9aa47`; `external/mccarthy-eval` = `1ae9745b66a1439c1929b0d9038c680567118a58`.  
**Правило:** зберігати notice, авторство, upstream SHA та локальні тести при кожному переносі. Файли, перелічені нижче, звірено з новим gitlink pin цього репозиторію.

## Вже готові desktop/LCL компоненти

`wsm-lazarus` — не просто джерело ідей: у pinned tree вже є справжні Lazarus/LCL форми, таблиці, графічні панелі та інспектори. Їх треба повторно використати як hosted presentation layer, а не переписувати.

| Файл у pin | Реальна роль | Як використовувати в Lisp Machine |
|---|---|---|
| `gui/wsm.formpanel.pas` | LCL `TForm` + `TStringGrid` для кількох коренів однієї фізичної `.sens` програми. Спирається на `wsm.binarybatch`, `wsm.binaryexec`, `wsm.physloc`, `wsm.d2source`. | Готова панель огляду фізичної програми/коренів. Не трактувати її як загальний Lisp REPL або як kernel window manager. |
| `gui/wsm.runpanel.pas` | Desktop runner/presentation, окремі кнопки та таблиці для каналу, batch і української проєкції; використовує `wsm.core4wireclient` і `wsm.proektsii`. | Базова форма для host-side запуску та перегляду результатів. Transport/process lifecycle лишається поза bare-metal ядром. |
| `gui/wsm.tracegrid.pas` | LCL grid для вже записаних `TDebugFrames`, з перевіреним набором колонок та експортом evidence. | Debug/trace inspector; не dispatch подій і не виконувач SENS. |
| `gui/wsm.gctimeline.pas` | LCL grid + `TPaintBox` для історії вимірів heap/GC. | Візуалізатор діагностики пам'яті; не сам GC, не allocator і не scheduler. |
| `gui/README.uk.md` | Інструкція до наявного desktop binary inspector, межі фізичного перегляду та запуск Lazarus/GTK2. | Документувати desktop profile та відділяти його від UEFI target. |
| `scripts/test-lcl-formas.sh` | Hosted GUI regression: `lazbuild`, GTK2, запуск під `xvfb-run`, перевірка самоперевірки форми. | Взяти як основу окремого LCL regression gate для інтегрованої Lisp Machine оболонки. |

Підтверджені blob SHA у pin `39c2943b4ccde48aa0ff8af493871a63d33fe732`. Ці самі SHA повторно звірені проти попереднього pin `f5f795ce095f301e987d74aed57948d1bc4e137c`: усі перелічені LCL-компоненти та їхній regression runner залишилися byte-identical.

| Файл | SHA |
|---|---|
| `gui/wsm.formpanel.pas` | `8ecefb6c23d628da337823ab3f058c9de402ca53` |
| `gui/wsm.runpanel.pas` | `5ea1f559490d090c4dd3057d96a7c86066eb42d1` |
| `gui/wsm.tracegrid.pas` | `5310cc6d85a2e4240e41801a7cf2fe9a0feb6732` |
| `gui/wsm.gctimeline.pas` | `182e9f608968748a4886333720b86396bcdfb318` |
| `gui/README.uk.md` | `24febccb0d9f2d9fff374881024856ccea2cc50e` |
| `scripts/test-lcl-formas.sh` | `da34d29dffdec7de240ccf04b5c2c95b1a6b867e` |
| `scripts/test-native-render.pas` | `cfd0c364b57dfe4c78622ca941dd4d0b4200f4f7` |
| `src/wsm.image.pas` | `b2932024112f6c7381f4cede3214aea228f1ae0d` |

### Ще два корисні механізми

- `src/wsm.image.pas` — приватний versioned snapshot binding frame через opaque handles. Його документація відмежовує його від канонічного `.sens`, образу системи, closure/GC serializer і мовної семантики. Не використовувати цей wire format як формат Lisp Machine image без окремого контракту.
- `scripts/test-native-render.pas` — тест native rendering. Це кандидат на методологію pixel-render parity, але його наявність не доводить, що Lazarus painter уже під'єднаний до GOP поверхні `wsm-os-lisp`.

Оновлення gitlink зроблено, щоб `wsm-os-lisp` відстежував актуальний перевірений upstream tree та його вкладені provenance dependencies. При цьому саме перелічені LCL-компоненти не змінилися між двома pins — їхні blob SHA тотожні. У новішому tree додано вкладений `external/mccarthy-eval`; це не означає, що його runtime або семантику підключено до Lisp Machine.

Історичний G3.2 physical witness у `evidence/lazarus-nativeeval-g3-2/` навмисно має окремий provenance pin `f5f795ce095f301e987d74aed57948d1bc4e137c`. `scripts/check-rust-lisp-fresh-fpc.sh` зберігає саме цей SHA, щоб відтворювати старий oracle; не підміняти його поточним source pin і не переписувати історичний witness під новий HEAD.

## Як стикувати desktop і bare-metal без змішування шарів

```text
                Lisp Machine / SENS-owned behavior
                              |
                    command + value IDs
                       /            \
                      /              \
       Hosted desktop adapter     Bare-metal adapter
         wsm-lazarus LCL             wsm-os-lisp UEFI
         forms / grids              borrowed GOP surface
         run/trace/GC panels         software compositor
         host transport              bounded input + ABI
                      \              /
                       \            /
                  shared mechanism contracts
                (no raw pointers across boundary)
```

- **Hosted desktop:** залишити Lazarus/LCL власником форм, desktop menus, grid/table inspectors, file chooser і host transport. Не дублювати готові `wsm.formpanel`, `wsm.runpanel`, `wsm.tracegrid` та `wsm.gctimeline` без вимірюваної причини.
- **Bare-metal target:** `wsm-os-lisp/src/ulisp_core.pas` і `src/uheap.pas` залишаються headless механізмами. GOP borrowed surface — `src/wsm.gop_surface.pas`; він не володіє framebuffer пам'яттю та не викликає UEFI services.
- **Спільний контракт:** події, command IDs, opaque object/handle IDs і bounded value records. Не передавати LCL object pointers, heap offsets або сирі фізичні адреси між Lisp/SENS та presentation layer.
- **SENS межа:** SENS Contract 12.0 — єдина влада мовної семантики. Наявність Lisp bootstrap core не дає права вводити нові SENS значення, predicate conventions чи альтернативний `.sens` reader.
- **LCL не є framebuffer backend:** hosted LCL може бути повноцінним desktop інтерфейсом. Bare-metal renderer має окремо малювати у GOP memory та проходити свої host і QEMU/UEFI gates.

## Механізми-кандидати з попередньої карти

| Файл / компонент | Потенційне застосування | Рішення |
|---|---|---|
| `src/wsm.domain.pas` | Точні доменні координати, атомарне завантаження таблиць. | Перевірити проти SENS Contract 12.0; не переносити старі припущення D1–D10. |
| `src/wsm.source.pas` | Source reader і структурні вузли. | Перевірити parser boundary, authority та локальні негативні тести перед активним використанням. |
| `scripts/check-pin.sh` | Fail-closed перевірка gitlink/manifest. | Уже використано як зразок для `scripts/check-language-policy.sh`. |
| `scripts/iteration/measure.py` | Raw samples, P50/P90, compiler provenance. | Повторно використовувати перевірену методологію, не видавати upstream виміри за локальні. |

## Не підключати без Contract 12.0 міграції

- `src/wsm.registry.pas` — використовує `TSid8`; SID8 не може бути активною семантичною/reader/compiler/evaluator основою.
- `src/wsm.eval.pas` — dispatch побудований на `TSid8`; можна переносити незалежні алгоритми середовища/trampoline лише після exact-domain міграції.
- Вкладений `external/sens` у Lazarus pin `2c498b35af53c085450eac6f51b87facf7f9aa47` є provenance залежності й містить Contract 12.0 (owner-ratified 2026-10-25), але не замінює актуальну семантичну владу SENS у `wsm-os-lisp`. Число `9.0` у `refs/tier1-baseline.properties` — tier-1 corpus baseline, а не версія SENS контракту.

## Ліцензійне правило

Дозволене повторне використання власного коду не скасовує його notice. При кожному переносі лишати повний «ВОЛЬНІСТЬ» notice, авторство, upstream commit, локальний diff і regression tests. Не переписувати перевірений механізм без вимірюваної причини.

## Перевірка

- `wsm-os-lisp`: hosted GUI/Pascal workflow компілює target-side `ulisp_core.pas`, heap, GUI reference units і GOP surface на FPC 3.3.1.
- `wsm-lazarus`: `scripts/test-lcl-formas.sh` — окремий GTK2/Xvfb regression path. Запуск цієї перевірки у поточному `wsm-os-lisp` workflow не заявляється.
