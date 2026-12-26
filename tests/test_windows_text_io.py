#!/usr/bin/env python3
# windows-compat: ignore-file
"""Проба-свідок: текст читають і пишуть в UTF-8, а тимчасові файли — не в /tmp.

На Windows:
* `Path.read_text()` / `write_text()` / `open()` без `encoding=` беруть кодову
  сторінку системи (cp1251). Український текст у такому файлі або валить
  запис (`UnicodeEncodeError`), або тихо лягає не в UTF-8, і договір про
  вміст файлу ламається.
* Сталого `/tmp` немає — є `tempfile.gettempdir()`.

Проба читає не рядки, а дерево розбору (ast), тож бачить і виклик, розбитий
на кілька рядків, і не ловиться на слові «encoding» у сусідньому рядку.
"""

import ast
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PYTHON_DIRS = (
    ROOT / "scripts",
    ROOT / "NVDRIVER_REFERENCE",
    ROOT / "benchmarks" / "multilang" / "zlib",
)
PYTHON_FILES = sorted(
    path
    for directory in PYTHON_DIRS
    if directory.is_dir()
    for path in directory.glob("*.py")
)


def _is_binary_open(node: ast.Call, mode_position: int) -> bool:
    mode = None
    if len(node.args) > mode_position and isinstance(node.args[mode_position], ast.Constant):
        mode = node.args[mode_position].value
    for keyword in node.keywords:
        if keyword.arg == "mode" and isinstance(keyword.value, ast.Constant):
            mode = keyword.value.value
    return isinstance(mode, str) and "b" in mode


def text_calls_without_encoding(path: Path) -> list[str]:
    tree = ast.parse(path.read_text(encoding="utf-8"))
    found = []
    for node in ast.walk(tree):
        if not isinstance(node, ast.Call):
            continue
        has_encoding = any(k.arg == "encoding" for k in node.keywords)
        function = node.func

        if isinstance(function, ast.Attribute) and function.attr in ("read_text", "write_text"):
            if not has_encoding:
                found.append(f"{path.relative_to(ROOT).as_posix()}:{node.lineno} {function.attr}")
        elif isinstance(function, ast.Attribute) and function.attr == "open":
            if not has_encoding and not _is_binary_open(node, 0):
                found.append(f"{path.relative_to(ROOT).as_posix()}:{node.lineno} Path.open")
        elif isinstance(function, ast.Name) and function.id == "open":
            if not has_encoding and not _is_binary_open(node, 1):
                found.append(f"{path.relative_to(ROOT).as_posix()}:{node.lineno} open")
    return found


class WindowsTextIOTests(unittest.TestCase):
    def test_every_scanned_text_read_and_write_names_its_encoding(self):
        offenders = []
        for path in PYTHON_FILES:
            offenders.extend(text_calls_without_encoding(path))
        self.assertEqual([], offenders, "додай encoding=\"utf-8\": на Windows типово cp1251")

    def test_no_scanned_script_hardcodes_the_slash_tmp_directory(self):
        offenders = []
        for path in PYTHON_FILES:
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if '"/tmp/' in line or "'/tmp/" in line:
                    offenders.append(f"{path.name}:{number}")
        self.assertEqual([], offenders, "бери теку з tempfile.gettempdir()")


if __name__ == "__main__":
    unittest.main()
