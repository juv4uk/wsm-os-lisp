# Definition capsule v1

`artifacts/definition-capsule.json` is inspectable metadata for the first
compiled WSM definition. It identifies evidence; it is not a loader, world
image, or authorization for hot replacement.

## Stable identity

`definition_id` is `sha256:` plus the SHA-256 of compact JSON containing, in
serde_json's deterministic key order:

```text
schema + schema_version
source semantic SHA-256
entry symbol
target ABI schema + version
my-lisp contract + revision
CML supported contract + revision
```

The definition ID deliberately excludes machine-code bytes. Recompiling the
same admitted definition for the same semantic contracts preserves identity;
assembly and object digests still detect implementation drift.

## Digest boundary

All capsule and manifest digests are SHA-256. Source has two distinct digests:

- `file_digest` covers the committed `fixture.wsm` bytes, including its final
  newline;
- `semantic_digest` covers the exact source admitted by CML, without that
  repository formatting newline.

Code ranges are object-relative `.text` offsets, not runtime addresses. The
literal and symbol-table digests cover compact JSON encodings of their
committed entries.

## Verification

The active `scripts/check-definition-capsule.sh` is a **historical-fixture
integrity check**, not a current CML rebuild. The committed M4 fixture predates
Contract 12.0, and the current CML pin deliberately rejects its historical
flat-SID call. The script therefore does not regenerate this fixture.

It verifies:

1. the current CML pin and the historical fixture CML pin are distinct, and
   the fixture lock explicitly labels the fixture `historical-pre-contract-12`;
2. the fixture source, assembly and object SHA-256 values match the historical
   manifest;
3. the capsule's source, assembly, object and target-ABI digests/paths match
   that manifest;
4. the old object exports only `wsm_entry` and imports only `wsm_cons`.

A passing result proves exact provenance and byte integrity of the **committed
historical fixture**. It does not prove that current CML can reproduce it, that
the fixture is a Contract 12.0 artifact, or that a deliberately mutated capsule
is rejected by a negative test. The current CML/Contract 12 target path has
separate bounded CI witnesses; the new canonical source-to-object artifact and
its provenance manifest remain an upstream CML handoff requirement (#667).

The hosted harness copies the committed assembly while the kernel links the
committed object. Their hashes are checked against the same historical
manifest; this is not a clean rebuild or an independently regenerated bundle.

---

# Капсула визначення версія 1 (Ukrainian)

`artifacts/definition-capsule.json` — це доступні для інспектування метадані
для першого скомпільованого WSM-визначення. Він ідентифікує докази (evidence); 
це не є завантажувачем, образом світу чи дозволом на гарячу заміну 
(hot replacement).

## Стабільна ідентичність

`definition_id` складається з префікса `sha256:` та SHA-256 хеша від
компактного JSON, який містить, у детермінованому порядку ключів `serde_json`:

```text
schema + schema_version
семантичний SHA-256 вихідного коду (source semantic SHA-256)
символ точки входу (entry symbol)
схема цільового ABI + версія
контракт my-lisp + ревізія
підтримуваний контракт CML + ревізія
```

Ідентифікатор визначення навмисно виключає байти машинного коду. 
Перекомпіляція того самого схваленого (admitted) визначення під ті самі
семантичні контракти зберігає його ідентичність; дайджести (digests)
асемблерного та об'єктного файлів усе одно дозволяють виявляти зміни в
реалізації (implementation drift).

## Межі дайджестів

Усі дайджести в капсулі та маніфесті використовують алгоритм SHA-256. Вихідний 
код має два різні дайджести:

- `file_digest` охоплює байти закоміченого файлу `fixture.wsm`, включно з
  його останнім символом нового рядка;
- `semantic_digest` охоплює точний вихідний код, прийнятий `cml`, без цього 
  репозиторного символу нового рядка.

Діапазони коду — це зміщення секції `.text` відносно початку об'єктного
файлу, а не адреси під час виконання. Дайджести літералів та таблиці символів 
охоплюють компактні JSON-кодування їхніх закомічених записів.

## Верифікація

Активний `scripts/check-definition-capsule.sh` є **перевіркою цілісності
історичного fixture**, а не повторною компіляцією поточним CML. Закомічений
M4 fixture передує Contract 12.0, а поточний CML pin навмисно відхиляє його
історичний flat-SID виклик. Тому скрипт не регенерує цей fixture.

Він перевіряє:

1. поточний CML pin відрізняється від історичного fixture pin, а lock явно
   позначає fixture як `historical-pre-contract-12`;
2. SHA-256 source, assembly та object збігаються з історичним manifest;
3. шляхи й дайджести source, assembly, object та target ABI в capsule
   збігаються з manifest;
4. старий object експортує лише `wsm_entry` та імпортує лише `wsm_cons`.

Успішний результат доводить точне походження й байтову цілісність
**закоміченого історичного fixture**. Він не доводить, що поточний CML може
його відтворити, що fixture є артефактом Contract 12.0 або що негативний тест
відхиляє навмисно змінену capsule. Для поточного CML/Contract 12 існують окремі
обмежені CI-свідки; новий канонічний source-to-object artifact і його manifest
залишаються handoff-вимогою до CML (#667).

Hosted harness копіює закомічений assembly, а kernel лінкує закомічений
object. Їхні хеші звіряються зі спільним історичним manifest; це не чиста
повторна збірка й не незалежно регенерований bundle.
