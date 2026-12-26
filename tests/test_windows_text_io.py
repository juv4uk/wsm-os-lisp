#!/usr/bin/env python3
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
SCRIPTS = sorted((ROOT / "scripts").glob("*.py"))


def text_calls_without_encoding(path: Path) -> list[str]:
    tree = ast.parse(path.read_text(encoding="utf-8"))
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Call):
            if isinstance(node.func, ast.Attribute) and node.func.attr in ("read_text", "write_text"):
                if not any(k.arg == "encoding" for k in node.keywords):
                    found.append(f"{path.name}:{node.lineno} {node.func.attr}")
            elif isinstance(node.func, ast.Name) and node.func.id == "open":
                if any(k.arg == "encoding" for k in node.keywords):
                    continue
                mode = None
                if len(node.args) > 1 and isinstance(node.args[1], ast.Constant):
                    mode = node.args[1].value
                for keyword in node.keywords:
                    if keyword.arg == "mode" and isinstance(keyword.value, ast.Constant):
                        mode = keyword.value.value
                if mode and "b" in mode:
                    continue
                found.append(f"{path.name}:{node.lineno} open")
    return found


class WindowsTextIOTests(unittest.TestCase):
    def test_every_text_read_and_write_names_its_encoding(self):
        offenders = []
        for path in SCRIPTS:
            offenders.extend(text_calls_without_encoding(path))
        self.assertEqual([], offenders, "додай encoding=\"utf-8\": на Windows типово cp1251")

    def test_no_script_hardcodes_the_slash_tmp_directory(self):
        offenders = []
        for path in SCRIPTS:
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                if '"/tmp/' in line or "'/tmp/" in line:
                    offenders.append(f"{path.name}:{number}")
        self.assertEqual([], offenders, "бери теку з tempfile.gettempdir()")


if __name__ == "__main__":
    unittest.main()
