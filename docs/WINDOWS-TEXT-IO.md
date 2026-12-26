# Текст у UTF-8 і тимчасові файли: правило для сценаріїв

<!-- SPDX-License-Identifier: LicenseRef-VOLNOSTI -->

Власник працює на Windows. Там усе, що читає або пише текст без явного
кодування, бере кодову сторінку системи — cp1251. Український текст у
такому файлі або валить запис (`UnicodeEncodeError`), або тихо лягає не в
UTF-8, і договір про вміст файлу ламається.

## Правило

1. Кожен `Path.read_text()`, `Path.write_text()` і `open()` для тексту
   називає кодування: `encoding="utf-8"`. Двійковий режим (`"rb"`, `"wb"`,
   `read_bytes`, `write_bytes`) кодування не потребує.
2. Тимчасовий файл беруть із `tempfile.gettempdir()` (або
   `tempfile.TemporaryDirectory`), а не зі сталої теки `/tmp`: на Windows її
   немає.
3. Копіювання файлу — `shutil.copyfile`, а не виклик `cp`.

## Чому це перевіряється

`tests/test_windows_text_io.py` читає не рядки, а дерево розбору (`ast`). Вона
перевіряє Python-файли у `scripts/`, `NVDRIVER_REFERENCE/` і
`benchmarks/multilang/zlib/`, зокрема вбудований `open()` та `Path.open()`.
Так проба бачить виклик, розбитий на кілька рядків, і не ловиться на слові
`encoding` у сусідньому рядку. Вона червоніє, щойно в цих теках з'явиться
текстовий виклик без кодування або стала тека `/tmp`. Крок стоїть у
`ci.yml`, який біжить на кожен push.

Що саме було виправлено цим правилом: `scripts/pack-cml-gc-root-wire.py`
(рядки 23, 111, 204, 248 — там-таки `json.dumps` із `ensure_ascii=False`),
`scripts/research-gc-root-pc-binding.py:119` і `scripts/test-repl-serial.py`
(стала `/tmp/wsm-test-ovmf-vars.fd` та виклик `cp`).


Додатково виправлено шість пропущених викликів: запис JSON у
`NVDRIVER_REFERENCE/full-corpus-validation.py`, чотири читання/записи
у `NVDRIVER_REFERENCE/test_full_pipeline.py` та читання `/proc/cpuinfo`
у `benchmarks/multilang/zlib/benchmark.py`.