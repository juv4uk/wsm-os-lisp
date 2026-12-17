# Вимірювання циклу компіляції: FPC, TCC, Clang і GCC

**Статус:** перший успішний hosted-runner вимір отримано; локальний вимір на машині власника ще потрібен.  
**Завдання:** [#115](https://github.com/juv4uk/wsm-os-lisp/issues/115).  
**Запуск:** workflow [Toolchain iteration benchmark](../../actions/workflows/toolchain-iteration-benchmark.yml).

## Що вимірюється

Harness порівнює три еквівалентні Pascal/C workloads. Це host-native виміри інструментів, а не докази WSM ABI, freestanding збірки чи семантичної відповідності.

| Workload | Що вимірює | Негативний контроль |
|---|---|---|
| `integer-loop` | Початковий арифметичний контрольний цикл | Спільний checksum `47999989` |
| `framed-envelope` | Host-side verifier формату WSMENV01: version, header length, payload length, reserved bytes і FNV-1a32 | Неправильні magic/version/header length, довжина поза сектором, checksum і payload corruption (6 відмов) |
| `bounded-lookup` | Пошук у 256-елементній таблиці | 16 ключів, яких у таблиці немає |

`framed-envelope` відтворює формат із `scripts/check-m2-envelope.sh` лише як еквівалентне host benchmark навантаження. Воно не запускає UEFI/QEMU, не перевіряє persistence, не робить `SENS-Q6B-PAYLOAD` виконуваною програмою і не є новим доказом #77.

Матриця має два профілі. `fast-feedback`: FPC `-O-`, TCC стандартний швидкий режим, Clang/GCC `-O0`. `optimized`: FPC `-O2` та Clang/GCC `-O2`. TCC у другому профілі позначений `N/A`: у цій матриці немає коректного зіставного `-O2` режиму для нього. Не інтерпретувати `N/A` як помилку або нульовий час.

Для кожної комбінації workload/compiler/profile виконується 15 прогонів за замовчуванням. Перший build зберігається окремо; решта — незалежні build-и в нових тимчасових каталогах із повторно прогрітими host caches. Це **не incremental build** і не cold hardware measurement. Зберігаються compile+link time (один compiler invocation), окремий run time, build+run, розмір executable, toolchain versions, target identity, flags, source SHA-256, P50/P90 і всі сирі семпли.

## Як запустити локально

Потрібні Python 3, FPC, TCC, Clang і GCC:

```sh
python3 benchmarks/toolchain/measure.py
```

Змінні середовища:
- `WSM_TOOLCHAIN_RUNS=15` — кількість прогонів на компілятор (мінімум 5).
- `WSM_TOOLCHAIN_OUT=target/toolchain-iteration-benchmark` — каталог результатів.

## Обмеження інтерпретації

- Це початковий fast-feedback мікроексперимент, а не повний цикл розробки ОС і не benchmark продуктивності мов.
- C-компілятори порівнюються на одному C-файлі; FPC — на еквівалентному Pascal-файлі. Різниця між мовами та runtime залишається фактором.
- Режими без оптимізації обрані для швидкого циклу зворотного зв'язку; це не production-порівняння `-O2`.
- TCC не має тотожного оптимізаційного режиму до GCC/Clang/FPC; результати треба читати як вимір конкретних профілів.
- Однаковий checksum перевіряє результат, але не доводить еквівалентність усіх властивостей реалізацій.
- Результати з GitHub-hosted runner не можна порівнювати безпосередньо з локальною машиною власника. Для рішення щодо щоденного workflow потрібен окремий запуск на його обладнанні з тим самим harness.
- Поточний ASM baseline з [першого виміру](ITERATION-TIME-GATE-SUITE-2026-11-27.md) — 168 ms median assemble+link на іншому середовищі; це лише історична точка відліку, не пряме порівняння з цим workflow.

## Артефакти

Workflow завантажує `samples.tsv` і `summary.json`. Після першого успішного запуску результати мають бути додані сюди з точним SHA workflow run, версіями toolchain і середовищем. До цього числові висновки не робляться.

## Перший успішний результат

**Workflow run:** [#46011438973](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46011438973)  
**Commit:** `223d74d7fd75de8b141e6bef1ef015d4b0839d9d`  
**Середовище:** GitHub-hosted x86_64 runner, 4 vCPU, Linux/glibc 2.43, Python 3.14.4.  
**Версії:** FPC 3.2.2, TCC 0.9.27, Clang 21.1.8, GCC 15.2.0.  
**N:** 14 warm samples per compiler; окремо збережено перший cold sample.

| Профіль | Compile P50 | Compile P90 | Build+run P50 | Build+run P90 | Бінарник |
|---|---:|---:|---:|---:|---:|
| FPC `-O-` | 39.27 ms | 40.00 ms | 42.55 ms | 43.20 ms | 191,072 B |
| TCC `-std=c99` | 4.10 ms | 4.25 ms | 7.30 ms | 7.46 ms | 3,112 B |
| Clang `-O0` | 61.89 ms | 63.13 ms | 65.28 ms | 66.57 ms | 16,000 B |
| GCC `-O0` | 36.30 ms | 36.70 ms | 38.78 ms | 39.23 ms | 15,952 B |

Усі чотири реалізації видали однаковий checksum. Сирі семпли та `summary.json` — у [workflow artifact](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46011438973).

### Попереднє прочитання

У цьому дуже малому fast-feedback тесті TCC виявився найшвидшим; GCC і FPC близькі за compile time, Clang повільніший. FPC не має автоматичної переваги лише через мову. Різниця у розмірі бінарника значна, але цей hosted Linux test включає FPC RTL і не є freestanding footprint виміром.

Це не фінальний вибір інструментів: runner не є машиною власника, а мікропрограма не відображає розмір реальних компонентів. Наступний крок — повторити harness на машині власника та додати production-профіль з оптимізацією й реальним кодом із репозиторію.


## Межі висновків і наступні докази

Ця розширена матриця закриває лише hosted representative-workload tranche #115. Вона ще не вимірює повний шлях «зміна → incremental build → link → focused tests → relevant repository gates», не використовує один і той самий реальний target artifact для всіх мов і не має локального run на машині власника (i5-6400 / 16 GB RAM / конкретне встановлення toolchain). Тому hosted numbers не можна перетворювати на рекомендацію замінити FPC, C, Clang чи GCC у production. Наступний окремий доказ — виконати той самий harness на машині власника, зберегти environment/source digests та порівняти тільки повтори з однаковим toolchain/target профілем.

Код envelope/table тут — окремі парні benchmark implementations. Вони перевіряють однакові визначені outputs, але не замінюють `scripts/check-m2-envelope.sh`, QEMU transcripts або SENS oracle; їхній успіх є тільки host workload parity.


**Діагностика harness:** Pascal workload-и задають `{$mode objfpc}` явно. Помилки compiler/run subprocess тепер містять команду, exit code та обрізані до 4 KiB stdout/stderr, щоб наступна невдала спроба мала діагностичний доказ, а не тільки generic CalledProcessError.
