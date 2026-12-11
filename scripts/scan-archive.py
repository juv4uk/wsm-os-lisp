#!/usr/bin/env python3
"""Read-only inventory of archive debt. Heuristic findings stay :unverified."""
from __future__ import annotations
import ast
import json
import re
import fnmatch
import shlex
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEXT = {".md", ".lisp", ".py", ".sh", ".s", ".pas", ".pp", ".rs", ".c", ".h", ".toml", ".yml", ".yaml", ".json", ".scm", ".txt"}
SOURCE = {".s", ".pas", ".pp", ".lisp", ".rs", ".c", ".h"}
MARKER = re.compile(r"^\s*(?:\*+\s*)?(TODO|FIXME|HACK|XXX)\b", re.I)
DOC_LABEL = re.compile(
    r"^\s*(?:#{1,6}\s*)?(?:(?:[-*+]\s+)|(?:>\s*))?"
    r"(?:\[[ xX]\]\s*)?(?:\*\*)?(TODO|FIXME|HACK|XXX)\b(?:\*\*)?\s*:",
    re.I,
)

LINE_COMMENTS = {
    ".py": ("#",),
    ".sh": ("#",),
    ".toml": ("#",),
    ".yml": ("#",),
    ".yaml": ("#",),
    ".s": ("#", "//"),
    ".rs": ("//",),
    ".c": ("//",),
    ".h": ("//",),
    ".pas": ("//",),
    ".pp": ("//",),
    ".lisp": (";",),
    ".scm": (";",),
}
BLOCK_COMMENTS = {
    ".s": (("/*", "*/"),),
    ".rs": (("/*", "*/"),),
    ".c": (("/*", "*/"),),
    ".h": (("/*", "*/"),),
    ".pas": (("{", "}"), ("(*", "*)")),
    ".pp": (("{", "}"), ("(*", "*)")),
    ".lisp": (("#|", "|#"),),
    ".scm": (("#|", "|#"),),
    ".md": (("<!--", "-->"),),
    ".txt": (("<!--", "-->"),),
}


class ScanError(RuntimeError):
    pass


def git(*args):
    p = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
    if p.returncode:
        raise ScanError(f"git {' '.join(args)} exited {p.returncode}: {p.stderr.strip()[:400]}")
    return p.stdout


def read(rel):
    data = (ROOT / rel).read_bytes()
    return "" if b"\0" in data else data.decode("utf-8", errors="replace")



def source_documentation_names(rel, source_text):
    """Return file and declared Pascal unit identifiers for documentation lookup."""
    path = Path(rel)
    names = {path.name.casefold(), path.stem.casefold()}
    if path.suffix.lower() in {".pas", ".pp"}:
        unit = re.search(
            r"(?im)^\s*unit\s+([a-z_][a-z0-9_.]*)\s*;",
            source_text[:2048],
        )
        if unit:
            names.add(unit.group(1).casefold())
    return {name for name in names if name}


def is_documented_source(rel, source_text, docs):
    """Match a source only when its exact file/unit identifier occurs in docs."""
    names = source_documentation_names(rel, source_text)
    for doc in docs:
        folded = doc.casefold()
        for name in names:
            pattern = r"(?<![\w.])" + re.escape(name) + r"(?![\w.])"
            if re.search(pattern, folded):
                return True
    return False


def has_legacy_inventory_row(rel, legacy_doc):
    """Require an exact first-cell reference and a non-empty legacy reason."""
    rel = Path(rel).as_posix()
    basename = Path(rel).name
    for line in legacy_doc.splitlines():
        stripped = line.strip()
        if not stripped.startswith("|"):
            continue
        cells = [cell.strip() for cell in stripped.strip("|").split("|")]
        if len(cells) < 2:
            continue
        first_cell_refs = set(re.findall(r"\x60([^\x60]+)\x60", cells[0]))
        reason = cells[1].strip()
        if (
            (rel in first_cell_refs or basename in first_cell_refs)
            and reason
            and reason not in {"-", "—", "N/A", "n/a"}
        ):
            return True
    return False


def workflow_run_commands(workflow_text):
    """Extract command bodies from Actions run: keys, excluding trigger metadata."""
    lines = workflow_text.splitlines()
    commands = []
    index = 0
    block_indicators = {"|", "|-", "|+", ">", ">-", ">+"}
    while index < len(lines):
        match = re.match(r"^(\s*)run:\s*(.*)$", lines[index])
        if not match:
            index += 1
            continue
        base_indent = len(match.group(1))
        body = match.group(2).strip()
        if body and body not in block_indicators:
            commands.append(body)
            index += 1
            continue
        index += 1
        while index < len(lines):
            line = lines[index]
            indent = len(line) - len(line.lstrip())
            if line.strip() and indent <= base_indent:
                break
            commands.append(line)
            index += 1
    return "\n".join(commands)


def _unittest_discovery_matches(path, tokens):
    """Match direct files in unittest discover's start directory and filename pattern."""
    try:
        module_index = tokens.index("-m")
    except ValueError:
        return False
    if (
        module_index + 2 >= len(tokens)
        or tokens[module_index + 1] != "unittest"
        or tokens[module_index + 2] != "discover"
    ):
        return False

    start_directory = None
    pattern = None
    top_level_directory = None
    positional = []
    seen_options = set()
    value_options = {
        "-s": "start",
        "--start-directory": "start",
        "-p": "pattern",
        "--pattern": "pattern",
        "-t": "top",
        "--top-level-directory": "top",
        "-k": "keyword",
        "--keyword": "keyword",
        "--durations": "durations",
    }
    flag_options = {
        "-v", "--verbose", "-q", "--quiet", "-f", "--failfast",
        "-c", "--catch", "-b", "--buffer", "-l", "--locals",
    }

    index = module_index + 3
    while index < len(tokens):
        token = tokens[index]

        if token in flag_options:
            index += 1
            continue

        if token in value_options:
            kind = value_options[token]
            if kind in seen_options or index + 1 >= len(tokens):
                return False
            value = tokens[index + 1]
            if not value or value.startswith("-"):
                return False
            seen_options.add(kind)
            if kind == "start":
                start_directory = value
            elif kind == "pattern":
                pattern = value
            elif kind == "top":
                top_level_directory = value
            index += 2
            continue

        if token.startswith("--start-directory="):
            kind, value = "start", token.split("=", 1)[1]
        elif token.startswith("--pattern="):
            kind, value = "pattern", token.split("=", 1)[1]
        elif token.startswith("--top-level-directory="):
            kind, value = "top", token.split("=", 1)[1]
        elif token.startswith("-"):
            # Unknown discovery options are not parsed as positional paths.
            return False
        else:
            positional.append(token)
            if len(positional) > 3:
                return False
        if token.startswith("--start-directory=") or token.startswith("--pattern=") or token.startswith("--top-level-directory="):
            if kind in seen_options or not value:
                return False
            seen_options.add(kind)
            if kind == "start":
                start_directory = value
            elif kind == "pattern":
                pattern = value
            else:
                top_level_directory = value
        index += 1

    # Python's unittest CLI permits the same -s/-p/-t values positionally,
    # in that order. Mixing positional and option forms is ambiguous here.
    if positional:
        if seen_options or len(positional) > 3:
            return False
        start_directory = positional[0]
        if len(positional) > 1:
            pattern = positional[1]
        if len(positional) > 2:
            top_level_directory = positional[2]

    start_directory = start_directory or "."
    pattern = pattern or "test*.py"
    if not start_directory or not pattern:
        return False
    if top_level_directory is not None and not top_level_directory:
        return False

    try:
        relative = Path(path).relative_to(Path(start_directory))
    except ValueError:
        return False

    # Discovery selects filename patterns beneath its start directory. Keep
    # nested files unverified until package recursion/__init__.py is witnessed.
    return len(relative.parts) == 1 and fnmatch.fnmatchcase(relative.name, pattern)


def _execution_command_start(tokens, control_words):
    """Resolve only a small, explicit set of shell prefixes; unknown options fail closed."""
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token in control_words or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=.*$", token):
            index += 1
            continue

        if token in {"command", "exec"}:
            if token == "command" and index + 1 < len(tokens) and tokens[index + 1] in {"-v", "-V"}:
                return None
            index += 1
            continue

        if token == "env":
            index += 1
            while index < len(tokens):
                option = tokens[index]
                if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=.*$", option):
                    index += 1
                elif option in {"-i", "--ignore-environment", "-0", "--null"}:
                    index += 1
                elif option in {"-S", "--split-string"}:
                    if index + 1 >= len(tokens):
                        return None
                    try:
                        split_tokens = shlex.split(tokens[index + 1], posix=True)
                    except ValueError:
                        return None
                    if not split_tokens:
                        return None
                    tokens[index + 1:index + 2] = split_tokens
                    index += 1
                elif option in {"-u", "--unset", "-C", "--chdir"}:
                    if index + 1 >= len(tokens):
                        return None
                    index += 2
                elif option.startswith(("--unset=", "--chdir=")):
                    index += 1
                elif option.startswith("--split-string="):
                    try:
                        split_tokens = shlex.split(option.split("=", 1)[1], posix=True)
                    except ValueError:
                        return None
                    if not split_tokens:
                        return None
                    tokens[index:index + 1] = split_tokens
                elif option.startswith("-"):
                    return None
                else:
                    break
            continue

        if token == "timeout":
            index += 1
            # Support common simple timeout forms; unknown option shapes remain unverified.
            while index < len(tokens):
                option = tokens[index]
                if option == "--":
                    index += 1
                    break
                if option in {"-k", "--kill-after", "-s", "--signal"}:
                    if index + 1 >= len(tokens):
                        return None
                    index += 2
                elif option in {"--foreground", "--preserve-status", "--verbose", "-v"}:
                    index += 1
                elif option.startswith("-"):
                    return None
                else:
                    index += 1  # duration argument
                    break
            continue

        if token == "sudo":
            index += 1
            # Deliberately accept only no-option sudo; authorization/user options are unverified.
            if index < len(tokens) and tokens[index].startswith("-"):
                return None
            continue

        break

    return index if index < len(tokens) else None


def _unwrap_simple_execution_wrappers(tokens):
    """Unwrap only simple, explicit command wrappers; ambiguous options fail closed."""
    remaining = list(tokens)
    assignment = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$")
    duration = re.compile(r"^\d+(?:\.\d+)?[smhd]?$")

    # Bound nesting so malformed or adversarial command chains stay unverified.
    for _ in range(6):
        if not remaining:
            return None

        wrapper = Path(remaining[0]).name.casefold()
        args = remaining[1:]

        if wrapper == "env":
            index = 0
            while index < len(args) and assignment.fullmatch(args[index]):
                index += 1

            if index < len(args) and args[index] in {"-S", "--split-string"}:
                if index + 1 >= len(args):
                    return None
                split_operand = args[index + 1]
            elif index < len(args) and args[index].startswith("--split-string="):
                split_operand = args[index].split("=", 1)[1]
            else:
                if index >= len(args) or args[index].startswith("-"):
                    return None
                remaining = args[index:]
                continue

            # This is a command-witness parser, not a shell. Reject shell
            # expansion/operators; arguments outside the split operand are data,
            # not evidence that the named file itself was launched.
            if re.search(r"[#!/usr/bin/env python3
"""Read-only inventory of archive debt. Heuristic findings stay :unverified."""
from __future__ import annotations
import ast
import json
import re
import fnmatch
import shlex
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEXT = {".md", ".lisp", ".py", ".sh", ".s", ".pas", ".pp", ".rs", ".c", ".h", ".toml", ".yml", ".yaml", ".json", ".scm", ".txt"}
SOURCE = {".s", ".pas", ".pp", ".lisp", ".rs", ".c", ".h"}
MARKER = re.compile(r"^\s*(?:\*+\s*)?(TODO|FIXME|HACK|XXX)\b", re.I)
DOC_LABEL = re.compile(
    r"^\s*(?:#{1,6}\s*)?(?:(?:[-*+]\s+)|(?:>\s*))?"
    r"(?:\[[ xX]\]\s*)?(?:\*\*)?(TODO|FIXME|HACK|XXX)\b(?:\*\*)?\s*:",
    re.I,
)

LINE_COMMENTS = {
    ".py": ("#",),
    ".sh": ("#",),
    ".toml": ("#",),
    ".yml": ("#",),
    ".yaml": ("#",),
    ".s": ("#", "//"),
    ".rs": ("//",),
    ".c": ("//",),
    ".h": ("//",),
    ".pas": ("//",),
    ".pp": ("//",),
    ".lisp": (";",),
    ".scm": (";",),
}
BLOCK_COMMENTS = {
    ".s": (("/*", "*/"),),
    ".rs": (("/*", "*/"),),
    ".c": (("/*", "*/"),),
    ".h": (("/*", "*/"),),
    ".pas": (("{", "}"), ("(*", "*)")),
    ".pp": (("{", "}"), ("(*", "*)")),
    ".lisp": (("#|", "|#"),),
    ".scm": (("#|", "|#"),),
    ".md": (("<!--", "-->"),),
    ".txt": (("<!--", "-->"),),
}


class ScanError(RuntimeError):
    pass


def git(*args):
    p = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
    if p.returncode:
        raise ScanError(f"git {' '.join(args)} exited {p.returncode}: {p.stderr.strip()[:400]}")
    return p.stdout


def read(rel):
    data = (ROOT / rel).read_bytes()
    return "" if b"\0" in data else data.decode("utf-8", errors="replace")



def source_documentation_names(rel, source_text):
    """Return file and declared Pascal unit identifiers for documentation lookup."""
    path = Path(rel)
    names = {path.name.casefold(), path.stem.casefold()}
    if path.suffix.lower() in {".pas", ".pp"}:
        unit = re.search(
            r"(?im)^\s*unit\s+([a-z_][a-z0-9_.]*)\s*;",
            source_text[:2048],
        )
        if unit:
            names.add(unit.group(1).casefold())
    return {name for name in names if name}


def is_documented_source(rel, source_text, docs):
    """Match a source only when its exact file/unit identifier occurs in docs."""
    names = source_documentation_names(rel, source_text)
    for doc in docs:
        folded = doc.casefold()
        for name in names:
            pattern = r"(?<![\w.])" + re.escape(name) + r"(?![\w.])"
            if re.search(pattern, folded):
                return True
    return False


def has_legacy_inventory_row(rel, legacy_doc):
    """Require an exact first-cell reference and a non-empty legacy reason."""
    rel = Path(rel).as_posix()
    basename = Path(rel).name
    for line in legacy_doc.splitlines():
        stripped = line.strip()
        if not stripped.startswith("|"):
            continue
        cells = [cell.strip() for cell in stripped.strip("|").split("|")]
        if len(cells) < 2:
            continue
        first_cell_refs = set(re.findall(r"\x60([^\x60]+)\x60", cells[0]))
        reason = cells[1].strip()
        if (
            (rel in first_cell_refs or basename in first_cell_refs)
            and reason
            and reason not in {"-", "—", "N/A", "n/a"}
        ):
            return True
    return False


def workflow_run_commands(workflow_text):
    """Extract command bodies from Actions run: keys, excluding trigger metadata."""
    lines = workflow_text.splitlines()
    commands = []
    index = 0
    block_indicators = {"|", "|-", "|+", ">", ">-", ">+"}
    while index < len(lines):
        match = re.match(r"^(\s*)run:\s*(.*)$", lines[index])
        if not match:
            index += 1
            continue
        base_indent = len(match.group(1))
        body = match.group(2).strip()
        if body and body not in block_indicators:
            commands.append(body)
            index += 1
            continue
        index += 1
        while index < len(lines):
            line = lines[index]
            indent = len(line) - len(line.lstrip())
            if line.strip() and indent <= base_indent:
                break
            commands.append(line)
            index += 1
    return "\n".join(commands)


def _unittest_discovery_matches(path, tokens):
    """Match direct files in unittest discover's start directory and filename pattern."""
    try:
        module_index = tokens.index("-m")
    except ValueError:
        return False
    if (
        module_index + 2 >= len(tokens)
        or tokens[module_index + 1] != "unittest"
        or tokens[module_index + 2] != "discover"
    ):
        return False

    start_directory = None
    pattern = None
    top_level_directory = None
    positional = []
    seen_options = set()
    value_options = {
        "-s": "start",
        "--start-directory": "start",
        "-p": "pattern",
        "--pattern": "pattern",
        "-t": "top",
        "--top-level-directory": "top",
        "-k": "keyword",
        "--keyword": "keyword",
        "--durations": "durations",
    }
    flag_options = {
        "-v", "--verbose", "-q", "--quiet", "-f", "--failfast",
        "-c", "--catch", "-b", "--buffer", "-l", "--locals",
    }

    index = module_index + 3
    while index < len(tokens):
        token = tokens[index]

        if token in flag_options:
            index += 1
            continue

        if token in value_options:
            kind = value_options[token]
            if kind in seen_options or index + 1 >= len(tokens):
                return False
            value = tokens[index + 1]
            if not value or value.startswith("-"):
                return False
            seen_options.add(kind)
            if kind == "start":
                start_directory = value
            elif kind == "pattern":
                pattern = value
            elif kind == "top":
                top_level_directory = value
            index += 2
            continue

        if token.startswith("--start-directory="):
            kind, value = "start", token.split("=", 1)[1]
        elif token.startswith("--pattern="):
            kind, value = "pattern", token.split("=", 1)[1]
        elif token.startswith("--top-level-directory="):
            kind, value = "top", token.split("=", 1)[1]
        elif token.startswith("-"):
            # Unknown discovery options are not parsed as positional paths.
            return False
        else:
            positional.append(token)
            if len(positional) > 3:
                return False
        if token.startswith("--start-directory=") or token.startswith("--pattern=") or token.startswith("--top-level-directory="):
            if kind in seen_options or not value:
                return False
            seen_options.add(kind)
            if kind == "start":
                start_directory = value
            elif kind == "pattern":
                pattern = value
            else:
                top_level_directory = value
        index += 1

    # Python's unittest CLI permits the same -s/-p/-t values positionally,
    # in that order. Mixing positional and option forms is ambiguous here.
    if positional:
        if seen_options or len(positional) > 3:
            return False
        start_directory = positional[0]
        if len(positional) > 1:
            pattern = positional[1]
        if len(positional) > 2:
            top_level_directory = positional[2]

    start_directory = start_directory or "."
    pattern = pattern or "test*.py"
    if not start_directory or not pattern:
        return False
    if top_level_directory is not None and not top_level_directory:
        return False

    try:
        relative = Path(path).relative_to(Path(start_directory))
    except ValueError:
        return False

    # Discovery selects filename patterns beneath its start directory. Keep
    # nested files unverified until package recursion/__init__.py is witnessed.
    return len(relative.parts) == 1 and fnmatch.fnmatchcase(relative.name, pattern)


def _execution_command_start(tokens, control_words):
    """Resolve only a small, explicit set of shell prefixes; unknown options fail closed."""
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token in control_words or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=.*$", token):
            index += 1
            continue

        if token in {"command", "exec"}:
            if token == "command" and index + 1 < len(tokens) and tokens[index + 1] in {"-v", "-V"}:
                return None
            index += 1
            continue

        if token == "env":
            index += 1
            while index < len(tokens):
                option = tokens[index]
                if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=.*$", option):
                    index += 1
                elif option in {"-i", "--ignore-environment", "-0", "--null"}:
                    index += 1
                elif option in {"-S", "--split-string"}:
                    if index + 1 >= len(tokens):
                        return None
                    try:
                        split_tokens = shlex.split(tokens[index + 1], posix=True)
                    except ValueError:
                        return None
                    if not split_tokens:
                        return None
                    tokens[index + 1:index + 2] = split_tokens
                    index += 1
                elif option in {"-u", "--unset", "-C", "--chdir"}:
                    if index + 1 >= len(tokens):
                        return None
                    index += 2
                elif option.startswith(("--unset=", "--chdir=")):
                    index += 1
                elif option.startswith("--split-string="):
                    try:
                        split_tokens = shlex.split(option.split("=", 1)[1], posix=True)
                    except ValueError:
                        return None
                    if not split_tokens:
                        return None
                    tokens[index:index + 1] = split_tokens
                elif option.startswith("-"):
                    return None
                else:
                    break
            continue

        if token == "timeout":
            index += 1
            # Support common simple timeout forms; unknown option shapes remain unverified.
            while index < len(tokens):
                option = tokens[index]
                if option == "--":
                    index += 1
                    break
                if option in {"-k", "--kill-after", "-s", "--signal"}:
                    if index + 1 >= len(tokens):
                        return None
                    index += 2
                elif option in {"--foreground", "--preserve-status", "--verbose", "-v"}:
                    index += 1
                elif option.startswith("-"):
                    return None
                else:
                    index += 1  # duration argument
                    break
            continue

        if token == "sudo":
            index += 1
            # Deliberately accept only no-option sudo; authorization/user options are unverified.
            if index < len(tokens) and tokens[index].startswith("-"):
                return None
            continue

        break

    return index if index < len(tokens) else None


def _unwrap_simple_execution_wrappers(tokens):
    """Unwrap only simple, explicit command wrappers; ambiguous options fail closed."""
    remaining = list(tokens)
    assignment = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$")
    duration = re.compile(r"^\d+(?:\.\d+)?[smhd]?$")

    # Bound nesting so malformed or adversarial command chains stay unverified.
    for _ in range(6):
        if not remaining:
            return None

        wrapper = Path(remaining[0]).name.casefold()
        args = remaining[1:]

        if wrapper == "env":
            index = 0
            while index < len(args) and assignment.fullmatch(args[index]):
                index += 1

            if index < len(args) and args[index] in {"-S", "--split-string"}:
                if index + 1 >= len(args):
                    return None
                split_operand = args[index + 1]
            elif index < len(args) and args[index].startswith("--split-string="):
                split_operand = args[index].split("=", 1)[1]
            else:
                if index >= len(args) or args[index].startswith("-"):
                    return None
                remaining = args[index:]
                continue

;&|<>()]", split_operand):
                return None
            try:
                split_tokens = shlex.split(split_operand, posix=True)
            except ValueError:
                return None
            if not split_tokens:
                return None

            split_index = 0
            while split_index < len(split_tokens) and assignment.fullmatch(split_tokens[split_index]):
                split_index += 1
            if split_index >= len(split_tokens):
                return None

            remaining = split_tokens[split_index:]
            continue

        if wrapper == "timeout":
            if len(args) < 2 or not duration.fullmatch(args[0]):
                return None
            remaining = args[1:]
            continue

        if wrapper == "sudo":
            if args and args[0] == "--":
                args = args[1:]
            if not args or args[0].startswith("-"):
                return None
            remaining = args
            continue

        if wrapper == "command":
            if not args or args[0] in {"-v", "-V"}:
                return None
            if args[0] == "-p":
                args = args[1:]
            if not args or args[0].startswith("-"):
                return None
            remaining = args
            continue

        if wrapper == "exec":
            if not args or args[0].startswith("-"):
                return None
            remaining = args
            continue

        # The first non-wrapper token is the actual command.
        return remaining

    return None


def command_executes_path(path, commands):
    """Require a direct run-step invocation or a conservatively unwrapped command."""
    path = Path(path).as_posix()
    non_execution = {
        "echo", "printf", "cat", "grep", "rg", "sed", "awk", "sha256sum",
        "cp", "mv", "mkdir", "rm", "ls", "pwd", "find", "head", "tail",
        "test", "[", "[[", "type", "which", "stat", "readlink", "realpath",
    }
    control_words = {"if", "then", "elif", "else", "!", "do", "done"}
    wrappers = {
        "python", "python2", "python3", "python3.10", "python3.11", "python3.12",
        "pypy", "pypy3", "bash", "sh", "dash", "pytest", "py.test", "node",
        "ruby", "perl", "fpc", "ppcx64", ".", "source",
    }

    for line in commands.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        try:
            lexer = shlex.shlex(stripped, posix=True, punctuation_chars=";&|")
            lexer.whitespace_split = True
            lexer.commenters = "#"
            segments = []
            current = []
            for token in lexer:
                if token and all(char in ";&|" for char in token):
                    if current:
                        segments.append(current)
                        current = []
                else:
                    current.append(token)
            if current:
                segments.append(current)
        except ValueError:
            continue

        for tokens in segments:
            start = 0
            while start < len(tokens) and (
                tokens[start] in control_words
                or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=.*$", tokens[start])
            ):
                start += 1
            if start >= len(tokens):
                continue

            command_tokens = _unwrap_simple_execution_wrappers(tokens[start:])
            if not command_tokens:
                continue

            command_token = command_tokens[0]
            command = command_token.casefold() if command_token in {".", "source"} else Path(command_token).name.casefold()
            if command in non_execution:
                continue

            args = command_tokens[1:]

            # POSIX dot and Bash source are shell builtins. They count
            # only when invoked directly in the run block; env/timeout/
            # sudo cannot launch these builtins as external commands.
            if command_token in {".", "source"}:
                if Path(tokens[start]).name.casefold() not in {".", "source"}:
                    continue
                if args:
                    sourced_path = args[0]
                    while sourced_path.startswith("./"):
                        sourced_path = sourced_path[2:]
                    sourced_path = sourced_path.replace("\\\\", "/")
                    if sourced_path == path:
                        return True
                continue

            # Inline shell/interpreter programs receive paths as data, not as
            # evidence that the named path itself was launched.
            shell_wrappers = {"bash", "sh", "dash"}
            python_wrappers = {
                "python", "python2", "python3", "python3.10", "python3.11",
                "python3.12", "pypy", "pypy3",
            }
            if command in shell_wrappers and any(
                arg == "-c" or (
                    arg.startswith("-") and not arg.startswith("--") and "c" in arg[1:]
                )
                for arg in args
            ):
                continue
            if command in python_wrappers and "-c" in args:
                continue
            if command in {"node", "ruby", "perl"} and any(
                arg in {"-e", "--eval"} for arg in args
            ):
                continue

            if command in wrappers and _unittest_discovery_matches(path, command_tokens):
                return True

            executable = command_token
            while executable.startswith("./"):
                executable = executable[2:]
            executable = executable.replace("\\\\", "/")
            if executable == path:
                return True
            if command in wrappers:
                normalized_args = []
                for token in args:
                    value = token
                    while value.startswith("./"):
                        value = value[2:]
                    normalized_args.append(value.replace("\\\\", "/"))
                if path in normalized_args:
                    return True

    return False

def classify_test_wiring(test_paths, run_commands, legacy_doc):
    """Separate directly executed, explicitly legacy, and still-unverified tests."""
    wired_tests = []
    legacy_tests = []
    test_candidates = []
    for path in test_paths:
        wired = command_executes_path(path, run_commands)
        legacy = has_legacy_inventory_row(path, legacy_doc)
        if wired and legacy:
            raise ScanError(
                f"{path} is both directly invoked by a workflow run command and marked legacy"
            )
        if wired:
            wired_tests.append({
                "kind": "test-wiring",
                "status": ":verified-workflow-run",
                "path": path,
                "evidence": "exact path occurs in a GitHub Actions run: command",
            })
        elif legacy:
            legacy_tests.append({
                "kind": "test-wiring-disposition",
                "status": ":verified-legacy",
                "path": path,
                "source": "docs/LEGACY-PRE-ADR004-SCRIPTS.md",
            })
        else:
            test_candidates.append({
                "kind": "test-wiring",
                "status": ":unverified",
                "path": path,
                "reason": "not invoked in a workflow run: command and no exact legacy inventory row; indirect invocation may exist",
            })
    return wired_tests, legacy_tests, test_candidates


def scanner_self_test_coverage(source_text):
    """Return top-level verify_* helpers not proven to execute from main()."""
    try:
        module = ast.parse(source_text)
    except SyntaxError as exc:
        raise ScanError(
            f"cannot parse scanner source for self-test coverage: {exc}"
        ) from exc

    functions = [
        node for node in module.body
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
    ]
    verify_functions = [
        node for node in functions if node.name.startswith("verify_")
    ]
    if any(isinstance(node, ast.AsyncFunctionDef) for node in verify_functions):
        raise ScanError("async verify_* self-tests are unsupported")
    defined = {node.name for node in verify_functions}

    mains = [node for node in functions if node.name == "main"]
    if len(mains) != 1:
        raise ScanError(
            f"expected exactly one top-level main(); found {len(mains)}"
        )
    main_node = mains[0]
    if isinstance(main_node, ast.AsyncFunctionDef):
        raise ScanError("async main() is unsupported by the self-test wiring checker")
    if not defined:
        raise ScanError("no top-level verify_* self-test functions were found")

    class MainBindingsAndCalls(ast.NodeVisitor):
        def __init__(self, verifier_names):
            self.verifier_names = verifier_names
            self.calls = set()
            self.shadowed = set()
            self.record_calls = True

        def _visit_binding_only(self, statements):
            previous = self.record_calls
            self.record_calls = False
            terminated = self._visit_block(statements)
            self.record_calls = previous
            return terminated

        def _visit_block(self, statements):
            for statement in statements:
                if isinstance(statement, ast.Return):
                    if statement.value is not None:
                        self.visit(statement.value)
                    return True
                if isinstance(statement, ast.Raise):
                    if statement.exc is not None:
                        self.visit(statement.exc)
                    if statement.cause is not None:
                        self.visit(statement.cause)
                    return True
                if self.visit(statement) is True:
                    return True
            return False

        @staticmethod
        def _constant_truth(node):
            if isinstance(node, ast.Constant):
                return bool(node.value)
            if (
                isinstance(node, ast.UnaryOp)
                and isinstance(node.op, ast.Not)
                and isinstance(node.operand, ast.Constant)
            ):
                return not bool(node.operand.value)
            return None

        @staticmethod
        def _known_nonempty_iterable(node):
            if isinstance(node, (ast.List, ast.Tuple, ast.Set)):
                return bool(node.elts)
            if isinstance(node, ast.Constant) and isinstance(node.value, (str, bytes)):
                return bool(node.value)
            if (
                isinstance(node, ast.Call)
                and isinstance(node.func, ast.Name)
                and node.func.id == "range"
                and not node.keywords
                and 1 <= len(node.args) <= 3
                and all(
                    isinstance(arg, ast.Constant)
                    and isinstance(arg.value, int)
                    and not isinstance(arg.value, bool)
                    for arg in node.args
                )
            ):
                try:
                    return bool(range(*(arg.value for arg in node.args)))
                except (TypeError, ValueError):
                    return None
            return None

        def visit_FunctionDef(self, node):
            if node is main_node:
                arguments = (
                    list(node.args.posonlyargs)
                    + list(node.args.args)
                    + list(node.args.kwonlyargs)
                )
                if node.args.vararg is not None:
                    arguments.append(node.args.vararg)
                if node.args.kwarg is not None:
                    arguments.append(node.args.kwarg)
                for argument in arguments:
                    if argument.arg in self.verifier_names:
                        self.shadowed.add(argument.arg)
                return self._visit_block(node.body)

            if node.name in self.verifier_names:
                self.shadowed.add(node.name)
            # Defaults, annotations and decorators execute at definition time;
            # a nested function's body is a dormant lexical scope.
            body_ids = {id(statement) for statement in node.body}
            for child in ast.iter_child_nodes(node):
                if id(child) not in body_ids:
                    self.visit(child)
            return False

        def visit_AsyncFunctionDef(self, node):
            if node is main_node:
                arguments = (
                    list(node.args.posonlyargs)
                    + list(node.args.args)
                    + list(node.args.kwonlyargs)
                )
                if node.args.vararg is not None:
                    arguments.append(node.args.vararg)
                if node.args.kwarg is not None:
                    arguments.append(node.args.kwarg)
                for argument in arguments:
                    if argument.arg in self.verifier_names:
                        self.shadowed.add(argument.arg)
                return self._visit_block(node.body)

            if node.name in self.verifier_names:
                self.shadowed.add(node.name)
            body_ids = {id(statement) for statement in node.body}
            for child in ast.iter_child_nodes(node):
                if id(child) not in body_ids:
                    self.visit(child)
            return False

        def visit_Lambda(self, node):
            # Defaults execute when the lambda is created; its body is deferred.
            for default in list(node.args.defaults) + [
                value for value in node.args.kw_defaults if value is not None
            ]:
                self.visit(default)

        def visit_ClassDef(self, node):
            if node.name in self.verifier_names:
                self.shadowed.add(node.name)
            # Class-body names belong to the class namespace, not main().
            for decorator in node.decorator_list:
                self.visit(decorator)
            for base in node.bases:
                self.visit(base)
            for keyword in node.keywords:
                self.visit(keyword.value)
            return False

        def visit_Name(self, node):
            if (
                isinstance(node.ctx, (ast.Store, ast.Del))
                and node.id in self.verifier_names
            ):
                self.shadowed.add(node.id)

        def visit_Import(self, node):
            for alias in node.names:
                bound = alias.asname or alias.name.split(".", 1)[0]
                if bound in self.verifier_names:
                    self.shadowed.add(bound)

        def visit_ImportFrom(self, node):
            for alias in node.names:
                if alias.name == "*":
                    # Unknown star imports may replace any verifier binding.
                    self.shadowed.update(self.verifier_names)
                    continue
                bound = alias.asname or alias.name
                if bound in self.verifier_names:
                    self.shadowed.add(bound)

        def visit_ExceptHandler(self, node):
            if node.name in self.verifier_names:
                self.shadowed.add(node.name)
            if node.type is not None:
                self.visit(node.type)
            self._visit_binding_only(node.body)
            return False

        def visit_Global(self, node):
            self.shadowed.update(set(node.names) & self.verifier_names)

        def visit_Nonlocal(self, node):
            self.shadowed.update(set(node.names) & self.verifier_names)

        def visit_Call(self, node):
            if (
                self.record_calls
                and isinstance(node.func, ast.Name)
                and node.func.id.startswith("verify_")
            ):
                self.calls.add(node.func.id)
            self.generic_visit(node)

        def visit_If(self, node):
            # The condition always evaluates, but only literal truth values
            # establish which branch is guaranteed to run.
            self.visit(node.test)
            truth = self._constant_truth(node.test)
            if truth is True:
                return self._visit_block(node.body)
            if truth is False:
                return self._visit_block(node.orelse)
            body_terminates = self._visit_binding_only(node.body)
            else_terminates = self._visit_binding_only(node.orelse)
            return body_terminates and bool(node.orelse) and else_terminates

        def visit_For(self, node):
            self.visit(node.iter)
            # A for-target is a function-local binding even if the iterable
            # is empty and the target is never assigned at runtime.
            self.visit(node.target)
            nonempty = self._known_nonempty_iterable(node.iter)
            if nonempty is False:
                return self._visit_block(node.orelse)
            if nonempty is True:
                return self._visit_block(node.body)
            self._visit_binding_only(node.body)
            self._visit_binding_only(node.orelse)
            return False

        def visit_AsyncFor(self, node):
            self.visit(node.iter)
            # Async iteration may bind its target, but cardinality is not
            # statically proven; the body is binding-only and never evidence.
            self.visit(node.target)
            self._visit_binding_only(node.body)
            self._visit_binding_only(node.orelse)
            return False

        def visit_While(self, node):
            self.visit(node.test)
            truth = self._constant_truth(node.test)
            if truth is True:
                return self._visit_block(node.body)
            if truth is False:
                return self._visit_block(node.orelse)
            self._visit_binding_only(node.body)
            self._visit_binding_only(node.orelse)
            return False

        def visit_Try(self, node):
            self._visit_block(node.body)
            for handler in node.handlers:
                self.visit(handler)
            self._visit_binding_only(node.orelse)
            return self._visit_block(node.finalbody)

        def _visit_with_items(self, items, body):
            for index, item in enumerate(items):
                if index == 0:
                    # The first context expression is evaluated before any
                    # __enter__/__aenter__ call can fail.
                    self.visit(item.context_expr)
                else:
                    # A previous manager's enter may fail before this
                    # expression is reached. Still inspect outer-scope
                    # bindings, but do not count calls as execution witnesses.
                    self._visit_binding_only([ast.Expr(value=item.context_expr)])
                if item.optional_vars is not None:
                    self.visit(item.optional_vars)
            # __enter__/__aenter__ may raise before any body statement runs.
            self._visit_binding_only(body)
            return False

        def visit_With(self, node):
            return self._visit_with_items(node.items, node.body)

        def visit_AsyncWith(self, node):
            return self._visit_with_items(node.items, node.body)

        def _visit_comprehension_walrus_bindings(self, node):
            class WalrusTargets(ast.NodeVisitor):
                def __init__(self, verifier_names, shadowed):
                    self.verifier_names = verifier_names
                    self.shadowed = shadowed

                def visit_NamedExpr(self, expression):
                    if (
                        isinstance(expression.target, ast.Name)
                        and expression.target.id in self.verifier_names
                    ):
                        self.shadowed.add(expression.target.id)
                    self.visit(expression.value)

                def visit_Lambda(self, expression):
                    # Lambda bodies and local bindings belong to a deferred scope.
                    for default in list(expression.args.defaults) + [
                        value for value in expression.args.kw_defaults
                        if value is not None
                    ]:
                        self.visit(default)

                def visit_FunctionDef(self, expression):
                    return

                def visit_AsyncFunctionDef(self, expression):
                    return

            visitor = WalrusTargets(self.verifier_names, self.shadowed)
            roots = []
            if isinstance(node, ast.DictComp):
                roots.extend([node.key, node.value])
            else:
                roots.append(node.elt)
            for generator in node.generators:
                roots.append(generator.iter)
                roots.extend(generator.ifs)
            for expression in roots:
                visitor.visit(expression)

        def _visit_comprehension(self, node):
            # The outermost iterable is evaluated immediately in the enclosing
            # scope, even for a generator expression. Calls there are real
            # execution witnesses. Targets, filters, nested iterables and the
            # element/key/value belong to zero-or-more iterations and are not.
            self._visit_comprehension_walrus_bindings(node)
            if node.generators:
                self.visit(node.generators[0].iter)

        def visit_ListComp(self, node):
            self._visit_comprehension(node)

        def visit_SetComp(self, node):
            self._visit_comprehension(node)

        def visit_DictComp(self, node):
            self._visit_comprehension(node)

        def visit_GeneratorExp(self, node):
            self._visit_comprehension(node)

        @staticmethod
        def _literal_truthiness(expression):
            try:
                return bool(ast.literal_eval(expression))
            except (ValueError, TypeError, SyntaxError):
                return None

        def visit_BoolOp(self, node):
            values = list(node.values)
            for index, value in enumerate(values):
                self.visit(value)
                if index == len(values) - 1:
                    return
                truth = self._literal_truthiness(value)
                if truth is None:
                    self._visit_binding_only(values[index + 1:])
                    return
                if isinstance(node.op, ast.And) and not truth:
                    # Later operands are definitely skipped, but assignments
                    # in their AST still bind function-local names.
                    self._visit_binding_only(values[index + 1:])
                    return
                if isinstance(node.op, ast.Or) and truth:
                    self._visit_binding_only(values[index + 1:])
                    return

        def visit_IfExp(self, node):
            self.visit(node.test)
            truth = self._literal_truthiness(node.test)
            if truth is True:
                self.visit(node.body)
                self._visit_binding_only([node.orelse])
            elif truth is False:
                self._visit_binding_only([node.body])
                self.visit(node.orelse)
            else:
                self._visit_binding_only([node.body, node.orelse])

        def visit_Compare(self, node):
            self.visit(node.left)
            if not node.comparators:
                return
            # The first comparator is always evaluated; later chained
            # comparators are short-circuited after a false comparison.
            self.visit(node.comparators[0])
            if len(node.comparators) > 1:
                self._visit_binding_only(node.comparators[1:])

        def visit_Assert(self, node):
            self.visit(node.test)
            if node.msg is not None:
                # Assertion messages are evaluated only when the test is false.
                self._visit_binding_only([node.msg])

        def visit_MatchAs(self, node):
            if node.name in self.verifier_names:
                self.shadowed.add(node.name)
            if node.pattern is not None:
                self.visit(node.pattern)

        def visit_MatchStar(self, node):
            if node.name in self.verifier_names:
                self.shadowed.add(node.name)

        def visit_MatchMapping(self, node):
            if node.rest in self.verifier_names:
                self.shadowed.add(node.rest)
            self.generic_visit(node)

        def visit_Match(self, node):
            self.visit(node.subject)
            for case in node.cases:
                # Pattern captures are local bindings even when the case is
                # not selected; case bodies are conditional and not evidence.
                self.visit(case.pattern)
                self._visit_binding_only(case.body)
            return False

    visitor = MainBindingsAndCalls(defined)
    visitor.visit(main_node)
    undefined = sorted(visitor.calls - defined - visitor.shadowed)
    if undefined:
        raise ScanError(
            "main() invokes undefined verify_* function(s): "
            + ", ".join(undefined)
        )
    executed = visitor.calls & defined - visitor.shadowed
    return sorted(defined), sorted(defined - executed)


def check_main_self_test_coverage():
    """Fail closed if any scanner verify_* function is not run by main()."""
    source_text = Path(__file__).read_text(encoding="utf-8")
    defined, missing = scanner_self_test_coverage(source_text)
    if missing:
        raise ScanError(
            "scanner self-tests not called from main(): " + ", ".join(missing)
        )
    count = len(defined)
    print(f"ARCHIVE-SCANNER-SELFTEST-COVERAGE-PASS: {count}/{count}")


def verify_test_wiring_classifier():
    """Prove trigger paths, comments and prose are not execution witnesses."""
    workflow = """on:
  push:
    paths:
      - "tests/path-only.py"
      - "tests/test-discovered.py"
jobs:
  verify:
    steps:
      - name: Run tests
        run: |
          python3 tests/test-active.py
          python3 -m unittest discover -s tests -p 'test-discovered.py'
          bash scripts/test-wired.sh
          # python3 tests/commented.py
          echo "python3 tests/echo.py"
          test -f tests/probe-exists.py
          [[ -f tests/probe-brackets.py ]]
          if test -e tests/probe-if.py; then echo present; fi
          command -v tests/probe-command.py
"""
    legacy_doc = (
        "| Script | Legacy reason | Successor |\n"
        "|---|---|---|\n"
        "| \x60test-repl-serial.py\x60 | old REPL runtime | — (історія) |\n"
        "| \x60old-runner.sh\x60 | mentions \x60test-active.py\x60 in a later cell | — |\n"
    )
    paths = [
        "scripts/test-repl-serial.py",
        "tests/path-only.py",
        "tests/test-active.py",
        "tests/test-discovered.py",
        "scripts/test-wired.sh",
        "tests/commented.py",
        "tests/echo.py",
        "tests/probe-exists.py",
        "tests/probe-brackets.py",
        "tests/probe-if.py",
        "tests/probe-command.py",
    ]
    commands = workflow_run_commands(workflow)
    wired, legacy, candidates = classify_test_wiring(paths, commands, legacy_doc)
    wired_paths = [item["path"] for item in wired]
    legacy_paths = [item["path"] for item in legacy]
    candidate_paths = [item["path"] for item in candidates]
    if wired_paths != ["tests/test-active.py", "tests/test-discovered.py", "scripts/test-wired.sh"]:
        raise ScanError(f"workflow execution fixture mismatch: {wired_paths!r}")
    if legacy_paths != ["scripts/test-repl-serial.py"]:
        raise ScanError(f"legacy test disposition fixture mismatch: {legacy_paths!r}")
    if candidate_paths != ["tests/path-only.py", "tests/commented.py", "tests/echo.py", "tests/probe-exists.py", "tests/probe-brackets.py", "tests/probe-if.py", "tests/probe-command.py"]:
        raise ScanError(f"unverified test fixture mismatch: {candidate_paths!r}")
    print("ARCHIVE-SCANNER-WORKFLOW-WIRING-TESTS-PASS: 7/7")


def comment_segments(rel, source):
    """Yield (line number, comment text) without treating quoted strings as comments."""
    suffix = Path(rel).suffix.lower()
    line_tokens = LINE_COMMENTS.get(suffix, ())
    block_tokens = BLOCK_COMMENTS.get(suffix, ())
    quote_chars = ('"',) if suffix in {".lisp", ".scm"} else ("'", '"')
    block_end = None
    quote = None
    triple_quote = False

    for line_number, line in enumerate(source.splitlines(), 1):
        i = 0
        while i < len(line):
            if block_end is not None:
                end = line.find(block_end, i)
                if end < 0:
                    yield line_number, line[i:]
                    break
                yield line_number, line[i:end]
                i = end + len(block_end)
                block_end = None
                continue

            if quote is not None:
                close = quote * 3 if triple_quote else quote
                if line.startswith(close, i):
                    i += len(close)
                    quote = None
                    triple_quote = False
                    continue
                if not triple_quote and line[i] == "\\":
                    i += 2
                else:
                    i += 1
                continue

            block_start = next(((start, end) for start, end in block_tokens if line.startswith(start, i)), None)
            if block_start is not None:
                start, block_end = block_start
                i += len(start)
                continue

            line_token = next((token for token in line_tokens if line.startswith(token, i)), None)
            if line_token is not None:
                yield line_number, line[i + len(line_token):]
                break

            if line.startswith('"""', i) or line.startswith("'''", i):
                quote = line[i]
                triple_quote = True
                i += 3
                continue
            if line[i] in quote_chars:
                quote = line[i]
                i += 1
                continue
            i += 1
        if quote is not None and not triple_quote:
            quote = None


def scan_markers(rel, source):
    """Find explicit issue markers in comments and standalone documentation labels."""
    if Path(rel).as_posix() == "scripts/scan-archive.py":
        return []

    suffix = Path(rel).suffix.lower()
    findings = []

    comment_markers = set()
    for line_number, comment in comment_segments(rel, source):
        match = MARKER.match(comment)
        if match:
            marker = match.group(1).upper()
            comment_markers.add((line_number, marker))
            findings.append({
                "kind": "todo-marker",
                "status": ":unverified",
                "path": rel,
                "line": line_number,
                "marker": marker,
                "excerpt": comment.strip()[:160],
            })

    if suffix in {".md", ".txt"}:
        fence = None
        for line_number, line in enumerate(source.splitlines(), 1):
            fence_match = re.match(r"^ {0,3}(`{3,}|~{3,})", line)
            if fence is not None:
                if (
                    fence_match
                    and fence_match.group(1)[0] == fence[0]
                    and len(fence_match.group(1)) >= len(fence)
                ):
                    fence = None
                continue
            if fence_match:
                fence = fence_match.group(1)
                continue

            match = DOC_LABEL.match(line)
            if match:
                marker = match.group(1).upper()
                if (line_number, marker) in comment_markers:
                    continue
                findings.append({
                    "kind": "todo-marker",
                    "status": ":unverified",
                    "path": rel,
                    "line": line_number,
                    "marker": marker,
                    "excerpt": line.strip()[:160],
                })

    findings.sort(key=lambda item: item["line"])
    return findings


def verify_marker_parser():
    """Run regression fixtures before every archive inventory."""
    fixtures = [
        ("sample.py", "# TODO: issue marker\n", ["TODO"]),
        ("sample.rs", "// FIXME: bounds check\n", ["FIXME"]),
        ("sample.c", "/* HACK: temporary\n * XXX: still inside the comment\n */\n", ["HACK", "XXX"]),
        ("sample.pas", "{ TODO: Pascal comment }\n(* FIXME: second comment *)\n", ["TODO", "FIXME"]),
        ("sample.lisp", "; HACK: Lisp comment\n#| XXX: Lisp block comment |#\n", ["HACK", "XXX"]),
        ("sample.lisp", "'(car foo) ; TODO: after Lisp reader quote\n", ["TODO"]),
        ("sample.lisp", '(print "; TODO: inside Lisp string")\n', []),
        ("sample.md", "<!-- FIXME: HTML comment -->\n", ["FIXME"]),
        ("sample.md", "- TODO: explicit documentation label\n", ["TODO"]),
        ("sample.md", "TODO: standalone documentation label\n", ["TODO"]),
        ("sample.md", "This paragraph merely mentions TODO and FIXME.\n", []),
        ("sample.md", "A sentence mentions TODO: mid-line, not a label.\n", []),
        ("sample.md", "```text\nTODO: a code example, not an issue\n```\n", []),
        ("sample.md", "~~~markdown\n- FIXME: an example inside a tilde fence\n~~~\n", []),
        ("sample.md", "```text\nTODO: nested fence marker\n~~~\nFIXME: still inside outer fence\n```\n", []),
        ("sample.py", 'value = "# TODO inside a string literal"\n', []),
        ("sample.py", 'doc = """\n# TODO inside a docstring\n"""\n', []),
        ("sample.yml", "title: TODO: this is a plain value\n", []),
    ]
    for rel, source, expected in fixtures:
        actual = [item["marker"] for item in scan_markers(rel, source)]
        if actual != expected:
            raise ScanError(
                f"marker parser regression for {rel}: expected {expected!r}, got {actual!r}"
            )
    print(f"ARCHIVE-SCANNER-MARKER-TESTS-PASS: {len(fixtures)}/{len(fixtures)}")


def verify_env_split_string_execution():
    """Exercise literal env split strings and fail closed on shell/data ambiguity."""
    commands = """env -S 'CI=1 python3 tests/test-env-short.py'
env --split-string='python3 tests/test-env-long.py'
env -S 'bash scripts/test-env-shell.sh'
env -S 'CI=1 python3 "tests/test-env-space path.py"'
env -S 'test -f tests/probe-env-test.py'
env --split-string='command -v tests/probe-env-command.py'
env -S 'python3 -c code tests/probe-env-inline.py'
env -S 'python3 "tests/test-malformed.py'
env -S 'ONLY_ASSIGNMENT=1'
env -S 'python3 $SCRIPT' tests/probe-env-trailing-variable.py
env -S 'python3 $(printf script.py)' tests/probe-env-trailing-substitution.py
env -S 'python3 \`printf script.py\`' tests/probe-env-trailing-backtick.py
env -S 'python3 tests/probe-env-operator.py; echo ignored'
"""
    paths = [
        "tests/test-env-short.py",
        "tests/test-env-long.py",
        "scripts/test-env-shell.sh",
        "tests/test-env-space path.py",
        "tests/probe-env-test.py",
        "tests/probe-env-command.py",
        "tests/probe-env-inline.py",
        "tests/test-malformed.py",
        "tests/probe-commandless.py",
        "tests/probe-env-trailing-variable.py",
        "tests/probe-env-trailing-substitution.py",
        "tests/probe-env-trailing-backtick.py",
        "tests/probe-env-operator.py",
    ]
    wired, legacy, candidates = classify_test_wiring(paths, commands, "")
    wired_paths = [item["path"] for item in wired]
    candidate_paths = [item["path"] for item in candidates]
    if wired_paths != paths[:4]:
        raise ScanError(f"env split-string positive fixture mismatch: {wired_paths!r}")
    if legacy:
        raise ScanError(f"unexpected legacy env split-string findings: {legacy!r}")
    if candidate_paths != paths[4:]:
        raise ScanError(f"env split-string fail-closed fixture mismatch: {candidate_paths!r}")
    print("ARCHIVE-SCANNER-ENV-SPLIT-TESTS-PASS: 13/13")


def uncovered_verify_functions(source: str) -> list[str]:
    """Expose the missing set from the single strict main() coverage checker."""
    _, missing = scanner_self_test_coverage(source)
    return missing


def verify_main_selftest_coverage() -> None:
    """Fail closed if any top-level verify_* self-test is not called by main()."""
    source = Path(__file__).read_text(encoding="utf-8")
    missing = uncovered_verify_functions(source)
    if missing:
        raise ScanError(
            "main() does not directly invoke verify_* self-test(s): "
            + ", ".join(missing)
        )
    tree = ast.parse(source)
    count = sum(
        1 for node in tree.body
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
        and node.name.startswith("verify_")
    )
    print(f"ARCHIVE-SCANNER-VERIFY-COVERAGE-PASS: {count}/{count} verify_* function(s) called by main()")


def verify_source_dot_execution():
    """Recognize exact direct source/dot invocations without transitive inference."""
    commands = """ . scripts/test-dot.sh
source scripts/test-source.sh
source scripts/test-helper.sh
# source scripts/test-commented.sh
echo "source scripts/test-echo.sh"
bash -c 'source scripts/test-inline.sh'
"""
    paths = [
        "scripts/test-dot.sh",
        "scripts/test-source.sh",
        "scripts/test-helper.sh",
        "scripts/test-commented.sh",
        "scripts/test-echo.sh",
        "scripts/test-inline.sh",
        "tests/test-transitive.py",
    ]
    wired, legacy, candidates = classify_test_wiring(paths, commands, "")
    wired_paths = [item["path"] for item in wired]
    candidate_paths = [item["path"] for item in candidates]
    if wired_paths != [
        "scripts/test-dot.sh",
        "scripts/test-source.sh",
        "scripts/test-helper.sh",
    ]:
        raise ScanError(f"source/dot execution fixture mismatch: {wired_paths!r}")
    if legacy:
        raise ScanError(f"unexpected legacy source/dot findings: {legacy!r}")
    if candidate_paths != paths[3:]:
        raise ScanError(f"transitive source inference mismatch: {candidate_paths!r}")
    print("ARCHIVE-SCANNER-SOURCE-DOT-TESTS-PASS: 7/7")


def verify_inline_probe_wiring():
    """Do not treat paths supplied to inline shell/interpreter snippets as execution."""
    workflow = """jobs:
  inspect:
    steps:
      - name: Probe through inline wrappers
        run: |
          sh -c 'test -f tests/probe-shell.py' tests/probe-shell.py
          bash -c 'command -v tests/probe-path.py' tests/probe-path.py
          python3 -c "from pathlib import Path; Path('tests/probe-python.py').exists()" tests/probe-python.py
          node -e "require('fs').existsSync('tests/probe-node.js')" tests/probe-node.js
          ruby -e "File.exist?('scripts/probe-ruby.rb')" scripts/probe-ruby.rb
          perl -e "if (-e 'scripts/probe-perl.pl') { }" scripts/probe-perl.pl
          python3 tests/test-direct.py
          bash scripts/test-direct.sh
"""
    commands = workflow_run_commands(workflow)
    probe_paths = [
        "tests/probe-shell.py",
        "tests/probe-path.py",
        "tests/probe-python.py",
        "tests/probe-node.js",
        "scripts/probe-ruby.rb",
        "scripts/probe-perl.pl",
    ]
    direct_paths = ["tests/test-direct.py", "scripts/test-direct.sh"]
    for path in probe_paths:
        if command_executes_path(path, commands):
            raise ScanError(f"inline probe was misclassified as execution: {path}")
    for path in direct_paths:
        if not command_executes_path(path, commands):
            raise ScanError(f"direct test invocation was missed: {path}")
    print("ARCHIVE-SCANNER-INLINE-PROBE-TESTS-PASS: 8/8")


def main():
    check_main_self_test_coverage()
    verify_marker_parser()
    verify_test_wiring_classifier()
    verify_inline_probe_wiring()
    verify_source_dot_execution()
    verify_env_split_string_execution()
    verify_main_selftest_coverage()

    paths = [x for x in git("ls-files", "-z").split("\0") if x and not x.startswith(("external/", "artifacts/", "target/"))]
    todos = []
    for rel in paths:
        if Path(rel).suffix.lower() not in TEXT:
            continue
        todos.extend(scan_markers(rel, read(rel)))

    docs = [read(p).casefold() for p in paths if p.startswith("docs/") and p.lower().endswith(".md")]
    doc_candidates = []
    for rel in paths:
        if rel.startswith("src/") and Path(rel).suffix.lower() in SOURCE:
            if not is_documented_source(rel, read(rel), docs):
                doc_candidates.append({
                    "kind": "documentation-reference",
                    "status": ":unverified",
                    "path": rel,
                    "reason": "source basename or declared Pascal unit absent from docs/*.md; review manually",
                })

    modules = subprocess.run(
        ["git", "-C", str(ROOT), "config", "-f", ".gitmodules", "--get-regexp", r"^submodule\..*\.path$"],
        capture_output=True,
        text=True,
    )
    if modules.returncode not in (0, 1):
        raise ScanError("cannot parse .gitmodules: " + modules.stderr.strip())
    configured = {line.split(None, 1)[1] for line in modules.stdout.splitlines() if len(line.split(None, 1)) == 2}
    actual = {}
    for line in git("ls-tree", "-r", "HEAD").splitlines():
        left, sep, path = line.partition("\t")
        fields = left.split()
        if sep and len(fields) == 3 and fields[0] == "160000" and fields[1] == "commit":
            actual[path] = fields[2]

    pin_errors = []
    pin_findings = []
    for path in sorted(configured - set(actual)):
        pin_errors.append(f".gitmodules declares {path} without a HEAD gitlink")
    for path in sorted(set(actual) - configured):
        pin_errors.append(f"HEAD gitlink {path} is not declared in .gitmodules")
    for path, sha in sorted(actual.items()):
        manifest = f"refs/{Path(path).name}-pin.lisp"
        if not (ROOT / manifest).is_file():
            pin_findings.append({"kind": "pin-manifest", "status": ":unverified", "path": path, "commit": sha, "reason": f"missing conventional {manifest}"})
            continue
        match = re.search(r'\(commit\s+\.\s+"([0-9a-f]{40})"\)', read(manifest))
        if not match:
            pin_errors.append(f"{manifest} has no parseable 40-hex commit field")
        elif match.group(1) != sha:
            pin_errors.append(f"{path} gitlink {sha} differs from {manifest} commit {match.group(1)}")
        else:
            pin_findings.append({"kind": "pin-match", "status": ":verified", "path": path, "manifest": manifest, "commit": sha})

    workflows = "\n".join(read(p) for p in paths if p.startswith(".github/workflows/") and Path(p).suffix.lower() in {".yml", ".yaml"})
    run_commands = workflow_run_commands(workflows)
    test_paths = [
        p for p in paths
        if (p.startswith("tests/") or (p.startswith("scripts/test-") and Path(p).suffix.lower() in {".sh", ".py"}))
        and Path(p).suffix.lower() in TEXT
    ]
    legacy_doc_path = "docs/LEGACY-PRE-ADR004-SCRIPTS.md"
    legacy_doc = read(legacy_doc_path) if (ROOT / legacy_doc_path).is_file() else ""
    wired_tests, legacy_tests, test_candidates = classify_test_wiring(test_paths, run_commands, legacy_doc)

    head = git("rev-parse", "HEAD").strip()
    report = {
        "schema": "wsm-os-lisp/archive-scan/1",
        "commit": head,
        "tracked_paths_scanned": len(paths),
        "todo_markers": todos,
        "documentation_candidates": doc_candidates,
        "pin_findings": pin_findings,
        "pin_integrity_errors": pin_errors,
        "workflow_wired_tests": wired_tests,
        "test_wiring_candidates": test_candidates,
        "legacy_test_dispositions": legacy_tests,
        "summary": {
            "todo_markers": len(todos),
            "documentation_candidates_unverified": len(doc_candidates),
            "pin_integrity_errors": len(pin_errors),
            "workflow_wired_tests_verified": len(wired_tests),
            "test_wiring_candidates_unverified": len(test_candidates),
            "legacy_test_dispositions_verified": len(legacy_tests),
        },
    }
    out = ROOT / "evidence/archive-scan.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(f"ARCHIVE-SCAN: commit={head} tracked={len(paths)}")
    print("ARCHIVE-SCAN-SUMMARY: " + " ".join(f"{key}={value}" for key, value in report["summary"].items()))
    for error in pin_errors:
        print("PIN-INTEGRITY-FAIL: " + error)
    for item in (todos + doc_candidates + pin_findings + wired_tests + legacy_tests + test_candidates)[:60]:
        print("FINDING: " + json.dumps(item, ensure_ascii=False, sort_keys=True))
    result = "FAIL" if pin_errors else "PASS"
    print("RESULT: " + result)
    return 1 if pin_errors else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ScanError, OSError) as exc:
        print("ARCHIVE-SCAN-ERROR: " + str(exc), file=sys.stderr)
        print("RESULT: FAIL")
        sys.exit(1)
