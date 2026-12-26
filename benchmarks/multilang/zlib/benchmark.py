#!/usr/bin/env python3
# SPDX-License-Identifier: LicenseRef-VOLNOSTI
"""Compare a C-only zlib caller with Free Pascal calling the same C ABI."""

from __future__ import annotations

import argparse
import csv
import ctypes.util
import hashlib
import json
import math
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
C_TEMPLATE = HERE / "zlib_roundtrip.c"
PAS_TEMPLATE = HERE / "zlib_roundtrip.pas"
C_MARKER = "#define BUILD_REVISION 0"
PAS_MARKER = "BuildRevision = 0;"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def require_tool(name: str) -> str:
    path = shutil.which(name)
    if not path:
        raise RuntimeError(f"required tool not found: {name}")
    return path


def command_text(args: list[str], timeout: int = 20) -> str:
    result = subprocess.run(
        args, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        timeout=timeout, check=False,
    )
    if result.returncode:
        raise RuntimeError(
            f"version command failed: {' '.join(args)}\n"
            f"stdout:\n{result.stdout}\nstderr:\n{result.stderr}"
        )
    return result.stdout.strip()


def run_checked(args: list[str], cwd: Path, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        args, cwd=cwd, text=True, stdout=subprocess.PIPE,
        stderr=subprocess.PIPE, timeout=timeout, check=False,
    )
    if result.returncode:
        raise RuntimeError(
            f"command failed ({result.returncode}): {' '.join(args)}\n"
            f"stdout:\n{result.stdout}\nstderr:\n{result.stderr}"
        )
    return result


def p90(values: list[float]) -> float:
    ordered = sorted(values)
    return ordered[max(0, math.ceil(0.90 * len(ordered)) - 1)]


def distribution(values: list[float]) -> dict[str, float]:
    import statistics
    return {
        "p50_ms": round(float(statistics.median(values)), 3),
        "p90_ms": round(p90(values), 3),
        "min_ms": round(min(values), 3),
        "max_ms": round(max(values), 3),
    }


def cpu_model() -> str:
    cpuinfo = Path("/proc/cpuinfo")
    if cpuinfo.is_file():
        for line in cpuinfo.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.lower().startswith(("model name", "hardware")):
                return line.split(":", 1)[-1].strip()
    return platform.processor() or "NOT_REPORTED"


def make_variant(template: Path, destination: Path, marker: str, revision: int) -> float:
    started = time.perf_counter_ns()
    text = template.read_text(encoding="utf-8")
    if text.count(marker) != 1:
        raise RuntimeError(f"{template.name}: expected exactly one edit marker {marker!r}")
    destination.write_text(
        text.replace(marker, marker.replace("0", str(revision))),
        encoding="utf-8",
    )
    return (time.perf_counter_ns() - started) / 1_000_000.0


def build_and_test(
    language: str,
    revision: int,
    gcc: str,
    fpc: str,
    reference_output: str | None,
) -> tuple[dict[str, Any], str]:
    with tempfile.TemporaryDirectory(prefix=f"wsm-zlib-{language.lower()}-") as temp:
        work = Path(temp)
        binary = work / ("zlib_c" if language == "C" else "zlib_pascal")
        if language == "C":
            source = work / "zlib_roundtrip.c"
            edit_ms = make_variant(C_TEMPLATE, source, C_MARKER, revision)
            build_command = [
                gcc, "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
                str(source), "-lz", "-o", str(binary),
            ]
        elif language == "Pascal":
            source = work / "zlib_roundtrip.pas"
            edit_ms = make_variant(PAS_TEMPLATE, source, PAS_MARKER, revision)
            build_command = [
                fpc, "-B", "-Mobjfpc", "-O2",
                f"-FE{work}", f"-FU{work}", f"-o{binary}", str(source),
            ]
        else:
            raise RuntimeError(f"unknown language: {language}")

        build_started = time.perf_counter_ns()
        build_result = run_checked(build_command, work, timeout=45)
        build_link_ms = (time.perf_counter_ns() - build_started) / 1_000_000.0
        if not binary.is_file():
            raise RuntimeError(
                f"{language} compiler reported success but emitted no executable\n"
                f"{build_result.stdout}\n{build_result.stderr}"
            )

        test_started = time.perf_counter_ns()
        execution = run_checked([str(binary)], work, timeout=15)
        output = execution.stdout
        expected = (
            reference_output.replace("revision=0\n", f"revision={revision}\n", 1)
            if reference_output is not None else output
        )
        if output != expected:
            raise RuntimeError(
                f"{language} revision {revision}: output differs from the C reference\n"
                f"expected:\n{expected}\nobserved:\n{output}\nstderr:\n{execution.stderr}"
            )
        if f"revision={revision}\n" not in output:
            raise RuntimeError(f"{language} executable did not contain edited revision {revision}")
        test_ms = (time.perf_counter_ns() - test_started) / 1_000_000.0

        sample = {
            "language": language,
            "revision": revision,
            "edit_ms": round(edit_ms, 3),
            "build_link_ms": round(build_link_ms, 3),
            "test_ms": round(test_ms, 3),
            "cycle_ms": round(edit_ms + build_link_ms + test_ms, 3),
            "stdout_sha256": hashlib.sha256(output.encode("utf-8")).hexdigest(),
        }
        return sample, output


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--runs", type=int,
        default=int(os.environ.get("WSM_PASCAL_C_ZLIB_RUNS", "15")),
    )
    parser.add_argument(
        "--output", type=Path,
        default=Path(os.environ.get("WSM_PASCAL_C_ZLIB_OUT", "target/pascal-c-zlib")),
    )
    args = parser.parse_args()
    if args.runs < 5:
        raise RuntimeError("--runs must be at least 5")

    gcc = require_tool("gcc")
    fpc = require_tool("fpc")
    output_dir = args.output.resolve()
    output_dir.mkdir(parents=True, exist_ok=True)

    samples: list[dict[str, Any]] = []
    reference_output: str | None = None
    last_outputs: dict[str, str] = {}
    for revision in range(args.runs):
        order = ["C", "Pascal"] if revision % 2 == 0 else ["Pascal", "C"]
        for language in order:
            sample, output = build_and_test(language, revision, gcc, fpc, reference_output)
            if language == "C" and reference_output is None:
                reference_output = output
            samples.append(sample)
            last_outputs[language] = output

    if reference_output is None or last_outputs.get("Pascal") is None:
        raise RuntimeError("benchmark did not produce both implementations")

    by_language: dict[str, dict[str, Any]] = {}
    for language in ("C", "Pascal"):
        language_samples = [s for s in samples if s["language"] == language]
        by_language[language] = {
            "runs": len(language_samples),
            "edit_ms": distribution([s["edit_ms"] for s in language_samples]),
            "build_link_ms": distribution([s["build_link_ms"] for s in language_samples]),
            "test_ms": distribution([s["test_ms"] for s in language_samples]),
            "cycle_ms": distribution([s["cycle_ms"] for s in language_samples]),
        }

    zlib_version = next(
        (line.split("=", 1)[1] for line in reference_output.splitlines()
         if line.startswith("zlib_version=")),
        "NOT_REPORTED",
    )
    summary: dict[str, Any] = {
        "schema_version": 1,
        "verdict": "PASS",
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "commit_sha": os.environ.get("GITHUB_SHA", "LOCAL"),
        "workflow_run_id": os.environ.get("GITHUB_RUN_ID", "LOCAL"),
        "runs_per_language": args.runs,
        "source_sha256": {
            "c_template": sha256(C_TEMPLATE),
            "pascal_template": sha256(PAS_TEMPLATE),
            "benchmark_script": sha256(Path(__file__)),
        },
        "environment": {
            "platform": platform.platform(),
            "machine": platform.machine(),
            "cpu_model": cpu_model(),
            "python": platform.python_version(),
            "gcc_version": command_text([gcc, "--version"]).splitlines()[0],
            "gcc_target": command_text([gcc, "-dumpmachine"]),
            "fpc_version": command_text([fpc, "-iV"]),
            "fpc_cpu_target": command_text([fpc, "-iTP"]),
            "fpc_os_target": command_text([fpc, "-iTO"]),
            "zlib_shared_library": ctypes.util.find_library("z") or "NOT_REPORTED",
            "zlib_version": zlib_version,
        },
        "profiles": {
            "C": "gcc -std=c11 -O2 -Wall -Wextra -Werror <source> -lz",
            "Pascal": "fpc -B -Mobjfpc -O2 <source> (C zlib imports via cdecl)",
        },
        "measurements": by_language,
        "interpretation": {
            "edit": "deterministic source revision substitution in a temporary copy, not human editing",
            "build_link": "fresh per-sample compile and link; no incremental dependency graph",
            "test": "process execution, negative checks, output validation and C/Pascal byte parity",
            "cycle": "edit + build_link + test",
            "target_scope": "hosted Linux LP64 only; not kernel, freestanding or UEFI",
        },
    }

    with (output_dir / "samples.tsv").open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(
            handle,
            fieldnames=["language", "revision", "edit_ms", "build_link_ms", "test_ms", "cycle_ms", "stdout_sha256"],
            delimiter="\t",
        )
        writer.writeheader()
        writer.writerows(samples)
    (output_dir / "summary.json").write_text(
        json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    (output_dir / "c-reference.out").write_text(reference_output, encoding="utf-8")
    (output_dir / "pascal-last.out").write_text(last_outputs["Pascal"], encoding="utf-8")

    print("PASCAL-C-ZLIB-PASS")
    print(f"zlib={zlib_version} runs_per_language={args.runs}")
    for language in ("C", "Pascal"):
        cycle = by_language[language]["cycle_ms"]
        build = by_language[language]["build_link_ms"]
        print(
            f"{language}: build_link_p50={build['p50_ms']:.3f}ms "
            f"cycle_p50={cycle['p50_ms']:.3f}ms cycle_p90={cycle['p90_ms']:.3f}ms"
        )
    print(f"artifact_dir={output_dir}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, subprocess.SubprocessError, RuntimeError, ValueError) as exc:
        print(f"PASCAL-C-ZLIB-FAIL: {exc}", file=sys.stderr)
        raise SystemExit(1)
