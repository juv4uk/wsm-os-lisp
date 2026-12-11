from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("archive_scan", ROOT / "scripts" / "scan-archive.py")
assert SPEC is not None and SPEC.loader is not None
archive_scan = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = archive_scan
SPEC.loader.exec_module(archive_scan)


def markers(path: str, source: str) -> list[tuple[str, int]]:
    return [(item["marker"], item["line"]) for item in archive_scan.scan_markers(path, source)]


class ArchiveScannerMarkerTests(unittest.TestCase):
    def test_python_comment_markers_are_detected(self):
        source = 'value = "TODO: string data"  # FIXME: real comment\n# TODO: follow-up\n'
        self.assertEqual(markers("src/check.py", source), [("FIXME", 1), ("TODO", 2)])

    def test_python_strings_and_multiline_docstrings_are_not_comments(self):
        source = (
            'message = "TODO: data"\n'
            'doc = """\n'
            '# FIXME: inside a docstring\n'
            '"""\n'
            'print("# HACK: string data")\n'
        )
        self.assertEqual(markers("scripts/example.py", source), [])

    def test_c_line_and_multiline_block_comments_are_detected(self):
        source = "/* begin\n * TODO: block item\n */\nint value = 1; // FIXME: line item\n"
        self.assertEqual(markers("src/example.c", source), [("TODO", 2), ("FIXME", 4)])

    def test_pascal_and_lisp_comment_forms_are_detected(self):
        pascal = "{ TODO: Pascal block }\n(* FIXME: Pascal paren block *)\n// HACK: Pascal line\n"
        lisp = "; XXX: Lisp line\n#| TODO: Lisp block |#\n"
        self.assertEqual(markers("src/example.pas", pascal), [("TODO", 1), ("FIXME", 2), ("HACK", 3)])
        self.assertEqual(markers("src/example.lisp", lisp), [("XXX", 1), ("TODO", 2)])

    def test_markdown_requires_a_standalone_colon_label_or_html_comment(self):
        source = (
            "# TODO: explicit heading label\n"
            "- FIXME: explicit list label\n"
            "> HACK: explicit quoted label\n"
            "The research note mentions TODO in ordinary prose.\n"
            "| Status | TODO appears here as a value |\n"
            "<!--\n"
            "XXX: hidden in an HTML comment\n"
            "-->\n"
        )
        self.assertEqual(markers("docs/example.md", source), [("TODO", 1), ("FIXME", 2), ("HACK", 3), ("XXX", 7)])

    def test_plain_metadata_and_scanner_regex_do_not_create_findings(self):
        task_metadata = '(user-journey . ("TODO/FIXME comment markers" "ordinary prose"))\n'
        scanner_literal = 'MARKER = re.compile(r"\\b(TODO|FIXME|HACK|XXX)\\b", re.I)\n'
        self.assertEqual(markers("tasks.lisp", task_metadata), [])
        self.assertEqual(markers("scripts/scan-archive.py", scanner_literal), [])

    def test_plain_todo_word_in_research_text_is_not_a_label(self):
        source = "KuroOS leaves several features in TODO. This is a research description, not a work item.\n"
        self.assertEqual(markers("docs/research.md", source), [])

    def test_json_string_values_are_not_comment_markers(self):
        self.assertEqual(markers("manifest.json", '{"description":"TODO: ordinary data"}'), [])


if __name__ == "__main__":
    unittest.main()
