# FFI: 27 входів для SENS

Авторитетний перелік. Кожен вхід відображено на **реальну функцію** наявного
модуля — жодної вигаданої назви чи сигнатури.

## Походження переліку

`docs/reference/ulisp_ffi.pas` у дереві **відсутній** (перевірено `find` по
всьому репозиторію). Тому «12 наявних функцій» узяти нізвідки: файл ніколи
не створювався. Усі 27 виведено з публічних API п'яти реалізованих модулів:

| Модуль | Функцій у FFI |
| :--- | ---: |
| `uwindows.pas` | 4 |
| `uregion.pas` | 6 |
| `uwindows.pas` (видима область) | 1 |
| `uframebuffer.pas` | 7 |
| `umenubar.pas` | 4 |
| `uheap.pas` | 5 |
| **Разом** | **27** |

## Наскрізні правила

1. **Тільки цілі числа через межу.** Жодного покажчика, жодної адреси купи.
2. **Ідентифікатори, не адреси.** Вікно, регіон, ресурс меню, буфер і блок
   купи адресуються цілими id.
3. **Повернення:** `0` — успіх, від'ємне — код помилки. Творці повертають id.
4. **Буфери через `bufId`.** `sens_buf_new` виділяє буфер у пулі; читання й
   запис ідуть через нього, не через покажчик.

## Вікна — 4

| # | FFI | Обгортка | Сигнатура |
| ---: | :--- | :--- | :--- |
| 1 | `sens_window_create` | `ViknoDodaty` | `(x1,y1,x2,y2) -> id \| err` |
| 2 | `sens_window_move` | `ViknoPerehnuty` | `(id,x1,y1,x2,y2) -> 0 \| err` |
| 3 | `sens_window_raise` | `ViknoPidniato` | `(id) -> 0 \| err` |
| 4 | `sens_window_destroy` | `ViknoZniaty` | `(id) -> 0 \| err` |

## Регіони — 7

| # | FFI | Обгортка | Сигнатура |
| ---: | :--- | :--- | :--- |
| 5 | `sens_region_new` | `RehionPorozhnii` | `() -> id` |
| 6 | `sens_region_rect` | `RehionPriamokutnyk` | `(x1,y1,x2,y2) -> id` |
| 7 | `sens_region_union` | `RehionObiednannia` | `(dst,src) -> id` |
| 8 | `sens_region_intersect` | `RehionPeretyn` | `(dst,src) -> id` |
| 9 | `sens_region_diff` | `RehionRiznytsia` | `(dst,src) -> id` |
| 10 | `sens_region_area` | `RehionPloshcha` | `(id) -> площа` |
| 11 | `sens_window_visible_region` | `VydymaOblast` | `(windowId) -> regionId` |

## Кадр — 7

| # | FFI | Обгортка | Сигнатура |
| ---: | :--- | :--- | :--- |
| 12 | `sens_fb_init` | `FBInit` | `(w,h) -> 0 \| err` |
| 13 | `sens_fb_set_clip` | `FBSetClip` | `(regionId) -> 0` |
| 14 | `sens_fb_fill_span` | `FBFillSpan` | `(x1,x2,y,on) -> 0` |
| 15 | `sens_fb_invert_span` | `FBInvertSpan` | `(x1,x2,y) -> 0` |
| 16 | `sens_fb_put_pixel` | `FBPutPixel` | `(x,y,on) -> 0` |
| 17 | `sens_fb_get_pixel` | `FBGetPixel` | `(x,y) -> 0 \| 1` |
| 18 | `sens_fb_clear` | (заповнення всього кадру) | `() -> 0` |

## Меню — 4

| # | FFI | Обгортка | Сигнатура |
| ---: | :--- | :--- | :--- |
| 19 | `sens_menu_new` | `NewResource` | `(resourceId) -> id` |
| 20 | `sens_menu_add_item` | `MenuAddItem` | `(res,menuIdx,title,actionId) -> 0` |
| 21 | `sens_menu_focus` | `SetFocus` | `(res,windowId) -> 1 \| 0` |
| 22 | `sens_menu_enable` | `EnableItem` | `(res,menuIdx,itemIdx,on) -> 0` |

`sens_menu_focus` повертає `1`, якщо вказівник справді змінився (меню треба
перемалювати), `0` — якщо той самий ресурс.

## Купа — 5

| # | FFI | Обгортка | Сигнатура |
| ---: | :--- | :--- | :--- |
| 23 | `sens_heap_init` | `THeap.Create` | `(size) -> 0 \| err` |
| 24 | `sens_heap_alloc` | `Alloc` | `(len) -> handle \| err` |
| 25 | `sens_heap_release` | `Release` | `(handle) -> 0 \| err` |
| 26 | `sens_heap_compact` | `Compact` | `() -> кількість переміщень` |
| 27 | `sens_heap_transfer` | `ReadBytes`/`WriteBytes` | `(handle,offset,count,bufId,dir) -> 0 \| err` |

## Негативні випадки, які мусять відхилятися

| Вхід | Очікування |
| :--- | :--- |
| `sens_window_move` з невідомим id | `err_not_found` |
| `sens_region_area` з порожнім регіоном | `0`, не помилка |
| `sens_fb_fill_span` з `x2 < x1` | `err_bad_range` |
| `sens_heap_release` зі звільненим handle | `err_dead_handle` |
| `sens_heap_transfer` з `count` за межами блоку | `err_bad_range` |
| `sens_heap_compact` при живому `bufId` з `sens_heap_transfer` | `err_buffer_locked` |
| будь-який вхід із покажчиком замість id | неможливий за типом |

## Припущення (не перевірено)

1. `domain`/`width` metadata, згадана в #125, у жодному з 14 наявних манифестів
   не зустрічається (`grep -l domain artifacts/*-manifest.json` → порожньо).
   Рішення: до складу #125 не входять. Обґрунтування: додавання полів вимагає
   зміни CML, а це чужа межа відповідальності.
2. `menuId` — індекс у внутрішньому реєстрі TFFI, а не id ресурсу umenubar.
   Меню навмисно не делегується PMenuResource, щоб не залежати від його ABI.
