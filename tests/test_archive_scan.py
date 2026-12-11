#!/usr/bin/env python3
"""Regression tests for archive-scanner marker classification."""
from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "scan_archive", ROOT / "scripts" / "scan-archive.py"
)
assert SPEC is not None and SPEC.loader is not None
scanner = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(scanner)


class ArchiveMarkerTests(unittest.TestCase):
    def markers(self, path: str, source: str):
        return [
            (item["line"], item["marker"])
            for item in scanner.scan_markers(path, source)
        ]

    def test_line_comment_markers(self):
        self.assertEqual(
            self.markers(
                "scripts/example.py",
                "# TODO: add a bounded fixture\n"
                "value = 1  # FIXME check this value\n"
                "# HACK temporary workaround\n",
            ),
            [(1, "TODO"), (2, "FIXME"), (3, "HACK")],
        )

    def test_c_style_block_comments(self):
        self.assertEqual(
            self.markers(
                "src/example.c",
                "/*\n * TODO: add bounds validation\n */\n"
                "/* ordinary comment mentions FIXME but is explanatory */\n",
            ),
            [(2, "TODO")],
        )

    def test_pascal_and_lisp_block_comments(self):
        self.assertEqual(
            self.markers(
                "src/example.pas",
                "{ FIXME: reject a malformed handoff }\n"
                "(* ordinary comment mentions TODO in prose *)\n",
            ),
            [(1, "FIXME")],
        )
        self.assertEqual(
            self.markers(
                "src/example.lisp",
                "; XXX: remove the temporary adapter\n"
                "; this paragraph mentions TODO but is not a marker\n",
            ),
            [(1, "XXX")],
        )

    def test_markdown_comment_and_standalone_labels(self):
        self.assertEqual(
            self.markers(
                "docs/example.md",
                "<!--\nTODO: document this contract\n-->\n"
                "## FIXME: validate the example\n"
                "- HACK: remove this workaround\n",
            ),
            [(2, "TODO"), (4, "FIXME"), (5, "HACK")],
        )

    def test_plain_prose_and_inline_mentions_are_ignored(self):
        self.assertEqual(
            self.markers(
                "docs/example.md",
                "The TODO markers are described in this section.\n"
                "A sentence mentions TODO: as an example, not a task.\n",
            ),
            [],
        )
        self.assertEqual(
            self.markers(
                "src/example.py",
                "# The TODO term is discussed here, not used as a marker.\n",
            ),
            [],
        )

    def test_quoted_strings_are_not_comments(self):
        self.assertEqual(
            self.markers(
                "src/example.py",
                'message = "# TODO: this is string data"\n'
                'other = "TODO: still string data"\n',
            ),
            [],
        )

    def test_scanner_does_not_report_its_own_source(self):
        self.assertEqual(
            self.markers(
                "scripts/scan-archive.py",
                "# TODO: this self-reference must be ignored\n",
            ),
            [],
        )


if __name__ == "__main__":
    unittest.main()
