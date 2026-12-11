#!/usr/bin/env python3
"""Regression tests for explicit archive marker recognition."""
from __future__ import annotations

import importlib.util
import unittest
from pathlib import Path

SCANNER = Path(__file__).with_name("scan-archive.py")
SPEC = importlib.util.spec_from_file_location("scan_archive", SCANNER)
assert SPEC is not None and SPEC.loader is not None
scan_archive = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(scan_archive)


def markers(path: str, source: str) -> list[str]:
    return [item["marker"] for item in scan_archive.scan_markers(path, source)]


class MarkerRecognitionTests(unittest.TestCase):
    def test_python_comment_and_inline_comment(self):
        source = 'value = 1  # TODO: validate the boundary\n# FIXME repair this\n'
        self.assertEqual(markers("src/probe.py", source), ["TODO", "FIXME"])

    def test_markers_inside_quoted_strings_are_ignored(self):
        source = 'message = "# TODO: not a comment"\n'
        self.assertEqual(markers("src/probe.py", source), [])

    def test_multiline_python_string_does_not_leak_comment_state(self):
        source = 'message = """\n# TODO: string content only\n"""\n# TODO: real comment\n'
        self.assertEqual(markers("src/probe.py", source), ["TODO"])

    def test_comment_prose_that_mentions_marker_is_ignored(self):
        source = "# This note mentions TODO markers as a topic.\n"
        self.assertEqual(markers("src/probe.py", source), [])

    def test_c_block_comment_and_string_literal(self):
        source = 'const char *s = "/* TODO: string */"; /* FIXME: block work */\n'
        self.assertEqual(markers("src/probe.c", source), ["FIXME"])

    def test_multiline_c_comment_with_documentation_prefix(self):
        source = "/*\n * HACK: replace the temporary path\n */\n"
        self.assertEqual(markers("src/probe.c", source), ["HACK"])

    def test_pascal_line_and_block_comments(self):
        source = "// FIXME: bound the read\nbegin { TODO: validate input } end;\n"
        self.assertEqual(markers("src/probe.pas", source), ["FIXME", "TODO"])

    def test_lisp_comment_marker(self):
        self.assertEqual(markers("src/probe.lisp", "; HACK: implement reader\n"), ["HACK"])

    def test_markdown_standalone_labels_only(self):
        source = (
            "The TODO: prefix is discussed in this paragraph.\n"
            "- TODO: add the documented example\n"
            "A sentence that mentions FIXME in prose.\n"
            "## HACK: a heading-level marker\n"
        )
        self.assertEqual(markers("docs/probe.md", source), ["TODO", "HACK"])

    def test_html_comment_marker(self):
        self.assertEqual(markers("docs/probe.md", "<!-- FIXME: update this section -->\n"), ["FIXME"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
