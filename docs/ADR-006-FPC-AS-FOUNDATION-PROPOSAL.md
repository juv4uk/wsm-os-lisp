# ADR-006: Free Pascal as the host language of the Lisp machine
*ADR-006: Free Pascal як хост-мова Lisp-машини*

**Date/Дата**: 2026-11-26
**Status/Статус**: **ACCEPTED** — директива власника / owner directive (2026-11-26)
**Deciders/Хто вирішив**: juv4uk, owner-ратифікація 2026-11-27
**Supersedes/Заміщує**: [ADR-004](ADR-004-LISP-ASSEMBLY-PURE-ARCHITECTURE.md) (production boundary)
**Related**: [ADR-005](ADR-005-TRUST-BOUNDARY-ARBITER-NOT-KERNELLESS.md), [research/FPC-AS-OS-SUBSTRATE-2026-11-26](research/FPC-AS-OS-SUBSTRATE-2026-11-26.md), [research/PRIOR-ART-NO-KERNEL-2026-11-26](research/PRIOR-ART-NO-KERNEL-2026-11-26.md), `juv4uk/wsm-lazarus` (`docs/decisions/2026-09-18-fpc-first-vertical-ADR.md`, PROPOSED)

---

## Поточний статус мовної політики (2026-11-27)

> **Історичне рішення; мовні заборони скасовані.** Директива власника та [ADR-009](ADR-009-OPEN-LANGUAGE-AND-CODE-REUSE.md) скасовують усі blanket-обмеження на мови, включно з `RUST = 0` та обмеженням C каталогом `third_party/`. Цей ADR зберігає історію запропонованої ролі Free Pascal, але не є мовним allowlist/denylist. Будь-яка мова може бути використана в будь-якому шарі за умови сумісності ABI, тестів, безпеки й доказів.

## 0. Decision / Рішення

Власник видав текст «Промпт для агентів проєкту `wsm-os-lisp`» 2026-11-26 і
повторив його після того, як агенти показали конфлікт з ADR-004. Повторне
видавання приймається як директива.

Production-межа змінюється з «Lisp-політика + x86-64 асемблер, `RUST = 0`, нуль C»
на п'ятирівневу:

| Рівень | Мова | Що тут | Чому |
| --- | --- | --- | --- |
| 1. Bootstrap | Асемблер (inline у Pascal) | перемикання контексту, обробники переривань, атомарні операції | максимум контролю, мінімум коду |
| 2. Системний шар | **Free Pascal** | ядро, драйвери, менеджер пам'яті, GC, image loader | контроль + швидкість ітерації |
| 3. Системні бібліотеки | C через FFI, лише `third_party/` | SQLite, OpenSSL, libcurl, SDL | не переписувати те, що працює |
| 4. Політики | SENS | правила `fail safely`, межі довіри, семантика доменів | верифіковувані правила |
| 5. Середовище | Lisp (`my-lisp`) | REPL, редактор, WM, застосунки | динамічність, live redefinition |

`RUST = 0` — єдине обмеження ADR-004, перенесене без змін.

Незмінним лишається: семантична влада SENS (Contract 12.0), влада `my-lisp` над
семантикою мови, влада `cml` над IR та емісією, ADR-005 (один довірий світ,
названий стан), і чинність усіх наявних QEMU-свідків.

Ратифікація **не** стверджує, що виміри з §4 вже зроблені: вони лишаються
відкритими зобов'язаннями (§9).

## 0. Provenance note / Примітка про походження

Цей ADR має статус **ACCEPTED** з 2026-11-26. Хто саме це зробив — факт, який варто тримати поруч зі статусом:

| Що | Значення |
| :--- | :--- |
| Коміт, що поставив ACCEPTED | `947ca39`, 2026-11-26 |
| Автор коміту | `wsm-os-lisp agent <agents@wsm-os-lisp.invalid>` — **не** ідентичність власника |
| Обґрунтування в тому коміті | «The owner issued the agent prompt twice… A repeated directive is a directive» |
| Підпис власника в записі репозиторію | **відсутній** |
| Стан доказів на момент ратифікації | той самий коміт фіксує: P0 **не зелений** — вільне лінкування падає на п'яти RTL-хуках, порожня програма ~190 КБ, потрібен власний RTL |

Повторений документ — це не підпис. Тому з 2026-11-27 діє гейт `scripts/check-adr-ratification.sh`: ADR може казати ACCEPTED лише тоді, коли рядок статусу ввів власник, або коли в [`docs/decisions/OWNER-CONFIRMATIONS.lisp`](decisions/OWNER-CONFIRMATIONS.lisp) є підтвердження, додане власником. Гейт **зараз падає на цьому ADR** — це не поломка, а точний опис стану.

Два способи закрити: підтвердити (один рядок у файлі підтверджень, ваш коміт) або відкотити статус до PROPOSED і повернути ADR-004 у ACCEPTED. Обидва — ваші. Точні рядки зібрано в [RATIFICATION-REQUEST-2026-11-27](decisions/RATIFICATION-REQUEST-2026-11-27.md); агент його не підписував.

Що від цього не залежить і лишається чинним: `RUST = 0`; `src/runtime.s` — робочий механізм, доки P2 (parity slice) не зелений; жодного Pascal у production-механізмі доти, доки P1/P2 не дадуть свідків.

Це не саморобна вимога. У практиці decision governance це окремий етап — «authority and provenance»: запис фіксує, звідки рішення прийшло і що його ухвалив хтось, хто має на це право; пропозиція від агента не дорівнює ухваленому рішенню. Формулювання з галузі: «ADR з названими deciders — це рішення; ADR без них — це blog post». Формальна версія існує як IETF-чернетка про decision provenance для SCITT (листопад 2026), і вона ж чесно перелічує, чого такий запис **не** доводить: він не встановлює, що рішення було правильним, і не показує, що саме рецензент прочитав.

*Обмеження гейта, назване прямо*: git-ідентичність не є автентифікацією. Гейт підвищує ціну тихої саморатифікації й робить різницю між власником і агентом видимою в історії; він не може довести, хто натиснув «commit».

### 0.1. Інструкція власника 2026-11-27: зняти обмеження на мови

Дослівно: **«там потрібно зняти обмеження на мови»**.

Що це змінило в дереві того ж дня:

| Було | Стало |
| :--- | :--- |
| `check-no-rust.sh` тримав Pascal лише під `src/`, а C — лише під `third_party/` | прив'язки до шляхів **знято**: мова не визначається каталогом |
| назва кроку в CI — «zero-Rust boundary (ADR-004)» | «language boundary (ADR-006; RUST = 0)» |
| бюджет арбітра міряв `.s/.pas/.pp/.lpr` | додано `.c/.h`, бо C більше не прив'язаний до `third_party/` |

Що **не** змінилося: `RUST = 0`. Це єдине мовне обмеження, яке власник сформулював сам і не знімав; воно лишається, і знімається тільки його словом.

Що це **не** означає: що будь-яка мова придатна для шару механізму. Дозвіл і придатність — різні речі; придатність доводять свідки (P0/P1/P2), а не відсутність заборони.

Формальний бік: цей запис — **цитата інструкції**, а не підпис ADR. Гейт `check-adr-ratification.sh` і далі падає, доки підтвердження не з'явиться в `docs/decisions/OWNER-CONFIRMATIONS.lisp` комітом власника.

### 0.2. Власна директива 2026-11-27: права рука SENS

Власник у чаті сказав простими словами: «ми вибираєм фрі паскаль, він буде свого роду правою рукою сенс, потім с і асамлер».

**Interpretation:** SENS лишається владою смислу й законів; Free Pascal — механічний системний шар під цією владою; C і асемблер ідуть далі як субстратні інструменти. `RUST = 0` не скасовувався. Це **власна директива в чаті**, але **не git-підпис ADR-006**: для гейту потрібен owner-коміт із підтвердженням і рядком про те, хто вирішив.

## 1. Why this ADR exists / Навіщо цей ADR

Власник сформулював бачення, у якому **Free Pascal стає несучою основою** Lisp-машини: Pascal — ядро, драйвери, менеджер пам'яті, GC, image loader; C — через FFI; SENS — політики; Lisp — інтерактивне середовище.

Це архітектурна теза. За правилами репозиторію вона не може жити в чаті, у промпті для агентів або в коментарі до коду — вона мусить бути ADR. Цей файл фіксує її **як пропозицію**, щоб:

* рішення було явним і датованим;
* було видно, що саме воно змінює;
* жоден агент не почав впроваджувати його «бо промпт», поки власник не ратифікував.

## 2. What it would change / Що воно змінює

| Артефакт | Зараз (ADR-004) | Після ратифікації |
| --- | --- | --- |
| Production-межа | Lisp-політика + x86-64 асемблерний механізм, `RUST = 0`, нуль C | додається третя мова реалізації (Pascal) і четверта (C через FFI) |
| `repo.lisp` | `(capabilities x86_64 assembly …)`, `(non-authorities …)` | перелік мов і авторитетів переписується |
| `scripts/check-no-rust.sh` | забороняє Rust-прошарок | став перевіркою мовної межі; з 2026-11-27 — без прив'язки до шляхів, `RUST = 0` лишається |
| `scripts/check-role-authority.sh` | перевіряє рольові межі | потребує нової таблиці ролей |
| `src/runtime.s` | єдиний механізм | стає bootstrap-мінімумом під Pascal-шар |
| `docs/TARGET-ABI.md`, `target-abi-pin.lisp` | ABI v8 під Lisp+ASM | потребує ревізії під Pascal ABI/RTL |
| `tasks.lisp` | DAG під Lisp+ASM | переписується значна частина |

Це не «додати компілятор у CI». Це заміна несучої конструкції, і саме тому рішення належить власнику.

## 3. What blocks it today / Що блокує зараз

1. **ADR-004 (ACCEPTED)** прямо забороняє третю мову реалізації в production. ADR-006 не може «перекрити» його, поки не ратифікований — інакше два чинні ADR суперечать один одному.
2. **Роль FPC у екосистемі вже визначена інакше.** `wsm-lazarus` має PROPOSED-ADR, де FPC — **свідок** канону SENS (статистична компіляція, детермінована пам'ять, арена, trampoline), а не основа системи. «Свідок» і «основа» — різні ролі одного інструмента.
3. **Головний аргумент виміряний лише частково.** «FPC компілює за секунди → швидша ітерація архітектури» — єдиний аргумент, здатний переважити ADR-004. Hosted benchmark у цьому репозиторії вже вимірює FPC 3.2.2 на трьох малих контрольних workloads і 35 source-edit → build/link → test циклах (п'ять повторів на доступну compiler/profile-комбінацію); див. [звіт](research/TOOLCHAIN-ITERATION-BENCHMARK-2026-11-27.md). Це не є same-machine warm/cold N ≥ 20 виміром, реальним WSM-компонентом, incremental dependency build або заміром на i5-6400 / embedded UEFI. Тому перевага FPC для повної архітектурної ітерації **не доведена**. Невиміряне не подається як перевага.
4. **ADR-005 D3.** «Один довірений світ» дозволено *назвати*, але заборонено виводити з нього гарантії. Формулювання «когерентність замість ізоляції» як перевага — саме те, що D3 забороняє цитувати без свідка.

## 4. What would settle it / Що вирішить питання

Не думка, а вимір і вертикальний зріз:

| Крок | Що дає | Де |
| --- | --- | --- |
| W1. Замір циклу | час «правка → збірка → перевірка» для трьох конфігурацій: (a) поточна ASM+Lisp, (b) Pascal-зріз, (c) C-зріз | `wsm-lazarus/METHODOLOGY.md` |
| W2. Енергія ітерації | джоулі на цикл + час людини, окремо від джоулів на виконанні | лінія RAPL, там само |
| W3. Вертикальний зріз | один і той самий сценарій (наприклад, boot → REPL → одна алокація → один умовний вихід) на Pascal і на поточному ASM+Lisp, з однаковим транскриптом | цей репозиторій, новий `nucleus`-свідок |
| W4. Ціна межі | скільки C і скільки Pascal реально потрібно, щоб зріз W3 запрацював; чи лишається межа «політика/Lisp» | цей репозиторій |

Поки W1–W4 не виконані, теза лишається тезою. Це не бюрократія: три з чотирьох пунктів — це рівно те, що власник уже вимагав у `AGENTS.md` («evidence per claim»).

## 5. Options / Варіанти рішення власника

| Варіант | Що означає | Наслідки |
| --- | --- | --- |
| **A. Відхилити** | FPC лишається свідком у `wsm-lazarus`; ADR-004 чинний | нуль робіт тут; ADR-006 → REJECTED |
| **B. Відкласти до виміру** | ADR-006 лишається PROPOSED; спершу W1–W4 | роботи: W3/W4 у цьому репо, W1/W2 у `wsm-lazarus` |
| **C. Ратифікувати** | FPC стає основою; ADR-004 → SUPERSEDED | переписати `repo.lisp`, `check-no-rust`, `check-role-authority`, ABI-док і `tasks.lisp`; усі QEMU-свідки переїжджають під Pascal-шар |

Рекомендація агента (не рішення): **B**. Вона не витрачає нічого, крім одного зрізу, і дає власнику цифри замість переконань.

## 6. What is adopted regardless / Що приймається незалежно від рішення

> Рекомендація агентів до ратифікації збережена як походження. Чинне рішення — §0.

Процесна частина промпту не залежить від мови реалізації і вже внесена в `AGENTS.md`:

* Definition of Done (8 пунктів) — і **пункт 5 уже має зуби**: `scripts/check-docs-in-change.sh` валить збірку, якщо пуш змінює `src/` або `scripts/` без зміни документації; виняток — явний маркер `DOCS-NOT-REQUIRED: <причина>`;
* формат задачі (рівень / user journey / fail-safely / evidence-план / вплив / ADR);
* правило «evidence per claim»;
* тригери зупинки для fail-safely;
* «вертикальний зріз замість великої фічі» і «ескалюй, а не роби тимчасово».

Це саме те, що робить обидва варіанти (A і C) перевірюваними.

---

## 6.1. Definition of Done: стан кожного з восьми пунктів

Промпт вимагає виконати **все** вісім. Ось чесний стан, пункт за пунктом, і чим кожен примушується.

| # | Пункт DoD | Стан | Чим примушується |
| ---: | :--- | :--- | :--- |
| 1 | Визначено рівень (asm / Pascal / C / SENS / Lisp) | **примусове для нових задач** | `scripts/check-task-format.py`: нове завдання без `(level . …)` валить збірку |
| 2 | Описано user journey | **не примусове** | немає гейта; лишається вимогою до автора задачі |
| 3 | `fail safely` тригери й повідомлення | **примусове для нових задач** | `(fail-safely . (…))` обов'язкове; для MMIO діють 4 політики `mmio-*` |
| 4 | Evidence додано | **примусове** | 13 політик реєстру; кожна перевіряється проти дерева |
| 5 | Docs оновлено в тому ж коміті | **примусове з 2026-11-26** | `scripts/check-docs-in-change.sh`: код без документації валить збірку; виняток — явний маркер `DOCS-NOT-REQUIRED: <причина>` |
| 6 | Швидкість циклу не сповільнилася | **не примусове; частково виміряне** | є hosted контрольні workloads і source-edit/build/test цикл; same-machine warm/cold N ≥ 20 та реальний WSM-компонент ще не виміряні |
| 7 | ADR оновлено, якщо рішення архітектурне | **не примусове** | немає гейта; цей ADR — приклад, що це робиться вручну |
| 8 | Жодних «тимчасових» обходів | **частково** | `check-no-rust.sh`, `check-semantic-authority.sh` (заборона float-обходів), маркування LEGACY |

Підсумок: **3 із 8 примусові, 1 частково, 4 ні.**

Два зауваження, які варто тримати в голові:

- пункти 1 і 3 примусові **лише для нових задач** — 55 задач, написаних до правила, внесені в `task-format-disposition.lisp` як legacy. Список перевіряється в обидва боки: якщо legacy-задача отримує поля, вона мусить зі списку зникнути;
- пункт 6 вимагає виміру, якого в екосистемі ще немає. Тобто DoD вимагає того, що ми поки не вміємо довести — і це не привід вважати пункт виконаним.

## 7. Три конфлікти всередині самої пропозиції
*Three conflicts inside the proposal itself*

### 3.1. «Немає перемикання контексту» — але воно в черзі робіт

Пропозиція каже: немає «процесів», «системних викликів», «перемикання контексту» в розумінні Unix. Межа тут тонка й важлива:

- **перемикання домену захисту** — справді відсутнє, і ADR-005 D3 це фіксує («один довірений світ»);
- **перемикання стеків і задач** — не відсутнє: [#99](https://github.com/juv4uk/wsm-os-lisp/issues/99) `[M3-CONTEXT-SWITCH-1] Two independent stacks with timer-triggered bounded scheduler handoff` — це відкрита робота, а [#78](https://github.com/juv4uk/wsm-os-lisp/issues/78) уже має свідка таймерного субстрату.

Тобто формулювання «немає перемикання контексту» описує бажане, а не наявне. Для документа, який дають агенту перед роботою, це небезпечно: агент може вирішити, що планувальник не потрібен.

### 3.2. «Не вводити capabilities» — але capability уже в ABI

Пропозиція забороняє «приховані привілеї (capabilities, ring levels, magic режими)». У нашому ABI capability — не прихований привілей, а **явний, з nonce, і перевіряється гейтом**:

```text
| `capability` | `110` | opaque, nonce-bearing substrate capability descriptor |
Value wsm_pci_config_capability(RuntimeContext *);
Value wsm_mmio_capability(RuntimeContext *);
```

`scripts/check-semantic-authority.sh` вимагає наявності `wsm_pci_config_capability` і конкретного nonce `0x150434954346` у `src/runtime.s`. Тобто заборона слушна лише в читанні «**приховані** capabilities»; у читанні «жодних capabilities» вона забороняє те, що вже прийнято й доведено.

### 3.3. Ціна, названа самими супровідниками FPC

Найважливіше, і це не думка, а першоджерело. FPC wiki, сторінка *Minimal RTL*, у відповіді про спеціальний RTL для дуже малого embedded footprint каже: *«There is none — you will have to create your own»* і зазначає, що наявний RTL не орієнтований на сценарій, де важить overhead близько 50 KB.

Це слід читати вузько: йдеться про **готовий мінімальний RTL із дуже малим розміром**, а не про відсутність embedded-цілі або RTL у FPC. Upstream уже публікує x86_64-embedded compiler+RTL snapshot (див. наступний абзац). Тому коректний висновок не «написати весь RTL з нуля», а **визначити й утримувати мінімальний runtime-профіль**: використати придатні наявні units, окремо реалізувати/перевірити стартовий код, heap, обробку винятків, переривання та апаратні прив'язки. Обсяг власного коду й overhead треба виміряти на нашому образі; Ultibo — прецедент такої роботи, а не доказ, що весь RTL доведеться переписати.

Стан інструментарію на 2026-11-26 треба описувати точніше:

- **3.2.4 source release:** upstream має фінальний тег `release_3_2_4` на коміті `66940ee65006538dba16b4c584d3cfb1cc08985e` (Michael Van Canneyt); у ньому `PACKAGE_VERSION` змінено з `3.2.4-rc2` на `3.2.4`, а GitLab pipeline #3041687631 успішно пройшов `compilercycle` і `buildandtest`. SourceForge публікує `src324.zip` і README Version 3.2.4. Водночас офіційна Download-сторінка готових пакетів іще називає 3.2.2 останнім binary release. Отже, 3.2.4 не є «лише RC2», але доступність готових бінарних пакетів для кожної платформи треба перевіряти окремо.
- **Reproducibility baseline:** 3.2.2 залишається базою наявних замірів, а не найновішим source release. Перехід benchmark baseline на 3.2.4 потребує окремого pinned source build і повторення всіх еквівалентних тестів.
- **x86_64-embedded існує як реальний upstream snapshot:** 26.11.2026 о 13:56 опубліковано FPC 3.3.1 snapshot, зібраний командою `make singlezipinstall OS_TARGET=embedded CPU_TARGET=x86_64`. Його README фіксує source commit `e3155f6eccd98f003c33a620996786e83ac79cd1`. Тому відсутність каталогу `rtl/embedded/x86_64` сама по собі **не доводить відсутності RTL для цієї цілі**.
- `rtl/embedded/Makefile.fpc` задає `PROCINC=$(RTL)/$(CPU_TARGET)`: target-specific процесорні include-файли беруться з `rtl/x86_64`, а не обов'язково з підкаталогу `rtl/embedded`. Це узгоджується з опублікованою x86_64-embedded збіркою.
- **Межа доказу:** наявність compiler+RTL snapshot доводить, що upstream збирає цю ціль. Вона ще не доводить сумісність із нашим UEFI handoff, target ABI, таблицями переривань, MMIO, драйверами або вимогами до розміру/старту ядра. Для цього потрібен окремий мінімальний cross-build і запуск власного образу; до такого свідка FPC-підтримка нашого target лишається *неперевіреною*, а не «відсутньою».

Першоджерела: [FPC 3.2.4 RC2 announcement (07.09.2026)](https://www.mail-archive.com/fpc-pascal%40lists.freepascal.org/msg58288.html); [official download page](https://www.freepascal.org/download.html); [daily x86_64-embedded snapshot](https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-embedded/); [snapshot build README (26.11.2026)](https://downloads.freepascal.org/fpc/snapshot/trunk/x86_64-embedded/README-fpc-3.3.1.x86_64-embedded.built.on.x86_64-linux); [embedded RTL Makefile](https://gitlab.com/freepascal.org/fpc/source/-/blob/main/rtl/embedded/Makefile.fpc); [Minimal RTL notes](https://wiki.freepascal.org/Minimal_RTL).

---

---

## 8. Статус кожного пункту пропозиції — чекліст для агента

> Після ратифікації (§0) рядки зі статусом **КОНФЛІКТ** перейшли в **ЧИННЕ**:
> хост-мова Pascal, рівень 2 на Pascal, C через FFI в межах `third_party/`.
> Рядки **НЕВИМІРЯНЕ** лишаються невиміряними і відстежуються задачами §9.

Цей текст надіслано повторно, тому найкорисніше — перетворити його на таблицю, яку агент може застосувати **сьогодні**, не чекаючи рішення. Чотири статуси:

- **ЧИННЕ** — уже є правилом у цьому репозиторії, нічого не треба;
- **ПРИЙНЯТИ** — не суперечить нічому, можна брати без підпису;
- **КОНФЛІКТ** — суперечить ADR-004 або ADR-005, потребує рішення власника;
- **НЕВИМІРЯНЕ** — твердження, для якого в екосистемі ще немає числа.

| Пункт пропозиції | Статус | Підстава |
| :--- | :--- | :--- |
| Уся система в одному Lisp-образі, програми — частина ОС | **ЧИННЕ** | `docs/VISION.md`; ADR-005 D3 (один довірений світ) |
| Один адресний простір, прямі виклики без IPC | **ЧИННЕ** | ADR-005 D1/D3; `wsm_*` — виклики функцій, не syscall |
| Інтерактивність як властивість, а не фіча | **ПРИЙНЯТИ** | узгоджується з `VISION.md`; не потребує зміни ADR |
| Правила безпеки описані явно, не заховані в привілегіях | **ЧИННЕ** | ADR-005 D2 + `policy-enforcement.lisp` (13 записів; узгодженість перевіряє `contracts` CI) |
| **Хост-мова — Free Pascal** | **КОНФЛІКТ** | ADR-004: Lisp + x86-64 асемблер, `RUST = 0`, нуль C |
| Рівень 2 (ядро, драйвери, GC, image loader) — Pascal | **КОНФЛІКТ** | те саме: це і є production-межа ADR-004 |
| Рівень 3 (C через FFI: SQLite, OpenSSL, libcurl, SDL) | **КОНФЛІКТ** | «нуль C у production» за ADR-004; межу FFI можна змінювати лише окремим рішенням власника |
| Рівень 4 (політики) — SENS | **ЧИННЕ** | семантична влада SENS, Contract 12.0 |
| Рівень 5 (REPL, редактор, WM) — Lisp | **ЧИННЕ** | ADR-004 §2.1 |
| «Немає перемикання контексту» | **КОНФЛІКТ (частковий)** | домену захисту — немає (D3); стеків і задач — [#99](https://github.com/juv4uk/wsm-os-lisp/issues/99) відкрито, [#78](https://github.com/juv4uk/wsm-os-lisp/issues/78) має свідка |
| «Не вводити capabilities» | **ЧИННЕ як «не приховані»** | `wsm_pci_config_capability` + nonce `0x150434954346` уже примусові |
| Кожен компонент досліджуваний у рантаймі | **ПРИЙНЯТИ** | мета, не гейт; узгоджується з VISION |
| Швидка компіляція = стратегічна перевага | **НЕВИМІРЯНЕ** | `wsm-lazarus/docs/chas-iteratsii.uk.md`: протокол є, замірів нуль |
| Evidence per claim | **ЧИННЕ** | реєстр політик; кожне «працює» мусить мати свідка |
| `fail safely` з тригерами зупинки | **ЧИННЕ для MMIO, ПРИЙНЯТИ загалом** | 4 політики `mmio-*`; загальний обов'язок ще не гейт |
| Не форкати FPC/SBCL, патчі — вгору | **ПРИЙНЯТИ** | не суперечить нічому |
| Не цитувати зовнішні огляди як ревʼю | **ЧИННЕ** | цей ADR і є прикладом: текст перевірено й перетворено на пропозицію |
| Не ігнорувати швидкість компіляції | **НЕВИМІРЯНЕ** | те саме: немає числа, отже немає регресії, яку можна виявити |
| DoD з восьми пунктів | **ПРИЙНЯТИ як чекліст** | 2 із 8 примусові, 2 частково, 4 поки не мають гейта (ADR-006 §6.1) |
| Формат задачі (рівень, journey, тригери, evidence, ADR) | **ПРИЙНЯТИ** | корисно; місце — у шаблоні задач, не в ADR |
| «Обирати найвищий рівень, який зберігає продуктивність» | **КОНФЛІКТ** | правило вимагає виміру продуктивності, якого немає; у нашому стані діє ADR-004 |

Підсумок: із 21 пункту **8 чинні**, **5 можна прийняти без підпису**, **5 у конфлікті з ADR-004/ADR-005** (мовні межі та твердження про відсутність перемикання контексту), **2 невиміряні**, **1 частковий**.

Практичний висновок для агента: пункти зі статусом ЧИННЕ і ПРИЙНЯТИ можна застосовувати негайно. Пункти КОНФЛІКТ не застосовуються, доки власник не підпише ADR-006 — і саме тому цей текст не можна давати агенту як інструкцію без цієї таблиці.

---

## 9. Migration plan and first evidence / План переходу і перше свідчення

| Фаза | Задача | Acceptance evidence |
| --- | --- | --- |
| P0 | `WSM-OS-FPC-TOOLCHAIN-PROBE` / [#113](https://github.com/juv4uk/wsm-os-lisp/issues/113) | Pin SHA-256 саме `x86_64-embedded` snapshot; compile object саме для `OS_TARGET=embedded`; exports, undefined symbols, startup/runtime surface, linker map і bounded QEMU witness. `-Tlinux` лишається окремим control |
| P1 | `WSM-OS-FPC-KERNEL-SKELETON` | Після P0: Pascal entry отримує/перевіряє визначений UEFI handoff, відхиляє missing/malformed handoff named ABI condition і виводить незмінний BOOT transcript |
| P2 | `WSM-OS-FPC-PARITY-VERTICAL-W3` | той самий сценарій на Pascal і на ASM+Lisp, порівняння транскриптів |
| P3 | `WSM-OS-FPC-MECHANISM-MIGRATION` | алокатори, арени й корені GC у Pascal за тим самим ABI |
| P4 | `WSM-OS-ASM-RETIREMENT` | `src/runtime.s` скорочується до рівня 1 |

**P0 має лише частковий контрольний результат 2026-11-26** (`docs/research/FPC-TOOLCHAIN-PROBE-2026-11-26.md`):
FPC 3.2.2 з `-Tlinux` компілює ELF object і експортує `wsm_probe_entry`, але саме цей Linux-target object не лінкується з `src/linker.ld` без п'яти Linux RTL hooks; порожня Linux-target програма має близько 190 КБ. Це не є тестом `OS_TARGET=embedded` і не доводить, що embedded-ціль потребує повного власного RTL.

Upstream опублікував FPC 3.3.1 `x86_64-embedded` snapshot, зібраний з `OS_TARGET=embedded CPU_TARGET=x86_64` (source commit `e3155f6eccd98f003c33a620996786e83ac79cd1`). Його сумісність із нашим UEFI handoff, ABI та linker script ще не перевірена; це окремий P0 доказ у [#113](https://github.com/juv4uk/wsm-os-lisp/issues/113). **P0 лишається незавершеним для production-цілі.** До завершення #113 не робити висновку про необхідність переписати весь RTL; визначити лише конкретні відсутні механізми.

**P1 має лише частковий прототип, а не завершений acceptance** (`docs/FPC-KERNEL-SKELETON.md`, commit `e9737fd`, уточнений 2026-11-26). `src/pascal_probe.pas` компілюється FPC 3.2.2 з `-Tlinux`, експортує `wsm_entry(ctx)`, викликає асемблерний `wsm_cons` і повертає tagged cons у тому самому UEFI/QEMU-образі. Гейт перевіряє порожній `nm -u` фінального образу й звіряє QEMU-рядки з committed transcript.

Це не закриває P1: використано Linux-target, а не pinned `x86_64-embedded`; ASM `_start` сам обробляє BootInfo і передає Pascal лише `RuntimeContext*`; missing/malformed handoff не має Pascal-side негативних свідків. `src/rtl_min.s` додає п'ять no-op **link satisfiers**, а не реалізує п'ять RTL-сервісів. У цьому вузькому fixture вони не є частиною виконуваного шляху, бо ASM entry напряму викликає `wsm_entry`, а не FPC program-main/init/finalize lifecycle. Цей прототип доводить тільки обмежений Linux-target ABI/QEMU slice.

**P0 залишається відкритим** до checksum і реального `OS_TARGET=embedded` compile/link evidence за #113. P1 залежить від P0 і лишається відкритим, поки Pascal не пройде визначену handoff-межу та negative witnesses. Доки P2 не зелений, `src/runtime.s` лишається чинним механізмом, і твердження «машина вже на Pascal» не є істинним.

**P1-межа handoff закрита 2026-11-27** (`docs/PASCAL-HANDOFF-BOUNDARY.md`):
Pascal сам читає `BootInfo`, сам вирішує про придатність і відмовляє названою
умовою у трьох випадках (немає покажчика, невідомий `Optional` тег, `Some` зі
нулем), а четверта перевірка ловить розбіжність між Pascal і асемблером у
читанні тих самих байтів. 4/4 клітинки в QEMU. P1 у `tasks.lisp` лишається
відкритим лише через embedded-ціль (P0 / #113).

**P2 частково виміряно 2026-11-26** (`docs/FPC-PARITY-P2.md`, гейт `scripts/check-fpc-parity.sh`):
матриця 2×2 — значення й названа відмова на ASM та Pascal. Кожна клітинка
звіряється з піненим transcript; скрипт додатково порівнює фінальний рядок між
субстратами (`value=(sym1 . sym2)`; `kind=OOM source=0 value=0`). Поточний value-pin
має той самий blob SHA, що й ASM baseline, але гейт поки не перевіряє, що ці
два файли надалі залишаються ідентичними. Цикл розділено
на фази: компіляція asm 102 мс проти Pascal 277 мс, збірка образу ~3.0 с і
завантаження в QEMU ~12.4 с однакові для обох, тож **мова важить близько 1%**
циклу ~15.6 с. Це вимір **проти** аргументу швидкості ітерації: вузьке місце —
verify, не компілятор.

Той самий scope-застереження, що й у P1: обидві клітинки — Linux-target
`-Tlinux`, не pinned `x86_64-embedded`, і handoff-межа все ще належить ASM.
Тому P2 лишається **відкритим**: вимір зроблено, паритет у межах прототипу
доведено, acceptance — ні.

**Відкат**: `git revert` цього ADR, повернення ADR-004 у `ACCEPTED` і
`check-no-rust.sh` до заборони Pascal.

## Українською: одне речення

Власник двічі видав директиву, що хост-мовою стає Free Pascal; ADR фіксує це
рішення, його ціну (власний RTL — виміряно: п'ять RTL-хуків і ~190 КБ на
порожній програмі, третій компілятор у ланцюзі довіри, окрема межа FFI для C) і
поетапний перехід із evidence на кожній фазі — і не вдає, що виміри, яких
рішення не має, вже зроблені.


---

## Evidence update — 2026-11-27 (not a language-policy decision)

The pinned FPC 3.3.1 `x86_64-embedded` snapshot now has a bounded UNIT-path witness:
- archive SHA-256 `a3e9e0a01c06b28acee6aca51c9d7a2980d965ac5180e8f53700fd2e000182a7`, source commit `2e77266e1eafbc802fcb93f59eab356eb588263d`, compiler `3.3.1-22061-g2e77266e1e`;
- Pascal unit compiled to ELF64, linked through the existing linker, and booted in OVMF/QEMU without no-op RTL stubs;
- runtime Microsoft x64 ABI function-pointer and Pascal callback assertions passed, including register arguments, shadow space, stack alignment, and nonvolatile registers;
- the WSM-OS serial transcript matches the committed ASM baseline.

The PROGRAM lifecycle was separately classified: the minimal program object requires five startup/init/finalization/threadvar hooks (plus its external `wsm_cons`); a threadvar + class-exception program emits 30 undefined symbols, including exception, threadvar relocation, Object/VMT and System support. The kernel-oriented UNIT path avoids program startup; unused procedural RTTI is removed only by the explicit test-profile section-GC link. No empty RTL stubs are accepted.

Evidence: [research report](research/FPC-EMBEDDED-PROBE-2026-11-27.md), [CI run #46071610953](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46071610953), [artifact 15232149812](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46071610953/artifacts/15232149812).

This closes the toolchain-feasibility question for a narrow embedded Pascal UNIT, not the production architecture decision. The test does not validate BootInfo in Pascal or call a real UEFI Boot Services entry. P1 handoff and P2 parity remain separate gates; `src/runtime.s` and `src/entry.s` remain unchanged. This addendum does not ratify ADR-006 or authorize production Pascal migration.


## Evidence update — P1 embedded Pascal BootInfo handoff (2026-11-27)

The pinned FPC 3.3.1 `x86_64-embedded` UNIT path now reads the BootInfo Optional field itself and compares it with the independent Assembly value. [GitHub Actions run #46072798082](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46072798082) passed all four OVMF/QEMU cells; [artifact 15233506926](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46072798082/artifacts/15233506926) preserves object symbols, final kernel undefined-symbol checks, images and serial logs.

Observed results:
- valid: canonical `(sym1 . sym2)` result;
- missing BootInfo: ABI condition source `1212239361`;
- invalid Optional tag: ABI condition source `1212239362`, value `2`;
- Some with zero offset: ABI condition source `1212239363`.

The Pascal unit reads tag at `BootInfo+0x58`, the u64 at `+0x60`, and compares it with Assembly's `wsm_target_phys_mem_offset`. The final kernel has no undefined symbols. No no-op RTL stubs are linked.

This closes the bounded P1 handoff witness, not the full boot contract: Assembly still owns BootInfo discovery and physical translation; the Pascal unit uses the Assembly-owned `saved_boot_info` pointer. Arbitrary malformed headers/versions and broader corruption are not yet covered. P2 parity and production migration remain separate gates.


## Evidence update — embedded W3 value/OOM parity smoke run (2026-11-27)

The first pinned FPC 3.3.1 `x86_64-embedded` W3 run passed: [GitHub Actions #46073255854](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46073255854), [artifact 15234370801](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46073255854/artifacts/15234370801).

Four cells passed:
- Assembly value;
- Assembly named OOM;
- Pascal UNIT value;
- Pascal UNIT named OOM.

The gate asserts byte-identical canonical value pins before building, compares each complete QEMU transcript with its pin, compares all `WSM-OS` lines between substrates, and verifies the final Pascal kernel has no undefined symbols. Both Pascal units import only Assembly `wsm_cons`; no FPC PROGRAM startup or `rtl_min.s` stubs are linked.

One-repeat hosted TCG datapoint: compile asm 14 ms / Pascal 33 ms; image build 1241 ms / 1119 ms; QEMU+verify 2622 ms / 2626 ms. This is a smoke datapoint, not a statistically meaningful benchmark or the owner's i5-6400 measurement. The workflow has been raised to three repeats; physical-host cycle, human-time and RAPL measurements remain open. The W3 result proves only the tiny value/OOM vertical, not a full SENS runtime or production parity. Production Assembly ownership remains unchanged.


## Evidence update — three-repeat embedded W3 parity (2026-11-27)

The pinned embedded W3 parity workflow passed three repeats: [run #46073748394](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46073748394), [artifact 15233832422](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46073748394/artifacts/15233832422).

All 12 cells passed (ASM/Pascal × value/named OOM × 3 repeats). The gate asserts canonical value-pin byte identity, full transcript matches, ASM/Pascal `WSM-OS` line equality, and an empty final Pascal kernel undefined-symbol table. The two Pascal UNIT objects import only Assembly `wsm_cons`; no PROGRAM startup hooks or no-op RTL stubs are linked.

Three-repeat medians on the GitHub-hosted TCG/OVMF runner:
- compile: ASM 13 ms, Pascal 29 ms;
- image build: ASM 1143 ms, Pascal 1148 ms;
- QEMU boot + transcript verification: ASM 2213 ms, Pascal 2243 ms.

For this tiny vertical, Pascal's compile time is about 16 ms higher, while image-build and boot/verification times are effectively within the observed run-to-run noise. This does not establish general Pascal performance or driver superiority. The owner’s physical i5-6400 cycle, GPU workloads, RAPL energy and human edit time remain unmeasured; broader runtime parity and production migration remain separate gates.


## Evidence update — embedded W3 three-repeat host-profile run (2026-11-27)

The latest embedded W3 run passed three repeats: [run #46074055427](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46074055427), [artifact 15233758284](https://github.com/juv4uk/wsm-os-lisp/actions/runs/46074055427/artifacts/15233758284). All 12 ASM/Pascal value/named-OOM cells passed; canonical value pins were byte-identical, complete transcripts matched, and final Pascal kernels had empty undefined-symbol tables.

Three-repeat medians: compile ASM 13 ms / Pascal 31 ms; image build 1173 / 1197 ms; QEMU+verification 1978 / 2018 ms. The host profile identifies GitHub's runner as AMD EPYC 9V74 (4 vCPU), Ubuntu 26.04.1, 15 GiB RAM, QEMU 10.2.1. These measurements are not from the owner's i5-6400.

The W3 parity gate for this narrow vertical is green. Broader runtime parity, physical-host cycle timing, RAPL energy and human edit time remain unmeasured; this evidence does not authorize production migration.
