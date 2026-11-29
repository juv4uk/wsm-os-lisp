# ADR-010: Rust + WASI як субстратний свідок SENS, не джерело семантики

**Дата:** 2026-11-29
**Статус:** ACCEPTED — пряма директива власника «основна мова буде раст»; **implementation evidence — NOT YET PROVEN** (див. §6)
**Пов'язано:** ADR-008 (time-first), ADR-009 (відкрита мовна політика), SENS Contract 12.0, `contracts/my-lisp/lock.lisp`, `docs/WASI-ECOSYSTEM-PINS.md`

## 1. Рішення

Власник обрав Rust основною мовою реалізації `wsm-os-lisp`. Це **зміна субстрату виконання**, а не зміна мовної семантики:

- `wsm-os-lisp` лишається **нативним/детермінованим свідком** — відтворює pinned result record, а не вигадує локальну істину;
- нормативна семантична влада належить **juv4uk/sens Contract 12.0** (`contracts/language-contract-12.lisp`, version `12.0`, 2026-10-25, `owner-ratified-active`);
- `my-lisp` і його `canon.lisp` — історичний/довідковий oracle corpus, доступний лише через зафіксований у `contracts/my-lisp/lock.lisp` зріз SENS; жоден host-boolean не є підміною result record.

Це рішення знімає залишкову дію ADR-003/ADR-004 («RUST = 0») як активної заборони; вони зберігаються лише як архів, згідно з ADR-009.

## 2. Шари й цілі

| Шар | Мова / профіль | Що робить | Куди не входить |
|---|---|---|---|
| `core` | Rust `no_std`, за замовчуванням `no_alloc` | reader, evaluator, значення, GC/arena | WASI-специфічні виклики, `std::alloc`, система файлів, мережа |
| `host` | Rust `std` | CLI/REPL, запуск WASM через `wasmtime`, тести, бенчмарки | не лінкується у WASM-модуль |

Цілі (зафіксовані в `rust-toolchain.toml`):

- `wasm32-wasip1` — основний свідоцький target;
- `wasm32-unknown-unknown` — браузерні/вбудовані сценарії;
- `x86_64-unknown-none` — bare-metal механізм;
- `x86_64-unknown-uefi` — UEFI bootloader;
- `x86_64-pc-windows-msvc` — reference-хост розробки.

## 3. Межа WASI

Дозволені імпорти ядра: `fd_write` (stdout/stderr), `clock_time_get` (лише поза семантичним шляхом), `args_get`/`environ_get` (RPC/CLI), `random_get` — лише якщо свідок явно вимагає випадковості й це зафіксовано у witness.

Заборонено в `core`: прямий доступ до файлової системи, мережі, process spawn, `fd_readdir`, write-операції над шляхами. Усе через явні capability-хости. Ця межа звіряється інвентарем імпортів (за зразком `cml-wasm-imports`) і негативним тестом, а не декларацією.

## 4. Детермінізм

- у семантичних шляхах заборонено покладатися на випадковість, час і порядок ітерації `HashMap`;
- result record порівнюється байт-у-байт (stdout/stderr/exit), за зразком `wsm-wasi-witness/1` з `wsm-desktop`;
- WASI-модуль має відтворюваний хеш за фіксованого toolchain; якщо хеш відрізняється — фіксується розбіжність, а не «нова еталонна версія».

## 5. Що НЕ змінюється

- SENS Contract 12.0 — семантична влада, включно з `(implementation-completeness . not-asserted)` і забороною заявляти release-GO;
- target ABI v11 (`b2176f95e1965d6c3c425dd42bde95958d5d4469`) і boot contract;
- `src/runtime.s` лишається чинним перевіреним механізмом, доки P2 parity witness не зелений;
- evidence gates P0–P4, безпечні апаратні операції й розрізнення QEMU/host/фізичних доказів;
- жодного нового переписування `my-lisp` або CML.

## 6. Вертикальні зрізи — стан

| Зріз | Рівень / ціль | Критерій | Стан |
|---|---|---|---|
| 1. `reader → eval` | `core`, `wasm32-wasip1` | `(+ 1 2)` → `3` у `wasmtime`; `cargo build --target wasm32-wasip1` без `std` | NOT STARTED |
| 2. `canon-conforms?` | `core`, pinned corpus | збіг із pinned result record; розбіжність = баг | NOT STARTED |
| 3. WASI-хост REPL | `host`, `std` | `(car '(a b))` → `a`, `core` без нативних залежностей | NOT STARTED |
| 4. Паритет із `wsm-lazarus` | `host` | однаковий набір тестів на FPC- і Rust/WASI-свідку | NOT STARTED |

Кожен зріз закривається лише за Definition of Done `AGENTS.md`: рівень, user journey, fail-safely тригери, evidence, docs тим самим комітом, без «тимчасових обходів».

## 7. Перевірка

- `rust-toolchain.toml` — точна версія `1.100.1`, компоненти й цілі; Smoke-свідки інструменту: `C:/Users/juv4u/AppData/Local/Temp/opencode/rust-smoke/EVIDENCE.md` (`runtime-proven` для тривіальних програм, **не** для WSM-семантики).
- Pin-карта екосистеми: `docs/WASI-ECOSYSTEM-PINS.md`.
- Мовна політика: `scripts/check-language-policy.sh` не забороняє Rust (перевірено).
