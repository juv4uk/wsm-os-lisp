<!-- SPDX-License-Identifier: LicenseRef-VOLNOSTI -->
# Pascal ↔ C: повторне використання zlib через обмежений hosted ABI

**Issue:** [#116](https://github.com/juv4uk/wsm-os-lisp/issues/116)  
**Статус:** реалізацію та окремий workflow додано; точний hosted evidence run очікує результату.

## Мета

Попередній [Pascal/C ABI witness](PASCAL-C-ABI-PROBE-2026-11-27.md) уже перевіряє scalar cdecl, C-compatible record layout, C→Pascal callback і borrowed context pointer. Цей наступний зріз перевіряє практичне повторне використання готової C-бібліотеки: чи може Pascal caller використати її опублікований ABI та дати той самий перевірений результат, що й C-only caller?

Обраний компонент — системна бібліотека **zlib (libz)**, а не нова самописна C-функція. Обидва callers використовують compressBound, compress2, uncompress, crc32 та zlibVersion із встановленої бібліотеки.

## ABI та ownership контракт

Експеримент обмежений hosted Linux LP64:

| C тип | Pascal тип | Очікувана ширина |
|---|---|---:|
| uLong / uLongf | culong | 8 байтів |
| uInt | cuint | 4 байти |
| int | cint | 4 байти |
| pointer | PByte / PChar | 8 байтів |

Усі імпортовані функції використовують cdecl. Виконуваний файл відмовляє до workload, якщо ширини LP64 не збігаються. Також фіксуються версія libz та ідентичність toolchain/target.

Усі буфери — caller-owned fixed arrays. Їхні адреси позичаються лише на час синхронного виклику zlib; бібліотека не зберігає покажчики й не звільняє ці масиви. Capacity/result lengths передаються за посиланням у точній формі C uLongf*. Перед compress2 перевіряється compressBound.

Жодна heap allocation чи allocator ownership не перетинає ABI. Отже, це доказ borrowed-buffer lifetime та caller-managed storage, а не загальний доказ передачі allocator/deallocator ownership між мовами. Код zlib не vendored; ліцензія та notices системного пакунка лишаються чинними.

## Позитивні та негативні свідки

Обидві реалізації повинні видавати побайтково однаковий stdout для однакового відредагованого revision і payload:

- 4096 детермінованих байтів стискаються та розпаковуються з точним збігом оригіналу;
- CRC32 збігається;
- пошкодження compressed checksum відхиляється з Z_DATA_ERROR;
- замалий output buffer відхиляється з Z_BUF_ERROR;
- недопустимий compression level відхиляється з Z_STREAM_ERROR;
- ABI width guards підтверджують LP64 до виклику бібліотеки.

Тест fail-closed завершується помилкою на compiler/linker failure, неочікуваному error code, невідповідній довжині чи байтах, відсутньому executable або будь-якій різниці між C та Pascal stdout.

## Методика вимірювання

Hosted harness за замовчуванням виконує 15 парних повторів для кожної реалізації. Для кожного повтору він змінює лише BUILD_REVISION у свіжій тимчасовій копії вихідного файла, збирає та лінкує новий executable, запускає позитивні/негативні перевірки й підтверджує, що нова revision присутня у виводі. Порядок запуску C і Pascal чергується для зменшення простого ефекту порядку.

Фіксуються raw per-sample edit_ms, build_link_ms, test_ms і cycle_ms = edit + build_link + test, а також P50/P90, toolchain versions, target identities, host CPU/model за наявності, zlib version, source hashes і flags. Це вимір детермінованої edit-control та fresh build/test proxy, а не людського редагування чи incremental dependency graph.

## Початковий результат

Очікується перший успішний exact-HEAD GitHub Actions run. До перевірки raw artifact не оголошую переможця за швидкістю та не даю production-рекомендацій.

## Межі рішення

Плановане рішення обмежене hosted system tooling:

- **ADOPT-LIMITED** можливий лише якщо binding і негативні тести проходять, а виміряний повний автоматизований цикл корисний для відповідного host workload.
- Жоден результат цього експерименту не дозволяє включати zlib чи цей Pascal binding до freestanding kernel, UEFI image, target ABI або SENS semantic path.
- Це не доказ загальної переваги FPC: вимірюється один workload, одна бібліотека, один target і один hosted machine profile.

Локальний запуск:

~~~sh
sudo apt-get install fp-compiler gcc zlib1g-dev
python3 benchmarks/multilang/zlib/benchmark.py --runs 15
~~~

Raw samples.tsv, summary.json і точні program outputs завантажуються [окремим workflow](../../.github/workflows/pascal-c-zlib-interop.yml).
