# ADR-010: Rust + WASI як субстратний свідок SENS, не джерело семантики

**Дата:** 2026-11-29
**Статус:** ACCEPTED — пряма директива власника «основна мова буде раст»; Slice 1–2: **PASS** для відтворення pinned G3.2 result record; повну conformance Contract 12.0 **NOT ASSERTED** (див. §6)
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

У цьому зрізі ядро оголошує **рівно чотири** імпорти `wasi_snapshot_preview1`: `args_sizes_get`, `args_get`, `fd_write` (descriptor 1 — stdout, 2 — stderr), `proc_exit`. `clock_time_get`, `random_get` й `environ_get` не оголошені й не потрібні: жоден семантичний шлях не залежить від часу чи випадковості. Хост перевіряє інвентар імпортів модуля перед інстанціюванням і відмовляє на будь-який інший імпорт.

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
| 1. `reader → eval` | `core`, `wasm32-wasip1` | допущена українська проєкція D1/D3/D7 з pinned witness; усе інше fail closed | **PASS** — 19 позитивних записів, `no_std`/без alloc |
| 2. `canon-conforms?` | `core` + pinned witness | байт-у-байт stdout/stderr/exit для всіх 24 записів; розбіжність = баг | **PASS** — oracle SHA `b89a7b5d76ab43cdd5091b7294064a3ad196a7995656438a51e3af9679483d78` |
| 3. WASI-хост REPL | `host`, `std` | інтерактивний REPL поверх `core`, без нативних залежностей у ядрі | **PASS** — `--repl` читає рядки stdin, викликає той самий WASI-модуль, байт-у-байт звіряє 4 прийняті та 1 відхилений рядок; відхилення не перериває сеанс |
| 4. Паритет із `wsm-lazarus` | `host` | однаковий набір тестів на FPC- і Rust/WASI-свідку в одному гейті | **PASS** — 19 позитивів і 5 негативів звіряються з байт-у-байт Rust/WASI, замороженим FPC-записом і локальним свіжим FPC-компілятом (`fresh_compile: true`); у CI без FPC/локальних репозиторіїв перевіряється закомічений Witness, не `apt install` |

Кожен зріз закривається лише за Definition of Done `AGENTS.md`: рівень, user journey, fail-safely тригери, evidence, docs тим самим комітом, без «тимчасових обходів».

**Чому не `(+ 1 2)` → `3`:** вихідний критерій зрізу 1 був ілюстрацією, а не pinned result record. У цьому репозиторії немає ратифікованого oracle для D12-арифметики, тому свідок відтворює результат-рекорди `wsm-lazarus`, а не вигадує локальну істину. Арифметичне співставлення буде окремим зрізом після появи відповідного pinned witness.

## 7. Evidence цього коміту

- level: `core` (механізм), `host` (гарнес); target: `wasm32-wasip1`; portable `no_std`;
- user journey: розробник запускає `bash scripts/check-rust-lisp-machine.sh`, бачить 24 рядки `CASE ... matched=true`, один `CASE negative ... fail_closed=true` і фінальний `RUST-LISP-MACHINE-PASS` з SHA-256 модуля; у REPL режимі `wsm-host --wasm ... --repl` друкує результат кожного рядка stdin, а відхилений рядок не перериває сеанс;
- fail safely: невідома проєкція, символ без прив’язки, хибна арність, порожня голова для `перше`/`решта`, переповнення арени й зайвий ввід дають exit 1, порожній stdout і жодного часткового результату; для п’яти pinned негативів stderr байт-у-байт збігається з SENS-записом;
- evidence: `evidence/lazarus-nativeeval-g3-2/witness.json` (копія з pin-шляху, provenance у `PROVENANCE.md`, SHA див. вище), `evidence/rust-lisp-machine/witness.json` (генерується гейтом; module SHA-256 `3c1117f1e2844eb0d7076cc5b1aa823eacde636c8672d8b4d1ac1c1a8601d292` у CI run `47676689985` на commit `6598b637`), `crates/wsm-core/src/lib.rs` (selftest на всі 24 записи), CI job `rust-lisp-machine`;
- REPL evidence: `scripts/check-rust-lisp-repl.sh` (`RUST-LISP-REPL-PASS`), CI step `Replay interactive host REPL over the same WASI core` у job `rust-lisp-machine`;
- parity evidence: `scripts/check-rust-lisp-fpc-parity.sh` (`RUST-LISP-FPC-PARITY-PASS`), `evidence/rust-lisp-fpc-parity/witness.json` (`wsm-rust-fpc-pinned-parity/1`), CI step `Compare frozen FPC and Rust/WASI outcomes over pinned records`;
- fresh FPC evidence: `scripts/check-rust-lisp-fresh-fpc.sh` (`RUST-LISP-FRESH-FPC-PASS`), `evidence/rust-lisp-fresh-fpc/witness.json` (`wsm-rust-lisp-fresh-fpc/1`, FPC `3.2.2`, `lazarus_head=f5f795ce…`, `sens_authority_pin=1f1bf676…`, 24/24 records); локальний прогон компілює `test-nativeeval.pas` з `git archive` pinned SENS у фіксованому каталозі `${TMPDIR:-/tmp}/wsm-rust-lisp-fresh-fpc`, тому `native_binary_sha256` відтворюється між запусками (перевірено двома прогонами); CI-крок перевіряє закомічений Witness і друкує `FRESH-FPC-VERIFY-ONLY`, не встановлюючи FPC;
- CI: run `46324310367` на `0ddefd0947a557b63cb4a291ba264477af3e5aa8` — `contracts` success, `rust-lisp-machine` success (2m27s), byte-exact host witness завантажено artifact'ом; run `46331529056` на `727bf6679981d71d5d66ea7d50b682366807a8d6` — `contracts` success, усі п'ять кроків `rust-lisp-machine` green (replay → REPL → frozen parity → fresh-FPC verify → uploads), `Docs in change` `46331529047` success, `ADR ratification` `46331529055` success;
- Current CI after tri-colour WASI arena + UART boundary updates: run `47676092876` on `6598b6376741f7e929d4093fbd1f306085131756` — `contracts`, `rust-lisp-machine`, `Docs in change` and `ADR ratification` all SUCCESS; 24/24 SENS records, 5-line host REPL, frozen FPC/Rust parity 24/24, fresh-FPC record-level rebinding 24/24; module SHA-256 `5f08db6fb7fbb4d9f000bd7fc21481387404ca9d533d47b8a0c6dc005d846474`.
- ports comparand: SENS `sens_stdout`/`sens_stderr`/`sens_exit` з pinned witness; жодного редагування еталона;
- залізо: watt/MeV тут не вимірюється; switches — pinned toolchain `1.100.1`, wasmtime `51.0.0`, i5-6400/16 GiB host profile з `docs/OWNER-HARDWARE-PROFILE.md`; AVX2/GPU не є вимогою цього зрізу.

## 8. Питання власнику для розбору цього фрагмента

1. Чому `Value::Atom` зберігає діапазон байтів вводу, а не рядок чи власний enum імен? Що саме тут належить reader-у, а що — SENS-імені?
2. Що змінюється, якщо `Pair(u16, u16)` замінити на вказівник? Чому індекс арени безпечніший для fixed-capacity Witness?
3. Чому D7-таблиця — це pin-дані з oracle, а не обчислення з Unicode? Хто володіє законом 7-бітного слова?
4. Що саме робить `arity()` з `(як-є)` і чому помилка має вийти до оцінки аргументу?
5. Чому REPL створює свіжий WASM-instance на кожен рядок, а не тримає стан у `core`? Що зміниться з arena/GC, коли інтерактивна сесія стане вимогою наступного зрізу?
6. Чому для свіжого FPC-свідка береться `git archive` pinned SENS, а не поточний `main` цього репозиторію?
7. Чому CI перевіряє закомічений Witness замість того, щоб ставити FPC через `apt install`? Який стан залишається недоведеним у такому разі?
8. Чому негативні записи звіряють `native_exit` із замороженим записом, а не з `sens_exit=1`?

## 9. Перевірка

- `rust-toolchain.toml` — точна версія `1.100.1`, компоненти й цілі; Smoke-свідки інструменту: `C:/Users/juv4u/AppData/Local/Temp/opencode/rust-smoke/EVIDENCE.md` (`runtime-proven` для тривіальних програм, **не** для WSM-семантики).
- Pin-карта екосистеми: `docs/WASI-ECOSYSTEM-PINS.md`.
- Мовна політика: `scripts/check-language-policy.sh` не забороняє Rust (перевірено).

## 10. Bounded arena collection / Обмежене збирання арени

`wsm-core::Arena::collect(&mut roots)` is a moving, bounded
**tri-colour tracing compactor** for the **Rust/WASI witness arena only**.
The caller supplies the complete mutable root set. The mark phase uses White
(unseen), Gray (queued) and Black (fully traced) states; each reachable
`Pair` edge is visited once. A forwarding table builds a compacted image and
rewrites pair handles in live slots and roots before the arena is replaced.
Cycles are bounded by the fixed 512-slot worklist. Reachable `Nil` values
are preserved. An out-of-range handle returns `Error::InvalidHandle` without
changing the arena or roots. Exhausted storage returns the separate,
deterministic `Error::OutOfMemory` diagnostic `WSM-CORE-OOM`, not the
general `Overflow` condition.

Це механізм арени **лише Rust/WASI-свідка**. Викликач передає повний змінний
набір коренів. Фаза позначення використовує три кольори: White (ще не
відвідано), Gray (у черзі), Black (усі дочірні ребра перевірено); кожне
досяжне ребро `Pair` обходиться один раз. Таблиця перенаправлення будує
ущільнений знімок і переписує індекси в живих слотах та коренях до заміни
арени. Цикли обмежені worklist на 512 слотів. Досяжний `Nil` зберігається.
Handle поза межами арени повертає `Error::InvalidHandle` без зміни стану.
Вичерпання фіксованої місткості повертає окрему детерміновану помилку
`Error::OutOfMemory` (`WSM-CORE-OOM`), а не загальний `Overflow`.

The separate `MAX_ELEMENTS=16` ceiling is removed from the Rust/WASI
core. The reader builds proper lists by extending arena-backed tail slots;
D7 source projection appends coordinate nodes the same way. The evaluator
retains only the first two argument handles needed by the currently admitted
forms, but traverses the complete proper argument list to report exact arity.
List length and D7 projection length therefore have no independent 16-element
limit: both remain bounded by `ARENA_CAPACITY=512` and deterministic
`Error::OutOfMemory`. `MAX_DEPTH=16` remains as a separate recursion guard.

The first evaluator collection still runs only at the completion boundary in
`evaluate()`: parsing and evaluation have returned, their local temporaries
are dead, and the returned `Value` is supplied as the complete root slice.
`evaluate()` returns the relocated root after compaction. This cannot reclaim
memory before that boundary or recover an OOM during parsing/evaluation.
Allocation-time collection remains blocked until pending arguments and active
evaluator frames have explicit roots. This integration does not collect the
separate x86-64 Assembly arena or consume the CML root-map wire format.

Окреме обмеження `MAX_ELEMENTS=16` вилучено з Rust/WASI ядра. Reader будує
правильні списки нарощуванням хвостових комірок арени; D7-проєкція людського
імені додає координати тим самим способом. Evaluator зберігає лише перші два
handles аргументів, потрібні наявним допущеним формам, але проходить увесь
правильний список аргументів, щоб повідомляти точну арність. Довжина списку
та D7-проєкції більше не мають окремого ліміту в 16 елементів: обидва шляхи
обмежені `ARENA_CAPACITY=512` та детермінованим `Error::OutOfMemory`.
`MAX_DEPTH=16` залишається окремим запобіжником рекурсивної глибини.

Збирання в evaluator, як і раніше, виконується лише на межі завершення
`evaluate()`: Reader та обчислення повернулися, їхні локальні тимчасові
значення більше не живі, а повернений `Value` передається як повний набір
коренів. `evaluate()` повертає перенаправлений після ущільнення корінь. Це
не може звільнити пам'ять до цієї межі або відновити обчислення після OOM під
час читання/обчислення. Збирання під час алокації залишається заблокованим,
доки відкладені аргументи й активні кадри evaluator не матимуть явних
коренів. Ця інтеграція не збирає окрему x86-64 Assembly арену й не споживає
CML root-map wire format.

The root slice is an explicit contract: any copied `Value` omitted from it
becomes unprotected and must not be used after collection. The one-shot
`evaluate()` API has exactly one managed root at its completion boundary.
A persistent REPL, globals, environments, closures, pending arguments and
active evaluator frames must each join the explicit root set before collection
moves into allocation or inner evaluator safepoints. The separate x86-64
runtime collector and the CML root-map/safepoint protocol remain independent
and are not enabled by this change.

Набір коренів — явний контракт: будь-яка копія `Value`, не включена до
нього, не захищається і не може використовуватися після збирання. Поточний
одноразовий API `evaluate()` має рівно один керований корінь на межі
завершення. Перед перенесенням GC у процес алокації або внутрішні safepoint-и
evaluator потрібно додати до явного набору коренів постійний стан REPL,
глобальні значення, середовища, замикання, відкладені аргументи й активні
кадри evaluator. Окремий x86-64 runtime collector та протокол CML
root-map/safepoint залишаються незалежними й цим зміною не вмикаються.


## 11. Fresh FPC witness rebinding / Перевірка актуальності FPC-свідка

The committed `evidence/rust-lisp-fresh-fpc/witness.json` retains
`rust_witness_sha256` as the digest of the Rust/WASI witness file that was
present when the FPC result records were produced. This is provenance, not a
requirement that a later Rust build reproduce byte-identical JSON metadata or
the same WASM module digest.

On every CI verification, `scripts/check-rust-lisp-fresh-fpc.sh` now binds
the committed FPC records to the **current** Rust/WASI witness at record level:
all 24 unique source projections must exist in the pinned SENS oracle, the
FPC record must match the pinned native result/exit, and the Rust record must
match the pinned SENS stdout/stderr/exit. Positive cases must agree byte-for-byte
between FPC and Rust; negative cases must both reject with empty stdout while
retaining their independently pinned exit-code mappings.

Це розділяє дві різні речі: `rust_witness_sha256` зберігає походження FPC
артефакту на момент його створення, а поточний CI перевіряє актуальну
відповідність **усіх 24 записів** через спільний SENS oracle. Зміна
не дозволяє застарілому чи неповному FPC corpus пройти: пропущені, дубльовані,
невідомі або змінені записи, неправильні виходи чи будь-яка розбіжність
позитивних результатів призводять до FAIL. Негативні записи звіряються з
окремими FPC та Rust кодами відхилення, не прирівнюючи їх штучно один до
одного.
## 12. One-shot evaluator collection boundary / Межа збирання після одноразового evaluate

On 2026-12-06, `evaluate()` began invoking the Rust/WASI tri-colour arena compactor only after parsing and evaluation have returned successfully. At that point its sole managed result is passed as the complete mutable root slice; the relocated result is returned with the compacted arena. This reclaims intermediate reader/evaluator nodes after a successful one-expression evaluation.

Verified in WSM Actions run `47676689985` on `18ae2f3f`: `contracts` SUCCESS and `rust-lisp-machine` SUCCESS; the 24-record SENS replay, five-line host REPL, frozen FPC parity and fresh-FPC record-level verifier all passed. The WASM module SHA-256 for that run is `3c1117f1e2844eb0d7076cc5b1aa823eacde636c8672d8b4d1ac1c1a8601d292`.

Це **не** allocation-time collection: OOM під час читання/обчислення не відновлюється GC. І це не persistent-world collector: кожний one-shot `evaluate()` створює власну арену, тому єдиний корінь на completion boundary — результат. Перед інтеграцією у persistent REPL необхідно зробити явними корені глобальних визначень, середовищ, замикань і стану між командами. Тим більше це не збирає 4096-клітинну x86 Assembly арену й не дозволяє ігнорувати CML root-map/safepoint контракт.