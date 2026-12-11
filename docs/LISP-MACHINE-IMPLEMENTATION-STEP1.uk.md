# Лісп-машина: стан Кроку 1 та межі інтеграції

**Перевірено:** 2026-12-11  
**Канонічна гілка:** `main`  
**Статус:** `HOSTED-STEP-1-PASS`; це не повна Lisp-машина і не доказ Pascal/UEFI parity.

SENS Contract 12.0 залишається єдиним джерелом мовної семантики. CML володіє розбором, semantic admission, IR та емісією артефактів. Цей репозиторій володіє механізмами ядра, target ABI, runtime consumer та системними сервісами. Локальні теги або ширина слова ULisp не створюють SENS-ідентичностей.

## 1. Що реально є на `main`

| Компонент | Поточний стан | Межа доказу |
|---|---|---|
| `src/uheap.pas` | Hosted рухома купа з непрозорими handles та ущільненням. | Не є автоматично freestanding allocator або production GC. |
| `src/ulisp_core.pas` | Hosted ядро: локальні tagged values, інтернування символів, cons, lexical environments, closures, Eval/Apply, арифметичні примітиви та HandleBuf. | Внутрішній `TCell` — приватне представлення ULisp; це не SENS domain word і не target ABI. |
| `tests/fpc/test_ulisp_core.pas` | 43 Pascal-тести ядра. | Hosted FPC 3.3.1 доказ, а не виконання цього Pascal-ядра на UEFI. |
| `docs/reference/ulisp_core_ref.py` | Незалежна Python behavioral reference для ядра. | Не є генератором expected values для SENS. |
| `docs/reference/uregion.pas`, `uframebuffer.pas`, `uwindows.pas`, `umenubar.pas` та їхні тести | Hosted GUI-механізми/reference-модулі: регіони, поверхня, вікна й меню. | Вони не становлять підключену interrupt-driven desktop-систему. |
| `src/wsm.gop_surface.pas` | Адаптер borrowed GOP pixel surface; має окремі hosted тести. | Піксельна поверхня не дорівнює завершеному compositor, event loop або Lisa-подібному desktop. |

На перевіреному `main` останній GUI Pascal workflow проходить, включно з 43 тестами ULisp core і тестами GOP surface: [GUI Pascal tests](https://github.com/juv4uk/wsm-os-lisp/actions/runs/48877452851). Python reference та артефактні перевірки також проходять у цьому workflow.

## 2. Що цей крок НЕ доводить

- Немає підключення `src/ulisp_core.pas` до `src/runtime.s` або UEFI entry.
- Немає Pascal/UEFI parity witness для цього ULisp core.
- Немає повного SENS `.sens`/T5M reader, decoder чи canonical runtime mapping.
- Немає завершеної capability-mediated FFI межі між ULisp і системними сервісами.
- Немає повного GUI event loop із keyboard/pointer input, capture, repaint lifecycle та інтегрованим compositor.
- Немає доказу фізичного завантаження на цільовому обладнанні.

README описує окремий історичний QEMU witness: старий зафіксований CML artifact для виразу `(cons (quote A) (quote B))` проходить окремий hosted/runtime/UEFI/QEMU шлях і повертає `(A . B)`. Цей результат класифікований як `QEMU-BOOT-PARITY`; він не доводить, що поточний Pascal ULisp core вже інтегрований у цей шлях, і не є physical-hardware parity. Крім того, той fixture є pre-Contract-12 артефактом.

## 3. Наступні обов'язкові кроки

| Крок | Стан | Що потрібно для завершення |
|---|---|---|
| **Step 1 — hosted ULisp core** | `PASS` | Зберігати 43+ тести та Python reference без регресій. |
| **Step 2A — FFI** ([#124](https://github.com/juv4uk/wsm-os-lisp/issues/124)) | `BLOCKED` | Потрібен точний owner-approved перелік входів, сигнатур, capability та ownership. На поточному `main` немає `ulisp_ffi.pas`; не відновлювати 27 назв зі старих/суперечливих гілок здогадками. |
| **Step 2B — CML artifact consumer** ([#125](https://github.com/juv4uk/wsm-os-lisp/issues/125)) | `BLOCKED` | Потрібні точні SENS/CML provenance pins, реальний артефакт від pinned producer і bounded consumer у runtime з позитивним та негативними fixtures. |
| **Step 2C — integrated oracle gate** ([#126](https://github.com/juv4uk/wsm-os-lisp/issues/126)) | `BLOCKED` | Починається лише після прийняття Step 2A і Step 2B з доказами. |
| **GUI/TUI integration** | `NOT_VERIFIED` | Підключити input/event lifecycle, view tree, compositor і GOP до одного виконуваного target; окремо довести QEMU-поведінку. У поточному дереві немає завершеної програми TUI Laya. |
| **Physical boot** | `NOT_VERIFIED` | Лише після QEMU parity для того самого pinned artifact і проходження фізичного boot checklist. |

### Важливий стан Step 2B

`docs/reference/uartifact.pas` — це **політика перевірки вже розібраного envelope**, а не JSON parser, SENS decoder чи runtime loader. Хост/оракул передає йому поля та digest-и; модуль перевіряє їх fail-closed.

На `main` `contracts/cml.lock` закріплює CML `004362ea3dbda8a0d2f73eb69c5b7ae43e07a609`. Усі 14 наявних artifact manifests мають інші CML revisions (`1266c83e…`, `8fd01347…`, `48f9b156…`); validator правильно відхиляє їх як `producer-revision-mismatch`. Отже, тест «маніфест розібраний і відхилений правильно» пройшов, але позитивного end-to-end artifact від pinned CML producer ще немає.

## 4. Відтворення Step 1

З кореня репозиторію:

```sh
python3 docs/reference/ulisp_core_ref.py
fpc -B -Mobjfpc -Sh -FE. -FU. -Fusrc tests/fpc/test_ulisp_core.pas
./test_ulisp_core
python3 docs/reference/artifact_envelope_ref.py
```

Hosted CI компілює в тимчасовий каталог. Не трактувати локальні `.ppu` чи наявність вихідного файла як доказ проходження тесту.

## 5. Рішення щодо старої реалізації

Старий `src/lisp/` було вилучено з `main` як дублюючу реалізацію з конфліктними Pascal unit/file names. Цей документ відображає поточне дерево: `src/uheap.pas` і `src/ulisp_core.pas` — hosted core; GUI reference units залишаються в `docs/reference/`. Не повертати видалені файли лише для того, щоб старі CI-команди знову знаходили їх. Будь-яке перенесення GUI/FFI має бути узгоджене з поточним core та окремо протестоване.

**Підсумок:** Крок 1 hosted core підтверджений. Lisp-машина як цілісна SENS/CML → runtime → FFI → GUI → UEFI система ще не завершена.
