# Ядро Лісп-машини — Крок 1

**Стан:** host-side реалізація в src; доказ UEFI/production ABI не заявляється.

## Публічні модулі

- src/uheap.pas — купа рухомих блоків із generation-tagged handles. Клієнт зберігає повний handle (18-бітний slot + 11-бітне generation); Compact змінює фізичний зсув блока в master table, а не значення handle. Покоління не обертається: вичерпаний slot retired, щоб не допустити ABA-повторного використання старого ID.
- src/ulisp_core.pas — TLisp, теговане TCell, інтернування символів, cons, lexical frames, closure, Eval/Apply, арифметичні примітиви та непрозорі HandleBuf.
- tests/fpc/test_ulisp_core.pas — Free Pascal тести, зокрема збереження cons, closure, середовища та буфера після ущільнення.
- docs/reference/ulisp_core_ref.py — незалежна Python поведінкова модель для основного обчислювального зрізу.

## Представлення слова

TCell — приватне 32-бітне машинне слово: три молодші біти задають тег, верхні 29 бітів — payload. Ціле є знаковим 29-бітним immediate. Symbol payload — індекс таблиці інтернованих імен. Для Cons, Closure, Environment і HandleBuf payload — цілий непрозорий handle THeap, а не адреса. У handle 18 біт кодують slot і 11 біт — generation; generation не обертається, а slot після фінального generation остаточно retired. Це не дає старій копії TCell знову послатися на інший об'єкт після Release і повторного Alloc. Compact змінює тільки offset у master table, не повний handle. Записи в купі містять інші TCell значення; тому ущільнення не переписує зовнішні посилання.

HandleBufRead повертає копію байтів, HandleBufWrite приймає діапазон байтів. Жоден метод не повертає адресу блока чи Pascal pointer. ReleaseHandleBuf дозволений лише за ексклюзивного володіння: усі копії відповідного TCell перед звільненням мають бути відкинуті.

## Межа цього кроку

Це host-side обчислювальне ядро та механізм пам'яті. Воно ще не підключене до src/runtime.s, не є reader/decoder фізичного .sens, не експортує FFI, не визначає SENS семантичні закони та не є доказом embedded/UEFI parity. Ці межі не дозволяють трактувати внутрішній TCell як target ABI word.

## Запуск

```sh
python3 docs/reference/ulisp_core_ref.py
fpc -B -Mobjfpc -Sh -FE. -FU. -Fusrc tests/fpc/test_ulisp_core.pas
./test_ulisp_core
```
