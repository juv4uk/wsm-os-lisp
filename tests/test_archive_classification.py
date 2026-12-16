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


class ArchiveClassificationTests(unittest.TestCase):
    def test_scanner_main_calls_every_defined_selftest(self):
        source = (ROOT / "scripts" / "scan-archive.py").read_text(
            encoding="utf-8"
        )
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertGreaterEqual(len(defined), 5)
        self.assertEqual(missing, [])

    def test_selftest_coverage_detects_uninvoked_verifier(self):
        source = """def verify_called():
    return True

def verify_omitted():
    return False

def main():
    verify_called()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_called", "verify_omitted"])
        self.assertEqual(missing, ["verify_omitted"])

    def test_selftest_coverage_rejects_conditional_invocation(self):
        source = """def verify_conditional():
    pass

def main():
    if enabled:
        verify_conditional()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_conditional"])
        self.assertEqual(missing, ["verify_conditional"])

    def test_selftest_coverage_counts_boolean_rhs_when_literal_guarantees_it(self):
        source = """def verify_and_rhs():
    pass

def verify_or_rhs():
    pass

def main():
    True and verify_and_rhs()
    False or verify_or_rhs()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_and_rhs", "verify_or_rhs"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_rejects_nested_helper_invocation(self):
        source = """def verify_nested():
    pass

def main():
    def dormant_helper():
        verify_nested()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_nested"])
        self.assertEqual(missing, ["verify_nested"])

    def test_selftest_coverage_accepts_direct_call_not_nested_decoy(self):
        source = """def verify_live():
    pass

def main():
    verify_live()
    def dormant_helper():
        verify_missing()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_live"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_rejects_undefined_direct_verifier(self):
        source = """def verify_defined():
    pass

def main():
    verify_defined()
    verify_missing()
"""
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.scanner_self_test_coverage(source)

    def test_selftest_coverage_rejects_short_circuited_and_or_calls(self):
        sources = {
            "and-false": """def verify_and_skipped():
    pass

def main():
    False and verify_and_skipped()
""",
            "or-true": """def verify_or_skipped():
    pass

def main():
    True or verify_or_skipped()
""",
            "unknown-left": """def verify_maybe_skipped():
    pass

def main():
    enabled and verify_maybe_skipped()
""",
        }
        for label, source in sources.items():
            with self.subTest(boolean_case=label):
                defined, missing = archive_scan.scanner_self_test_coverage(source)
                self.assertEqual(defined, missing)

    def test_selftest_coverage_keeps_mandatory_first_bool_operand(self):
        source = """def verify_first():
    pass

def verify_skipped_after_first():
    pass

def main():
    verify_first() or verify_skipped_after_first()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_first", "verify_skipped_after_first"])
        self.assertEqual(missing, ["verify_skipped_after_first"])

    def test_selftest_coverage_keeps_local_bindings_in_skipped_bool_operands(self):
        sources = {
            "and": """def verify_and_shadow():
    pass

def main():
    False and (verify_and_shadow := True)
    verify_and_shadow()
""",
            "or": """def verify_or_shadow():
    pass

def main():
    True or (verify_or_shadow := True)
    verify_or_shadow()
""",
        }
        for label, source in sources.items():
            with self.subTest(binding_case=label):
                defined, missing = archive_scan.scanner_self_test_coverage(source)
                self.assertEqual(defined, missing)

    def test_selftest_coverage_rejects_ifexp_branch_calls(self):
        source = """def verify_ifexp_branch():
    pass

def main():
    verify_ifexp_branch() if enabled else None
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_ifexp_branch"])
        self.assertEqual(missing, ["verify_ifexp_branch"])

    def test_selftest_coverage_counts_literal_ifexp_selected_branch(self):
        source = """def verify_selected():
    pass

def main():
    verify_selected() if True else None
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_selected"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_rejects_later_chained_compare_call(self):
        source = """def verify_later_comparator():
    pass

def main():
    0 < 1 < verify_later_comparator()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_later_comparator"])
        self.assertEqual(missing, ["verify_later_comparator"])

    def test_selftest_coverage_counts_first_chained_compare_call(self):
        source = """def verify_first_comparator():
    pass

def main():
    0 < verify_first_comparator() < 1
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_first_comparator"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_ignores_calls_after_unconditional_return_or_raise(self):
        after_return = """def verify_first():
    pass

def verify_unreachable():
    pass

def main():
    verify_first()
    return
    verify_unreachable()
"""
        after_raise = """def verify_unreachable():
    pass

def main():
    raise RuntimeError("stop")
    verify_unreachable()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(after_return)
        self.assertEqual(defined, ["verify_first", "verify_unreachable"])
        self.assertEqual(missing, ["verify_unreachable"])
        defined, missing = archive_scan.scanner_self_test_coverage(after_raise)
        self.assertEqual(defined, ["verify_unreachable"])
        self.assertEqual(missing, ["verify_unreachable"])

    def test_selftest_coverage_rejects_duplicate_main_and_async_verifiers(self):
        duplicate_main = """def verify_one():
    pass

def main():
    verify_one()

def main():
    verify_one()
"""
        async_verifier = """async def verify_one():
    pass

def main():
    verify_one()
"""
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.scanner_self_test_coverage(duplicate_main)
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.scanner_self_test_coverage(async_verifier)

    def test_selftest_coverage_fails_closed_on_invalid_source(self):
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.scanner_self_test_coverage("def verify_broken(:")
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.scanner_self_test_coverage(
                "def verify_orphan():\\n    pass\\n"
            )

    def test_selftest_coverage_ignores_uninvoked_nested_function(self):
        source = """def verify_required():
    return True

def main():
    def helper():
        verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_ignores_uninvoked_async_function(self):
        source = """def verify_required():
    return True

def main():
    async def deferred_helper():
        verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_ignores_uninvoked_lambda_body(self):
        source = """def verify_required():
    return True

def main():
    callback = lambda: verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_ignores_nested_class_method_body(self):
        source = """def verify_required():
    return True

def main():
    class Helper:
        def run(self):
            verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_counts_direct_control_flow_calls(self):
        source = """def verify_if():
    pass

def verify_try():
    pass

def verify_loop():
    pass

def main():
    if True:
        verify_if()
    try:
        verify_try()
    except RuntimeError:
        pass
    for _ in range(1):
        verify_loop()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(
            defined, ["verify_if", "verify_loop", "verify_try"]
        )
        self.assertEqual(missing, [])

    def test_selftest_coverage_rejects_local_assignment_shadow(self):
        source = """def verify_required():
    return True

def main():
    verify_required = lambda: None
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_import_alias_shadow(self):
        source = """def verify_required():
    return True

def main():
    from fake_module import noop as verify_required
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_main_parameter_shadow(self):
        source = """def verify_required():
    return True

def main(verify_required=None):
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_vararg_parameter_shadow(self):
        source = """def verify_required():
    return True

def main(*verify_required):
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_kwarg_parameter_shadow(self):
        source = """def verify_required():
    return True

def main(**verify_required):
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_plain_import_alias_shadow(self):
        source = """def verify_required():
    return True

def main():
    import fake_module as verify_required
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_rebinding_after_call(self):
        source = """def verify_required():
    return True

def main():
    verify_required()
    verify_required = lambda: None
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_does_not_treat_attribute_assignment_as_shadow(self):
        source = """def verify_required():
    return True

def main():
    container.verify_required = None
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_rejects_nonempty_loop_target_shadow(self):
        source = """def verify_required():
    return True

def main():
    for verify_required in [1]:
        verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_empty_loop_target_shadow(self):
        source = """def verify_required():
    return True

def main():
    for verify_required in []:
        pass
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_keeps_unrelated_loop_target_control(self):
        source = """def verify_required():
    return True

def main():
    for item in [1]:
        pass
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_rejects_unknown_loop_target_shadow(self):
        source = """def verify_required():
    return True

def main():
    for verify_required in unknown_iterable:
        verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_match_capture_shadow(self):
        source = """def verify_required():
    return True

def main():
    match "capture":
        case verify_required:
            pass
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_named_expression_shadow(self):
        source = """def verify_required():
    return True

def main():
    (verify_required := lambda: None)()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_match_as_capture_shadow(self):
        source = """def verify_required():
    return True

def main(subject):
    match subject:
        case verify_required:
            verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_match_star_capture_shadow(self):
        source = """def verify_required():
    return True

def main(subject):
    match subject:
        case [*verify_required]:
            verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_match_mapping_rest_shadow(self):
        source = """def verify_required():
    return True

def main(subject):
    match subject:
        case {"payload": value, **verify_required}:
            verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_does_not_count_conditional_match_body(self):
        source = """def verify_required():
    return True

def main(subject):
    match subject:
        case {"payload": captured}:
            verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_dotted_pascal_unit_name_matches_documented_identifier(self):
        source = "unit wsm.bootinfo;\ninterface\n"
        names = archive_scan.source_documentation_names("src/wsm.bootinfo.pas", source)
        self.assertIn("wsm.bootinfo", names)
        self.assertTrue(
            archive_scan.is_documented_source(
                "src/wsm.bootinfo.pas",
                source,
                ["# FPC unit: `wsm.bootinfo`\n"],
            )
        )

    def test_nearby_dotted_identifier_does_not_satisfy_documentation(self):
        source = "unit wsm.bootinfo;\n"
        self.assertFalse(
            archive_scan.is_documented_source(
                "src/wsm.bootinfo.pas",
                source,
                ["The wsm.bootinfo2 module has a different contract.\n"],
            )
        )

    def test_pascal_unit_match_is_case_insensitive(self):
        self.assertTrue(
            archive_scan.is_documented_source(
                "src/wsm.bootinfo.pas",
                "unit WSM.BOOTINFO;\n",
                ["The public API is `wsm.bootinfo`.\n"],
            )
        )

    def test_exact_legacy_inventory_row_is_verified(self):
        legacy = (
            "| Скрипт | Причина legacy | Наступник |\n"
            "|---|---|---|\n"
            "| `test-repl-serial.py` | cargo dependency | — |\n"
        )
        self.assertTrue(
            archive_scan.has_legacy_inventory_row(
                "scripts/test-repl-serial.py", legacy
            )
        )

    def test_plain_prose_mention_is_not_a_legacy_inventory_row(self):
        legacy = (
            "The old `test-repl-serial.py` script is mentioned here, "
            "but no inventory row exists.\n"
        )
        self.assertFalse(
            archive_scan.has_legacy_inventory_row(
                "scripts/test-repl-serial.py", legacy
            )
        )

    def test_mention_in_another_table_cell_is_not_a_legacy_row(self):
        legacy = (
            "| Other script | Reason |\n"
            "|---|---|\n"
            "| `unrelated.py` | references `test-repl-serial.py` in prose |\n"
        )
        self.assertFalse(
            archive_scan.has_legacy_inventory_row(
                "scripts/test-repl-serial.py", legacy
            )
        )

    def test_nearby_filename_does_not_match_legacy_row(self):
        legacy = "| `test-repl-serial.py` | historical |\n"
        self.assertFalse(
            archive_scan.has_legacy_inventory_row(
                "scripts/test-repl-serial-extra.py", legacy
            )
        )

    def test_malformed_legacy_row_does_not_hide_candidate(self):
        malformed = "| `test-repl-serial.py` | | — |\n"
        self.assertFalse(
            archive_scan.has_legacy_inventory_row(
                "scripts/test-repl-serial.py", malformed
            )
        )
        wired, historical, candidates = archive_scan.classify_test_wiring(
            ["scripts/test-repl-serial.py"], "", malformed
        )
        self.assertEqual(wired, [])
        self.assertEqual(historical, [])
        self.assertEqual(
            [item["path"] for item in candidates],
            ["scripts/test-repl-serial.py"],
        )

    def test_live_workflow_and_legacy_row_conflict_fails_closed(self):
        legacy = "| `test-repl-serial.py` | cargo dependency | — |\n"
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.classify_test_wiring(
                ["scripts/test-repl-serial.py"],
                "scripts/test-repl-serial.py",
                legacy,
            )

    def test_workflow_run_commands_ignore_paths_comments_and_echo(self):
        workflow = """on:
  push:
    paths:
      - "tests/path-only.py"
jobs:
  verify:
    steps:
      - name: Test discovery
        run: python3 -m unittest discover -s tests -p 'test-discovered.py'
      - name: Direct run
        run: |
          python3 tests/test-direct.py
          # python3 tests/commented.py
          echo "python3 tests/echo.py"
"""
        commands = archive_scan.workflow_run_commands(workflow)
        self.assertTrue(
            archive_scan.command_executes_path(
                "tests/test-discovered.py", commands
            )
        )
        self.assertTrue(
            archive_scan.command_executes_path(
                "tests/test-direct.py", commands
            )
        )
        for path in [
            "tests/path-only.py",
            "tests/commented.py",
            "tests/echo.py",
        ]:
            self.assertFalse(
                archive_scan.command_executes_path(path, commands),
                path,
            )

    def test_run_blocks_from_multiple_workflows_are_combined(self):
        first = """jobs:
  first:
    steps:
      - run: python3 tests/first.py
"""
        second = """on:
  push:
    paths:
      - "tests/second.py"
jobs:
  second:
    steps:
      - run: bash tests/second.sh
"""
        commands = (
            archive_scan.workflow_run_commands(first)
            + "\n"
            + archive_scan.workflow_run_commands(second)
        )
        self.assertTrue(
            archive_scan.command_executes_path("tests/first.py", commands)
        )
        self.assertTrue(
            archive_scan.command_executes_path("tests/second.sh", commands)
        )
        self.assertFalse(
            archive_scan.command_executes_path("tests/second.py", commands)
        )

    def test_unittest_discovery_is_scoped_to_start_directory(self):
        workflow = """jobs:
  verify:
    steps:
      - name: Discover scoped tests
        run: python3 -m unittest discover --start-directory=tests/unit --pattern='test-selected.py'
"""
        commands = archive_scan.workflow_run_commands(workflow)
        self.assertTrue(
            archive_scan.command_executes_path(
                "tests/unit/test-selected.py", commands
            )
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "tests/test-selected.py", commands
            )
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "scripts/test-selected.py", commands
            )
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "tests/unit/nested/test-selected.py", commands
            )
        )

    def test_unittest_discovery_honors_positional_start_and_pattern(self):
        commands = "\n".join(
            [
                "python3 -m unittest discover tests/unit 'test-selected.py'",
                "python3 -m unittest discover tests/integration 'check_*.py'",
            ]
        )
        for path in (
            "tests/unit/test-selected.py",
            "tests/integration/check_contract.py",
        ):
            with self.subTest(selected=path):
                self.assertTrue(
                    archive_scan.command_executes_path(path, commands)
                )
        for path in (
            "test-selected.py",
            "tests/test-selected.py",
            "tests/unit/check_contract.py",
            "tests/integration/test_contract.py",
        ):
            with self.subTest(not_selected=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} is outside the positional discovery selectors",
                )

    def test_unittest_discovery_honors_positional_top_level_directory(self):
        commands = (
            "python3 -m unittest discover tests/unit 'test_*.py' ."
        )
        self.assertTrue(
            archive_scan.command_executes_path(
                "tests/unit/test_contract.py", commands
            )
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "test_contract.py", commands
            )
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "tests/unit/check_contract.py", commands
            )
        )

    def test_unittest_discovery_duplicate_selector_aliases_fail_closed(self):
        commands = "\n".join(
            [
                "python3 -m unittest discover -s tests --start-directory=tests/unit",
                "python3 -m unittest discover -p 'test_*.py' --pattern='check_*.py'",
                "python3 -m unittest discover -t . --top-level-directory=tests",
            ]
        )
        for path in (
            "tests/unit/test_contract.py",
            "tests/check_contract.py",
            "tests/test_contract.py",
        ):
            with self.subTest(path=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    "duplicate option aliases must remain unverified",
                )

    def test_unittest_discovery_missing_selector_values_fail_closed(self):
        commands = "\n".join(
            [
                "python3 -m unittest discover -s",
                "python3 -m unittest discover --pattern",
                "python3 -m unittest discover -t",
            ]
        )
        for path in (
            "test_root.py",
            "tests/test_root.py",
        ):
            with self.subTest(path=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    "an incomplete discovery selector must not inherit defaults",
                )

    def test_unmatched_discovery_selectors_are_not_script_operands(self):
        selector_paths = [
            "tests/test-selector-start.py",
            "tests/test-selector-pattern.py",
            "tests/test-selector-top-level.py",
            "tests/test-selector-positional.py",
            "tests/test-selector-duplicate.py",
        ]
        commands = "\n".join(
            [
                "python3 -m unittest discover -s tests/test-selector-start.py",
                "python3 -m unittest discover -p tests/test-selector-pattern.py",
                "python3 -m unittest discover -t tests/test-selector-top-level.py",
                "python3 -m unittest discover tests/test-selector-positional.py",
                "python3 -m unittest discover -s tests -s tests/test-selector-duplicate.py",
            ]
        )
        for path in selector_paths:
            with self.subTest(path=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    "discovery selectors are not direct script operands",
                )

    def test_unittest_discovery_does_not_infer_from_echo_or_comments(self):
        workflow = """jobs:
  verify:
    steps:
      - run: |
          # python3 -m unittest discover -s tests -p 'test-hidden.py'
          echo "python3 -m unittest discover -s tests -p 'test-echo.py'"
"""
        commands = archive_scan.workflow_run_commands(workflow)
        self.assertFalse(
            archive_scan.command_executes_path("tests/test-hidden.py", commands)
        )
        self.assertFalse(
            archive_scan.command_executes_path("tests/test-echo.py", commands)
        )

    def test_filesystem_and_path_probes_are_not_execution(self):
        commands = "\n".join(
            [
                "test -f scripts/test-probe.py",
                "[ -f tests/test-bracket-probe.py ]",
                "[[ -e tests/test-double-bracket-probe.py ]]",
                "if test -e tests/test-if-probe.py; then echo present; fi",
                "command -v scripts/test-command-v.py",
                "which scripts/test-which.py",
                "type -P scripts/test-type.py",
                "test -x scripts/test-executable-probe.sh",
            ]
        )
        candidates = [
            "scripts/test-probe.py",
            "tests/test-bracket-probe.py",
            "tests/test-double-bracket-probe.py",
            "tests/test-if-probe.py",
            "scripts/test-command-v.py",
            "scripts/test-which.py",
            "scripts/test-type.py",
            "scripts/test-executable-probe.sh",
        ]
        for path in candidates:
            with self.subTest(path=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} was only probed, not executed",
                )

    def test_actual_interpreter_and_shell_invocations_are_execution(self):
        commands = (
            "python3 tests/test-actually-ran.py\n"
            "bash scripts/test-shell-ran.sh\n"
            "./tests/test-direct-run.sh"
        )
        for path in [
            "tests/test-actually-ran.py",
            "scripts/test-shell-ran.sh",
            "tests/test-direct-run.sh",
        ]:
            with self.subTest(path=path):
                self.assertTrue(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} is an actual run-step invocation",
                )

    def test_shell_existence_probes_are_not_execution(self):
        workflow = """jobs:
  verify:
    steps:
      - name: Probe files
        run: |
          test -f tests/test-file-probe.py
          [[ -f tests/test-bracket-probe.py ]]
          if test -e tests/test-if-probe.py; then echo present; fi
          command -v tests/test-command-v.py
"""
        commands = archive_scan.workflow_run_commands(workflow)
        paths = [
            "tests/test-file-probe.py",
            "tests/test-bracket-probe.py",
            "tests/test-if-probe.py",
            "tests/test-command-v.py",
        ]
        self.assertTrue(all(
            not archive_scan.command_executes_path(path, commands)
            for path in paths
        ))

    def test_only_interpreter_command_is_execution_witness(self):
        workflow = """jobs:
  verify:
    steps:
      - name: Probe then run
        run: |
          if test -f tests/test-probe.py; then echo present; fi
          python3 tests/test-live.py
"""
        commands = archive_scan.workflow_run_commands(workflow)
        self.assertFalse(
            archive_scan.command_executes_path("tests/test-probe.py", commands)
        )
        self.assertTrue(
            archive_scan.command_executes_path("tests/test-live.py", commands)
        )

    def test_inline_probe_arguments_are_not_direct_execution(self):
        commands = "\n".join(
            [
                "sh -c 'test -f tests/probe-shell.py' tests/probe-shell.py",
                "bash -c 'command -v tests/probe-path.py' tests/probe-path.py",
                "python3 -c \"from pathlib import Path; Path('tests/probe-python.py').exists()\" tests/probe-python.py",
                "node -e \"require('fs').existsSync('tests/probe-node.js')\" tests/probe-node.js",
                "ruby -e \"File.exist?('scripts/probe-ruby.rb')\" scripts/probe-ruby.rb",
                "perl -e \"if (-e 'scripts/probe-perl.pl') { }\" scripts/probe-perl.pl",
                "python3 tests/test-direct.py",
                "bash scripts/test-direct.sh",
            ]
        )
        for path in (
            "tests/probe-shell.py",
            "tests/probe-path.py",
            "tests/probe-python.py",
            "tests/probe-node.js",
            "scripts/probe-ruby.rb",
            "scripts/probe-perl.pl",
        ):
            with self.subTest(path=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} is only data passed to inline code",
                )
        self.assertTrue(
            archive_scan.command_executes_path("tests/test-direct.py", commands)
        )
        self.assertTrue(
            archive_scan.command_executes_path("scripts/test-direct.sh", commands)
        )

    def test_simple_shell_wrappers_resolve_only_real_commands(self):
        commands = "\n".join(
            [
                "env CI=1 python3 tests/test-env-run.py",
                "timeout 30s bash scripts/test-timeout-run.sh",
                "sudo bash scripts/test-sudo-run.sh",
                "command python3 tests/test-command-run.py",
                "exec bash scripts/test-exec-run.sh",
                "env CI=1 test -f tests/test-env-probe.py",
                "timeout 1s test -f tests/test-timeout-probe.py",
                "sudo test -f tests/test-sudo-probe.py",
                "command -v tests/test-command-probe.py",
                "env --unknown-option python3 tests/test-unknown-env-option.py",
                "sudo -u root bash scripts/test-sudo-user-option.sh",
                "timeout --unknown-option 2s python3 tests/test-unknown-timeout-option.py",
                "wrapper env CI=1 python3 tests/test-unknown-prefix.py",
            ]
        )
        for path in (
            "tests/test-env-run.py",
            "scripts/test-timeout-run.sh",
            "scripts/test-sudo-run.sh",
            "tests/test-command-run.py",
            "scripts/test-exec-run.sh",
        ):
            with self.subTest(executed=path):
                self.assertTrue(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} should be recognized through its explicit wrapper",
                )
        for path in (
            "tests/test-env-probe.py",
            "tests/test-timeout-probe.py",
            "tests/test-sudo-probe.py",
            "tests/test-command-probe.py",
            "tests/test-unknown-env-option.py",
            "scripts/test-sudo-user-option.sh",
            "tests/test-unknown-timeout-option.py",
            "tests/test-unknown-prefix.py",
        ):
            with self.subTest(unverified=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} must remain unverified",
                )

    def test_exact_posix_dot_and_bash_source_invocations_are_execution(self):
        commands = "\n".join(
            [
                ". scripts/test-dot.sh",
                "source ./scripts/test-source.sh",
                "# source scripts/test-commented.sh",
                "echo 'source scripts/test-echo.sh'",
                "bash -c 'source scripts/test-inline.sh' scripts/test-inline.sh",
                "source scripts/test-helper.sh",
            ]
        )
        self.assertTrue(
            archive_scan.command_executes_path("scripts/test-dot.sh", commands)
        )
        self.assertTrue(
            archive_scan.command_executes_path("scripts/test-source.sh", commands)
        )
        for path in (
            "scripts/test-commented.sh",
            "scripts/test-echo.sh",
            "scripts/test-inline.sh",
        ):
            with self.subTest(unexecuted=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} is not a direct source target",
                )

    def test_source_helper_does_not_imply_transitive_test_execution(self):
        commands = ". scripts/test-helper.sh"
        self.assertTrue(
            archive_scan.command_executes_path(
                "scripts/test-helper.sh", commands
            )
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "tests/test-called-from-helper.py", commands
            )
        )

    def test_wrapped_source_builtins_are_not_external_execution(self):
        commands = "\n".join(
            [
                "env CI=1 source scripts/test-env-source.sh",
                "timeout 10s source scripts/test-timeout-source.sh",
                "sudo source scripts/test-sudo-source.sh",
                "bash -c 'source scripts/test-inline-source.sh' scripts/test-inline-source.sh",
            ]
        )
        for path in (
            "scripts/test-env-source.sh",
            "scripts/test-timeout-source.sh",
            "scripts/test-sudo-source.sh",
            "scripts/test-inline-source.sh",
        ):
            with self.subTest(unwrapped_builtin=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} is not a direct shell builtin invocation",
                )

    def test_source_and_dot_invocations_are_direct_only(self):
        commands = "\n".join(
            [
                ". scripts/test-dot.sh",
                "source scripts/test-source.sh",
                "source scripts/test-helper.sh",
                "# source scripts/test-commented.sh",
                'echo "source scripts/test-echo.sh"',
                "bash -c 'source scripts/test-inline.sh'",
            ]
        )
        for path in [
            "scripts/test-dot.sh",
            "scripts/test-source.sh",
            "scripts/test-helper.sh",
        ]:
            with self.subTest(direct=path):
                self.assertTrue(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} should be a direct source/dot execution",
                )
        for path in [
            "scripts/test-commented.sh",
            "scripts/test-echo.sh",
            "scripts/test-inline.sh",
            "tests/test-transitive.py",
        ]:
            with self.subTest(unverified=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} must not be inferred as executed",
                )

    def test_dot_and_source_count_only_the_exact_direct_target(self):
        commands = "\n".join(
            [
                ". scripts/test-dot.sh",
                "source scripts/test-source.sh",
                "source scripts/test-helper.sh",
                "# source scripts/test-commented.sh",
                "echo 'source scripts/test-echo.sh'",
                "bash -c 'source scripts/test-inline.sh' scripts/test-inline.sh",
            ]
        )
        for path in (
            "scripts/test-dot.sh",
            "scripts/test-source.sh",
            "scripts/test-helper.sh",
        ):
            with self.subTest(direct_source=path):
                self.assertTrue(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} is the exact direct source operand",
                )

        for path in (
            "scripts/test-commented.sh",
            "scripts/test-echo.sh",
            "scripts/test-inline.sh",
            "tests/test-mentioned-inside-helper.py",
        ):
            with self.subTest(not_directly_executed=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} must not be inferred from comments, inline code or helper contents",
                )

    def test_env_split_string_launches_only_simple_explicit_commands(self):
        commands = "\n".join(
            [
                "env -S 'CI=1 python3 tests/test-env-short.py'",
                "env --split-string='python3 tests/test-env-long.py'",
                "env -S 'bash scripts/test-env-shell.sh'",
                "env -S 'test -f tests/probe-env-test.py'",
                "env --split-string='command -v tests/probe-env-command.py'",
                "env -S 'python3 -c \\\"Path(\\\\'tests/probe-env-inline.py\\\\').exists()\\\" tests/probe-env-inline.py'",
                "env -S 'python3 \\\"tests/test-malformed.py'",
                "python3 tests/test-env-direct.py",
            ]
        )
        for path in (
            "tests/test-env-short.py",
            "tests/test-env-long.py",
            "scripts/test-env-shell.sh",
            "tests/test-env-direct.py",
        ):
            with self.subTest(executed=path):
                self.assertTrue(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} should be recognized after a simple env split string",
                )
        for path in (
            "tests/probe-env-test.py",
            "tests/probe-env-command.py",
            "tests/probe-env-inline.py",
            "tests/test-malformed.py",
        ):
            with self.subTest(unverified=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} must remain unverified when only probed or malformed",
                )

    def test_env_split_string_executes_explicit_python_and_bash_commands(self):
        commands = "\n".join(
            [
                "env -S 'CI=1 python3 tests/test-env-split.py'",
                "env --split-string='MODE=check bash scripts/test-env-split.sh'",
            ]
        )
        self.assertTrue(
            archive_scan.command_executes_path(
                "tests/test-env-split.py", commands
            )
        )
        self.assertTrue(
            archive_scan.command_executes_path(
                "scripts/test-env-split.sh", commands
            )
        )

    def test_env_split_string_does_not_execute_filesystem_probes(self):
        commands = "\n".join(
            [
                "env -S 'CI=1 test -f tests/probe-env-split.py'",
                "env --split-string='CI=1 command -v tests/probe-env-path.py'",
            ]
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "tests/probe-env-split.py", commands
            )
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "tests/probe-env-path.py", commands
            )
        )

    def test_env_split_string_does_not_promote_inline_code_arguments(self):
        commands = (
            "env -S 'CI=1 python3 -c \"from pathlib import Path; "
            "Path(\\\"tests/probe-env-inline.py\\\").exists()\" "
            "tests/probe-env-inline.py'"
        )
        self.assertFalse(
            archive_scan.command_executes_path(
                "tests/probe-env-inline.py", commands
            )
        )

    def test_env_split_string_malformed_or_commandless_payload_fails_closed(self):
        commands = "\n".join(
            [
                "env -S '\"unterminated python3 tests/probe-unclosed.py'",
                "env -S 'ONLY_ASSIGNMENT=1'",
                "env --split-string=''",
            ]
        )
        for path in (
            "tests/probe-unclosed.py",
            "tests/probe-commandless.py",
        ):
            with self.subTest(path=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands)
                )

    def test_ast_coverage_accepts_direct_main_invocations(self):
        source = """def verify_alpha():
    pass

def verify_beta():
    pass

def main():
    verify_alpha()
    verify_beta()
"""
        self.assertEqual(archive_scan.uncovered_verify_functions(source), [])

    def test_ast_coverage_detects_unreferenced_verify_function(self):
        source = """def verify_called():
    pass

def verify_missing():
    pass

def main():
    verify_called()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_missing"],
        )

    def test_ast_coverage_rejects_with_as_verifier_shadow(self):
        source = """def verify_alpha():
    pass

def manager():
    return object()

def main():
    with manager() as verify_alpha:
        pass
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_rejects_multiple_with_item_verifier_shadow(self):
        source = """def verify_alpha():
    pass

def manager():
    return object()

def main():
    with manager() as item, manager() as verify_alpha:
        pass
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_rejects_with_body_only_verifier_call(self):
        source = """def verify_body():
    pass

def main():
    with manager():
        verify_body()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_body"],
        )

    def test_ast_coverage_rejects_second_context_expression_call(self):
        source = """def verify_second():
    pass

def main():
    with manager(), verify_second():
        pass
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_second"],
        )

    def test_ast_coverage_keeps_bindings_from_later_with_targets(self):
        source = """def verify_target():
    pass

def main():
    with first_manager() as resource, second_manager() as verify_target:
        pass
    verify_target()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_target"],
        )

    def test_ast_coverage_keeps_direct_call_after_unrelated_with_alias(self):
        source = """def verify_alpha():
    pass

def manager():
    return object()

def main():
    with manager() as manager_value:
        pass
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            [],
        )

    def test_ast_coverage_rejects_except_as_verifier_shadow(self):
        source = """def verify_alpha():
    pass

def main():
    try:
        raise ValueError()
    except ValueError as verify_alpha:
        pass
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_keeps_direct_call_after_unrelated_except_alias(self):
        source = """def verify_alpha():
    pass

def main():
    try:
        raise ValueError()
    except ValueError as error:
        pass
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            [],
        )

    def test_async_main_with_async_with_fails_closed(self):
        source = """def verify_alpha():
    pass

async def main():
    async with manager() as verify_alpha:
        pass
"""
        with self.assertRaisesRegex(archive_scan.ScanError, "async main"):
            archive_scan.uncovered_verify_functions(source)

    def test_ast_coverage_accepts_calls_in_if_try_loop_and_with_context(self):
        source = """def verify_if():
    pass

def verify_try():
    pass

def verify_loop():
    pass

def verify_with_context():
    pass

def main():
    if True:
        verify_if()
    try:
        verify_try()
    except RuntimeError:
        pass
    for _ in range(1):
        verify_loop()
    with verify_with_context():
        pass
"""
        self.assertEqual(archive_scan.uncovered_verify_functions(source), [])

    def test_ast_coverage_rejects_with_body_only_call(self):
        source = """def verify_body_only():
    pass

def main():
    with open(__file__, "r", encoding="utf-8"):
        verify_body_only()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_body_only"],
        )

    def test_ast_coverage_rejects_async_with_body_only_call(self):
        source = """def verify_body_only():
    pass

def main():
    async def nested():
        async with manager():
            verify_body_only()
    verify_body_only()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            [],
        )

    def test_ast_coverage_rejects_nonempty_loop_target_shadow(self):
        source = """def verify_alpha():
    pass

def main():
    for verify_alpha in [None]:
        verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_keeps_direct_call_after_empty_loop_with_unrelated_target(self):
        source = """def verify_alpha():
    pass

def main():
    for item in []:
        pass
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            [],
        )

    def test_ast_coverage_counts_direct_call_for_unrelated_loop_target(self):
        source = """def verify_alpha():
    pass

def main():
    for item in [None]:
        verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            [],
        )

    def test_ast_coverage_shadows_target_for_unknown_iterable_without_counting_body(self):
        source = """def verify_alpha():
    pass

def values():
    return []

def main():
    for verify_alpha in values():
        verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_does_not_count_calls_in_empty_list_comprehension(self):
        source = """def verify_alpha():
    pass

def main():
    [verify_alpha() for item in []]
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_does_not_count_unconsumed_generator_expression(self):
        source = """def verify_alpha():
    pass

def main():
    deferred = (verify_alpha() for item in [1])
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_counts_eager_outer_iterable_calls(self):
        sources = {
            "list": """def verify_list_iter():
    return [1]

def main():
    [item for item in verify_list_iter()]
""",
            "set": """def verify_set_iter():
    return [1]

def main():
    {item for item in verify_set_iter()}
""",
            "dict": """def verify_dict_iter():
    return [1]

def main():
    {item: item for item in verify_dict_iter()}
""",
            "generator": """def verify_generator_iter():
    return [1]

def main():
    (item for item in verify_generator_iter())
""",
        }
        for label, source in sources.items():
            with self.subTest(comprehension=label):
                self.assertEqual(archive_scan.uncovered_verify_functions(source), [])

    def test_ast_coverage_does_not_count_deferred_comprehension_calls(self):
        sources = {
            "element": """def verify_element():
    return 1

def main():
    [verify_element() for item in [1]]
""",
            "filter": """def verify_filter():
    return True

def main():
    [item for item in [1] if verify_filter()]
""",
            "nested-iterable": """def verify_nested_iter():
    return [1]

def main():
    [inner for outer in [1] for inner in verify_nested_iter()]
""",
            "generator-element": """def verify_deferred_element():
    return 1

def main():
    (verify_deferred_element() for item in [1])
""",
        }
        for label, source in sources.items():
            with self.subTest(comprehension=label):
                expected = next(
                    line.split("def ", 1)[1].split("(", 1)[0]
                    for line in source.splitlines()
                    if line.startswith("def verify_")
                )
                self.assertEqual(
                    archive_scan.uncovered_verify_functions(source),
                    [expected],
                )

    def test_ast_coverage_ignores_comprehension_local_target_shadow(self):
        source = """def verify_alpha():
    pass

def main():
    [item for verify_alpha in []]
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            [],
        )

    def test_ast_coverage_detects_walrus_binding_inside_comprehension(self):
        source = """def verify_alpha():
    pass

def main():
    [(verify_alpha := item) for item in []]
    verify_alpha()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_alpha"],
        )

    def test_ast_coverage_ignores_calls_inside_set_and_dict_comprehensions(self):
        sources = {
            "set": """def verify_set():
    pass

def main():
    {verify_set() for item in []}
""",
            "dict": """def verify_dict():
    pass

def main():
    {verify_dict(): item for item in []}
""",
        }
        for label, source in sources.items():
            with self.subTest(comprehension=label):
                names = archive_scan.uncovered_verify_functions(source)
                self.assertEqual(names, [f"verify_{label}"])

    def test_ast_coverage_ignores_nested_defs_async_defs_and_lambdas(self):
        source = """def verify_nested():
    pass

def verify_async():
    pass

def verify_lambda():
    pass

def main():
    def dormant_helper():
        verify_nested()

    async def dormant_async_helper():
        verify_async()

    callback = lambda: verify_lambda()
"""
        self.assertEqual(
            archive_scan.uncovered_verify_functions(source),
            ["verify_async", "verify_lambda", "verify_nested"],
        )

    def test_ast_coverage_ignores_undefined_calls_in_dormant_helpers(self):
        source = """def verify_live():
    pass

def main():
    verify_live()

    def dormant_helper():
        verify_missing()
"""
        self.assertEqual(archive_scan.uncovered_verify_functions(source), [])

    def test_ast_coverage_rejects_undefined_calls_in_main_control_flow(self):
        source = """def verify_live():
    pass

def main():
    if True:
        verify_missing()
"""
        with self.assertRaisesRegex(archive_scan.ScanError, "verify_missing"):
            archive_scan.uncovered_verify_functions(source)

    def test_ast_coverage_rejects_assignment_named_expr_and_import_alias_shadowing(self):
        sources = {
            "assignment": """def verify_alpha():
    pass

def helper():
    pass

def main():
    verify_alpha = helper
    verify_alpha()
""",
            "named-expression": """def verify_alpha():
    pass

def helper():
    pass

def main():
    if (verify_alpha := helper):
        verify_alpha()
""",
            "from-import-alias": """def verify_alpha():
    pass

def main():
    from helpers import replacement as verify_alpha
    verify_alpha()
""",
            "import-alias": """def verify_alpha():
    pass

def main():
    import helper as verify_alpha
    verify_alpha()
""",
        }
        for label, source in sources.items():
            with self.subTest(shadowing=label):
                self.assertEqual(
                    archive_scan.uncovered_verify_functions(source),
                    ["verify_alpha"],
                )

    def test_ast_coverage_rejects_positional_vararg_and_kwarg_shadowing(self):
        templates = {
            "positional": "def main(verify_alpha):\n    verify_alpha()\n",
            "vararg": "def main(*verify_alpha):\n    verify_alpha()\n",
            "kwarg": "def main(**verify_alpha):\n    verify_alpha()\n",
        }
        for label, main_source in templates.items():
            source = "def verify_alpha():\n    pass\n\n" + main_source
            with self.subTest(parameter=label):
                self.assertEqual(
                    archive_scan.uncovered_verify_functions(source),
                    ["verify_alpha"],
                )

    def test_ast_coverage_keeps_direct_call_with_lambda_local_parameter(self):
        source = """def verify_alpha():
    pass

def main():
    callback = lambda verify_alpha: verify_alpha()
    verify_alpha()
"""
        self.assertEqual(archive_scan.uncovered_verify_functions(source), [])

    def test_ast_coverage_rejects_match_as_star_and_mapping_rest_shadowing(self):
        fixtures = {
            "match-as": """def verify_as():
    pass

def main():
    match {"kind": "value"}:
        case {"kind": "value"} as verify_as:
            pass
    verify_as()
""",
            "match-star": """def verify_star():
    pass

def main():
    match [1, 2]:
        case [*verify_star]:
            pass
    verify_star()
""",
            "match-mapping-rest": """def verify_rest():
    pass

def main():
    match {"kind": "value", "other": 1}:
        case {"kind": "value", **verify_rest}:
            pass
    verify_rest()
""",
        }
        for label, source in fixtures.items():
            with self.subTest(pattern_capture=label):
                self.assertEqual(
                    archive_scan.uncovered_verify_functions(source),
                    ["verify_as" if label == "match-as" else "verify_star" if label == "match-star" else "verify_rest"],
                )

    def test_ast_coverage_preserves_direct_call_with_unrelated_match_capture(self):
        source = """def verify_live():
    pass

def main():
    match [1, 2]:
        case [captured, *tail]:
            pass
    verify_live()
"""
        self.assertEqual(archive_scan.uncovered_verify_functions(source), [])

    def test_ast_coverage_fails_closed_for_syntax_error_or_missing_main(self):
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.uncovered_verify_functions("def verify_bad(:\n")
        with self.assertRaises(archive_scan.ScanError):
            archive_scan.uncovered_verify_functions("def verify_good():\n    pass\n")

    def test_current_scanner_selftests_are_all_called_from_main(self):
        source = (ROOT / "scripts" / "scan-archive.py").read_text(encoding="utf-8")
        self.assertEqual(archive_scan.uncovered_verify_functions(source), [])

    def test_env_split_string_rejects_trailing_arguments_and_shell_syntax(self):
        commands = "\n".join(
            [
                "env -S 'python3 tests/test-env-space.py'",
                "env -S 'python3 $SCRIPT' tests/probe-env-trailing-variable.py",
                "env -S 'python3 $(printf script.py)' tests/probe-env-trailing-substitution.py",
                "env -S 'python3 \`printf script.py\`' tests/probe-env-trailing-backtick.py",
                "env -S 'python3 tests/probe-env-operator.py; echo ignored'",
            ]
        )
        self.assertTrue(
            archive_scan.command_executes_path(
                "tests/test-env-space.py", commands
            )
        )
        for path in (
            "tests/probe-env-trailing-variable.py",
            "tests/probe-env-trailing-substitution.py",
            "tests/probe-env-trailing-backtick.py",
            "tests/probe-env-operator.py",
        ):
            with self.subTest(unverified=path):
                self.assertFalse(
                    archive_scan.command_executes_path(path, commands),
                    f"{path} must remain unverified",
                )

    def test_classifier_preserves_unverified_candidates(self):
        legacy = "| `test-repl-serial.py` | historical |\n"
        wired, historical, candidates = archive_scan.classify_test_wiring(
            [
                "scripts/test-repl-serial.py",
                "scripts/test-repl-serial-extra.py",
                "tests/test_archive_classification.py",
            ],
            "python3 tests/test_archive_classification.py",
            legacy,
        )
        self.assertEqual(
            [item["path"] for item in wired],
            ["tests/test_archive_classification.py"],
        )
        self.assertEqual(
            [item["path"] for item in historical],
            ["scripts/test-repl-serial.py"],
        )
        self.assertEqual(
            [item["status"] for item in historical],
            [":verified-legacy"],
        )
        self.assertEqual(
            [item["path"] for item in candidates],
            ["scripts/test-repl-serial-extra.py"],
        )
        self.assertEqual(
            [item["status"] for item in candidates],
            [":unverified"],
        )


    def test_selftest_coverage_rejects_list_comprehension_only_call(self):
        source = """def verify_list():
    return True

def main():
    [verify_list() for item in []]
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_list"])
        self.assertEqual(missing, ["verify_list"])

    def test_selftest_coverage_rejects_set_dict_and_generator_comprehension_calls(self):
        source = """def verify_set():
    return True

def verify_dict():
    return True

def verify_generator():
    return True

def main():
    {verify_set() for item in [1]}
    {item: verify_dict() for item in [1]}
    (verify_generator() for item in [1])
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(
            defined,
            ["verify_dict", "verify_generator", "verify_set"],
        )
        self.assertEqual(
            missing,
            ["verify_dict", "verify_generator", "verify_set"],
        )

    def test_selftest_coverage_ignores_comprehension_local_target_shadow(self):
        source = """def verify_required():
    return True

def main():
    [verify_required for verify_required in []]
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_rejects_outer_walrus_binding_in_comprehension(self):
        source = """def verify_required():
    return True

def main():
    [(verify_required := replacement) for item in []]
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_keeps_direct_call_outside_comprehension(self):
        source = """def verify_direct():
    return True

def verify_hidden():
    return True

def main():
    [verify_hidden() for item in [1]]
    verify_direct()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_direct", "verify_hidden"])
        self.assertEqual(missing, ["verify_hidden"])


    def test_selftest_coverage_rejects_with_as_verifier_shadow(self):
        source = """def verify_required():
    return True

def main():
    with manager as verify_required:
        verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_second_target_in_multiple_with_items(self):
        source = """def verify_required():
    return True

def main():
    with first_manager as resource, second_manager as verify_required:
        verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_rejects_except_as_verifier_shadow(self):
        source = """def verify_required():
    return True

def main():
    try:
        raise RuntimeError("trigger handler")
    except RuntimeError as verify_required:
        pass
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, ["verify_required"])

    def test_selftest_coverage_keeps_unrelated_with_and_except_aliases(self):
        source = """def verify_required():
    return True

def main():
    try:
        with manager as resource:
            pass
    except RuntimeError as error:
        pass
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, [])

    def test_selftest_coverage_keeps_nested_async_with_target_in_nested_scope(self):
        source = """def verify_required():
    return True

def main():
    async def nested():
        async with manager as verify_required:
            verify_required()
    verify_required()
"""
        defined, missing = archive_scan.scanner_self_test_coverage(source)
        self.assertEqual(defined, ["verify_required"])
        self.assertEqual(missing, [])


if __name__ == "__main__":
    unittest.main()
