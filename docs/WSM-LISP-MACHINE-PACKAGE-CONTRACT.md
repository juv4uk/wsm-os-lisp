# Контракт пакета Lisp-машини WSM v1

**Статус:** `INITIAL_INVENTORY` — первинна інвентаризація, не заява про завершення пакета.  
**Власник:** [#74 — WSM Lisp-machine package](https://github.com/juv4uk/wsm-os-lisp/issues/74).  
**Машинне джерело:** [`contracts/wsm-lisp-machine-package-v1.json`](../contracts/wsm-lisp-machine-package-v1.json).  
**Перевірка:** `python3 scripts/check-wsm-lisp-machine-package.py`.
**Регресійні тести:** `python3 -m unittest discover -s tests -p 'test_wsm_lisp_machine_package.py' -v` — перевіряють контекстні посилання для `NOT_RUN`, наявність усіх файлів та fail-closed вимоги для QEMU `PASS/PARTIAL`.

## Межа повноважень

- **SENS Contract 12.0** — єдине джерело мовної семантики та Core-ідентичностей.
- **CML** — розбір, допуск семантики, IR та емісія артефактів.
- **WSM OS Lisp** — target/runtime, системний пакет Lisp-машини, пристрої, образ, debugger та докази виконання.
- **x86-64 / UEFI / MMIO / DMA / VirtIO** — механізми реалізації; їхні адреси, регістри й структури не стають SENS-ідентичностями.

Запис `WSM-PACKAGE-SEMANTIC` не означає нового резидента SENS Core. `CONSUMES-CORE` означає лише, що операція може споживати звичайні допущені значення SENS; це не передає їй семантичної влади. `BRIDGE` позначає явну межу між артефактом/значеннями SENS та станом WSM.

## Як читати класифікацію

| Клас | Значення |
|---|---|
| `WSM-PACKAGE-SEMANTIC` | Поведінка системного пакета належить WSM, а не SENS Core. |
| `TARGET-SERVICE` | Обмежена служба цільового середовища: пристрій, DMA або I/O. |
| `MECHANISM-ONLY` | Низькорівневий механізм/свідок; це ще не package API. |
| `FUTURE-UNPROVED` | Запропонована функція, для якої не встановлено реалізацію та доказ. |

Статус доступності є окремим від класу: наприклад, `TARGET-SERVICE` може мати лише mechanism witness. Відсутня реалізація — не порожня успішна відповідь.

Поле `qemu_evidence.references` містить посилання на наявні файли джерел, дизайну або доказів. Такі посилання дозволені й для `NOT_RUN`: вони пояснюють контекст, але **не** означають, що QEMU запускався. Лише `qemu_evidence.status` визначає `PASS`, `PARTIAL` або `NOT_RUN`. Валідатор перевіряє існування кожного вказаного файла незалежно від статусу; для `PASS/PARTIAL` вимагається щонайменше одне посилання.

## Інвентар операцій

| Операція | Клас | Поточний стан | QEMU |
|---|---|---|---|
| `INSTALL-DEFINITION` | WSM-PACKAGE-SEMANTIC | PARTIAL_MECHANISM_ONLY | PARTIAL |
| `DESCRIBE-DEFINITION` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `INSPECT-OBJECT` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `BACKTRACE-TASK` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `HEAP-SUMMARY` | FUTURE-UNPROVED | HOSTED_REFERENCE_ONLY | NOT_RUN |
| `DISASSEMBLE-DEFINITION` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `TASK-STATE` | FUTURE-UNPROVED | BLOCKED_DEPENDENCY | NOT_RUN |
| `SUSPEND-TASK` | FUTURE-UNPROVED | BLOCKED_DEPENDENCY | NOT_RUN |
| `RESUME-TASK` | FUTURE-UNPROVED | BLOCKED_DEPENDENCY | NOT_RUN |
| `ABORT-TASK` | FUTURE-UNPROVED | BLOCKED_DEPENDENCY | NOT_RUN |
| `SAVE-LIVE-IMAGE` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `RESTORE-LIVE-IMAGE` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `REBIND-CAPABILITIES` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `EVENT-HISTORY` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `EVENT-RING-APPEND` | FUTURE-UNPROVED | NOT_IMPLEMENTED | NOT_RUN |
| `MMIO-CAPABILITY` | TARGET-SERVICE | QEMU_PACKAGE_PATH_WITNESSED | PASS |
| `MMIO-READ` | TARGET-SERVICE | QEMU_PACKAGE_PATH_WITNESSED | PASS |
| `MMIO-WRITE` | TARGET-SERVICE | QEMU_PACKAGE_PATH_WITNESSED | PASS |
| `PCI-CONFIG-READ` | TARGET-SERVICE | QEMU_MECHANISM_ONLY | PASS |
| `BLOCK-READ` | TARGET-SERVICE | QEMU_MECHANISM_ONLY | PASS |
| `BLOCK-WRITE` | TARGET-SERVICE | QEMU_MECHANISM_ONLY | PASS |
| `BLOCK-FLUSH` | TARGET-SERVICE | QEMU_MECHANISM_ONLY | PASS |
| `GC-COLLECT` | WSM-PACKAGE-SEMANTIC | BLOCKED_BY_ROOT_COMPLETENESS | NOT_RUN |
| `ROOT-ENUMERATION` | MECHANISM-ONLY | PARTIAL_QEMU_WITNESS | PARTIAL |

Машинний JSON для кожного рядка зберігає обов'язкові поля: `observable_law`, `current_evidence_task`, `availability_status`, `qemu_evidence`, `survives_image_relocation`, `failure_mode` та `core_relationship`. Всі 24 записи наразі мають `survives_image_relocation = NOT_PROVEN`.

## Межі наявних доказів

### Визначення

`WSM-OS-CONSTITUTION-GLOBAL-ENV-MECHANISM` та `scripts/check-constitution-global-env.sh` доводять у QEMU три форми механізму таблиці визначень: bind/redefine, unbound-name та OOM. Це hand-written assembly fixtures. Вони **не** доводять CML-produced package call, hosted/QEMU parity або те, що таблиця є коренем GC чи зберігається в live image. [Капсула визначення](DEFINITION-CAPSULE.md) — метадані/походження, а не loader, world image чи дозвіл на hot replacement.

### MMIO та PCI

`scripts/check-mmio-device-op.sh` разом із `scripts/check-mmio-bounded-poll.sh` підтверджують обмежений current-SENS → CML → target → QEMU шлях для opaque MMIO capability, read/write та bounded polling. Мутаційний gate доводить fail-closed поведінку для неправильного capability, bounds, provisioning і mapping. PCI config read має власний QEMU target-mechanism witness, але тут **не** зарахований як CML package-path доказ.

### Block I/O

`scripts/check-m2-sector-roundtrip.sh` доводить на QEMU bounded sector-0 послідовність `IN-zero → OUT-512 → FLUSH → IN-pattern` і збіг digest. Це позитивний VirtIO mechanism witness, а не доказ публічного Lisp-package виклику. `#77` clean-restart persistence — інша межа; одного same-boot round trip недостатньо для заяви про збереження після reboot або power-loss durability.

### GC

`scripts/check-gc-root-map-wire.sh` має QEMU свідок класифікації root-map (certified, empty, nested closure та негативні записи). Він не є працюючим collector: немає mark/sweep, reclamation, survival across collection, OOM replacement або доказу повноти CML-generated root maps для всіх allocator/frame paths. Тому `GC-COLLECT` залишається заблокованим, а #61 — відкритою залежністю. Колектор не можна активувати на підставі лише root-location свідків.

## Fail-closed правила

1. Невідома операція, невідомий об'єкт або відсутній package entrypoint — явний стан unavailable/condition, не `nil`, не порожній успіх.
2. Невідомий/підроблений capability, out-of-bounds offset, відсутній mapping, DMA ambiguity, device timeout або nonzero device status — named failure до небезпечного доступу чи публікації результату.
3. Відсутній root metadata не означає `CERTIFIED-EMPTY`; суперечливий запис відхиляється.
4. Image restore не може використовувати збережені raw runtime pointers. Capability rebinding потребує поточного target provisioning.
5. QEMU, hosted та фізичне залізо — різні класи доказів. Жоден QEMU свідок не є physical-hardware graduation.

## Наступні вузли

- #74: реалізувати й перевірити package API для definition/inspection/task/image/history без дублювання SENS Core.
- #124–#126: окремо узгодити FFI, CML artifact consumer та інтеграційний oracle; не відновлювати FFI зі старих гілок навмання.
- #61 → #60: спершу повний точний root protocol, потім collector; не міняти порядок.
- #82 → #77: відокремити mechanism-level секторний доказ від package surface і clean-restart envelope.

Цей документ є первинним знімком статусу на 2026-12-17. Будь-яке підвищення статусу потребує нового конкретного witness та оновлення машинного реєстру; текст сам по собі не змінює реалізацію.
