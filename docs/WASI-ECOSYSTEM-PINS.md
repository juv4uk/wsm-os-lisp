# WASI-екосистема: pin-карта й межі оновлень

**Оновлення:** 2026-12-25 — пін CI reusable workflow перенесено на `sens@5a25ff39…`; 2026-12-11 — Lazarus source pin; інші cross-repo спостереження нижче залишаються snapshot від 2026-11-29.
**Статус:** observation + decision record; **`runtime-proven`** лише для локальних smoke-свідків інструментів, **`statically proven`** для збігів gitlink/manifest і наявності файлів, усе інше — **`UNPROVEN` / coverage limitation**
**Сфера:** `wsm-os-lisp`, `sens`, `cml`, `wsm-lazarus`, `wsm-desktop`

Це спільний артефакт для агентів екосистеми. Він не надає жодному репозиторію семантичної влади: вона належить SENS Contract 12.0.

## 1. Чинні піни `wsm-os-lisp`

| Об'єкт | Значення | Джерело | Рішення |
|---|---|---|---|
| target ABI v11 | `b2176f95e1965d6c3c425dd42bde95958d5d4469` | `target-abi-pin.lisp:5` | **не просувати** без свіжого gate |
| projection SHA | `ca9eab483faac8a09ff05adfe547b93e03580e1c78ee896c698ea2453e375ed5` | `target-abi-pin.lisp:9` | збігається з CML `tests/target_abi_v11_pin_test.rs` |
| CML compiler | `004362ea3dbda8a0d2f73eb69c5b7ae43e07a609` | `contracts/cml.lock:6` | **не просувати** до `22a68980…` без Contract-12 replay |
| CML SENS | `d0787a40fcea36501747732aa61b6de19fe29c70` | `contracts/cml.lock:7` | зріз до ратифікації Contract 12.0; залишається з чесною забороною conformance |
| fixture CML | `48f9b1566f899a48132bbff44ecf33f816e2cbd9` | `contracts/fixture-cml.lock:4` | історична фікстура, не активний компілятор |
| wsm-lazarus | `39c2943b4ccde48aa0ff8af493871a63d33fe732` (main, 2026-12-02) | `refs/wsm-lazarus-pin.lisp:7` + gitlink | оновлено; manifest/gitlink синхронізовані (`statically proven`) |
| Lazarus SENS | `2c498b35af53c085450eac6f51b87facf7f9aa47` | `refs/wsm-lazarus-pin.lisp:12` | безпосередньо містить Contract 12.0, owner-ratified 2026-10-25 |
| Lazarus mccarthy-eval | `1ae9745b66a1439c1929b0d9038c680567118a58` | вкладений gitlink `external/mccarthy-eval` у Lazarus tree | provenance dependency; не authority Lisp/SENS |
| SENS contract corpus | `f4d02afdbe5cb49fa2308d6b43f53eeca4a7b3d3`, sha256 `f72099b1627edefccd14e6cb3759f4fa9503faa403b876c7dc2cdb02db7dfbc0` | `contracts/my-lisp/lock.lisp:9-10` | збігається з `contracts/my-lisp/lock.lisp` (оновлено 2026-12-12) |
| compiler-oracle corpus | `4a5dba0d1d61103385406ef2821d76661442621c` | `contracts/my-lisp/compiler-corpus.lock.lisp:9` | ordinals `(1 2 8)` |
| Rust toolchain | `1.100.1` (`20ddd0171`, 2026-11-25), LLVM 23.1.5 | `rust-toolchain.toml` | **новий pin**; 5 цілей, rustfmt/clippy/rust-src/llvm-tools |
| CI reusable workflow | `juv4uk/sens/.github/workflows/{sync,verify}-language-contract.yml@5a25ff39…` | `.github/workflows/sync-my-lisp-contract.yml:25,36` | **оновлено 2026-12-25** з `bb651be6…`; див. п. 2.6 |

## 2. Що оновлено цим проходом

1. `refs/wsm-lazarus-pin.lisp`: хибний label `(nested-sens-contract . "9.0")` → `12.0` з датою й статусом. SHA **не змінено**: `2c498b35…` справді містить Contract 12.0; `9.0` належить tier-1 corpus baseline Lazarus, а не цьому SENS commit. Те саме виправлено в `docs/ADR-009…:47`.
2. `AGENTS.md:20`: урізаний `48f9b156...` розширено до повного 40-символьного SHA з `contracts/fixture-cml.lock`.
3. `.github/workflows/sync-my-lisp-contract.yml`: `@main` → точний `bb651be6…`, той самий revision, що в `contracts/my-lisp/lock.lisp`. Обидва workflow-файли перевірені `git cat-file -e` на цьому коміті (`statically proven`).
4. Додано `rust-toolchain.toml` із точною версією та цілями `x86_64-pc-windows-msvc`, `x86_64-unknown-none`, `x86_64-unknown-uefi`, `wasm32-wasip1`, `wasm32-unknown-unknown`. `rustup show` у каталозі репозиторію підтверджує active toolchain `1.100.1-x86_64-pc-windows-msvc` і всі 5 цілей (`runtime-proven` для інструменту).
5. 2026-12-11: `wsm-lazarus` gitlink/manifest просунуто з `f5f795ce095f301e987d74aed57948d1bc4e137c` до `39c2943b4ccde48aa0ff8af493871a63d33fe732`. Вкладений SENS pin не змінився; у новому дереві також зафіксований `external/mccarthy-eval` = `1ae9745b66a1439c1929b0d9038c680567118a58`. Історичний G3.2 oracle залишається окремо прив'язаним до старого SHA `f5f795…` у власному provenance і не є активним source pin.
6. 2026-12-25: пін CI reusable workflow у `.github/workflows/sync-my-lisp-contract.yml` перенесено з `bb651be64453c12aae66169f2f66bf7bd7daf503` на `5a25ff3946b1e79d88adb8e9a276f33eb9c7c1a5` (2026-09-28, «ci: finish GitHub-hosted runner migration (#1617)»); те саме в `scripts/check-wasi-pin-map.sh` (рядки 19, 20, 70). Причина: історію `sens` переписано 20.12.2026, і `bb651be6…` більше не має спільного предка з `main` (`compare` → 404 «No common ancestor»), тож GitHub не міг знайти викличний workflow і прогін падав з 0 jobs. Обидва файли на `5a25ff39…` мають ті самі blob-и, що на `main` (`93f4ea386709959c4c9ed0bd4e450ea2311062cc` і `0534b2a80058a6643596d212442d42aa5d31737e`); `5a25ff39…` — предок `main` (`compare`: ahead 36269, behind 0). Рядок про SENS contract corpus приведено до `contracts/my-lisp/lock.lisp` (`f4d02afd…`, 2026-12-12).

## 3. Що свідомо НЕ оновлено

| Кандидат | Чому не оновлюємо |
|---|---|
| `b2176f95…` → `a4b6c44f…` (target ABI) | Локальний `wsm-target-contract` — shallow/grafted, pinned object відсутній; не можна довести еквівалентність двох комітів. CML уже тестує `a4b6c44f…` із тим самим projection SHA, але це **не** доказ для нашого gate. Потрібен свіжий `check-target-abi-authority.sh`. |
| `004362ea…` → `22a68980…` (CML) | Новий WASI backend у 8 комітах не пройшов Contract-12 replay/negative witness у цьому репозиторії. CML-агент ще працює (незакомічені `compatibility.lisp`, `docs/wasi-backend.md`, `src/sens_current_lowering.rs`, `tests/wasi_backend_test.rs`). |
| `d0787a40…` → Contract 12.0 SENS у CML | CML явно відстежує `92739b05…` як observed-current, але root AST/IR і решта backends ще не мігровані. AGENTS.md забороняє заявляти повну conformance. |
| `59cf0b31…` → `92fafd34…` (sens) | sens-агент активно пушить WASI-коміти (`140bf9900`, `92fafd34…` тощо); локальна гілка `main` відстає на 10. Фіксувати рухомий tip як пін не можна; для CI обрано стабільний `bb651be6…`. |
| Guix channel lock | У `wsm-os-lisp` немає `channels.lock.scm`; у `wsm-desktop` він є (`4e5195be…`). Додавання — окремий перевірений зріз, не частина цього оновлення. |
| 54 SHA в `branch-disposition.lisp` | Архівні адреси за наказом «жодних нових гілок»; просуванню не підлягають. |

## 4. Перехресний стан (на 2026-11-29, read-only)

| Репо | HEAD / pin | WASI-стан | Застереження |
|---|---|---|---|
| `sens` | локальний `main` `59cf0b31…` [origin/main: behind 10]; remote `92fafd34…` | Contract 12.0 ратифіковано; remote додає WASI/D7/Core backend; `rust-toolchain.toml` = `1.99.0` | **розбіжність toolchain**: sens `1.99.0` vs тут `1.100.1` — треба узгодити |
| `cml` | `master 22a68980…`; SENS gitlink `d0787a40…`; observed-current `92739b05…`; ABI `a4b6c44f…` | WASI backend у `wasm32-wasip1`, allowlist `fd_write`/`proc_exit`, Wasmtime 51.0.0 | робоче дерево має незакомічені зміни іншого агента |
| `wsm-lazarus` | `f5f795ce…`; SENS gitlink `2c498b35…`, mccarthy-eval `1ae9745b…` | FPC-свідок, `lazarus-native-d3-physical-witness/v1` у `evidence/nativeeval-g3-2/witness.json` | **обидва submodule не ініціалізовані** → `scripts/check-pin.sh` зараз не пройде |
| `wsm-desktop` | гілка `feat/fpc-pe-exports-inventory-20261128`, HEAD `6a66ca7…`, PR #844 OPEN | Guix `4e5195be…`; FPC WASI `6b9f4533…`; `wsm-wasi-witness/1`, naming `wsm-*.wasm` | Guix-чек PR #844 був `IN_PROGRESS`; зелений Pascal-чек **не** доводить WASI witness |
| `wsm-os-lisp` (цей репозиторій) | Rust `1.100.1`, Wasmtime `51.0.0` | `wsm-core` на `wasm32-wasip1`; 24 pinned G3.2 result record; схеми `wsm-rust-wasi-lisp-witness/1`, `wsm-rust-fpc-pinned-parity/1`, `wsm-rust-lisp-fresh-fpc/1`; allowlist 4 імпорти | oracle скопійовано з `wsm-lazarus` під SHA `b89a7b5d76ab43cdd5091b7294064a3ad196a7995656438a51e3af9679483d78`; FPC-паритет за замороженим записом + локальний свіжий компілят FPC `3.2.2` (CI лише перевіряє Witness); не повна conformance |

Snapshot бота `sync-language-contract.yml` зберігається в `contracts/my-lisp/upstream-observation.lisp` (SHA збігається з `contracts/my-lisp/lock.lisp`), а не поверх активного `contracts/my-lisp/language-contract.lisp`. Причина: спостережуваний зріз `sens@bb651be…` містить до-12.0 формулювання в `note`, тому пряме перезаписування ламає вимогу «контракт всюди 12». Спостереження лишається provenance; чинна локальна проєкція — Contract 12.0.

Оновлення 2026-11-30: у споживацьких `AGENTS.md` активну владу переведено на Contract 12.0 — `wsm@bc64822b4e0cafd44fcd8dfcc8b92d0e957074f5`, `wsm-os@19995f5cec894429bf348ab9fd9d4c49a7ff24b4`, `wsm-cuda@881a5281768d9ae997c5e06553310d619dc94244`, `wsm-target-contract@50e5b08e0eac9bbf35c3c0d3cea77a02a265b957`. У `wsm-target-contract` також виправлено застарілий «поточний факт» про ABI v9/SID8: реальна проєкція — v11 з `(target-scope . sens-contract-12)`. CI `wsm-target-contract` `46330247141` success, `wsm-cuda` `46330212772` success; `wsm` і `wsm-os` не мають окремого workflow для `AGENTS.md`-only змін. `cml` не змінювався: там брудне робоче дерево іншого агента.

## 5. Спільні конвенції для WASI-свідка

- Формат result record: байт-у-байт stdout/stderr/exit + SHA-256 модуля + `--runtime-version` (за зразком `wsm-desktop/scripts/wasi_smoke.py`, схема `wsm-wasi-witness/1`).
- Нейминг: `wsm-*.wasm` як build output; жодного `*_wasm`; бінарники в repo не комітимо.
- Розділення заяв: build-чек і witness-чек — окремі jobs; `not-run` падає, а не стає зеленим.
- Capability surface: `wasm32-wasip1`, Preview 1, мінімум `fd_write`/`proc_exit`; файлова система й мережа — лише через явні хости.
- Мова не визначає семантику: Rust/WASI — субстрат; довідковий oracle — pinned result record, не host boolean.
- Схема цього репозиторію — `wsm-rust-wasi-lisp-witness/1`: окрім stdout/stderr/exit фіксує SHA-256 WASI-модуля, allowlist імпортів і шлях/oracle SHA; генерується `scripts/check-rust-lisp-machine.sh`.

## 6. Відкриті питання для координації

1. Яку версію toolchain узгодити для всієї екосистеми — `1.99.0` (sens) чи `1.100.1` (тут)?
2. Чи ініціалізувати `external/sens` і `external/mccarthy-eval` у `wsm-lazarus` (їхній `check-pin.sh` зараз не проходить)?
3. Після якого саме witness можна просунути CML pin у `wsm-os-lisp` на `22a68980…`?
4. Чи додати Guix channel lock у `wsm-os-lisp` за зразком `wsm-desktop/channels.lock.scm`?
5. Чи прийняти `92739b05…` як observed-current contract у нашому pin-маніфесті окремо від build-SENS `d0787a40…`?
