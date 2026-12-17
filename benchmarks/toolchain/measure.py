#!/usr/bin/env python3
"""Measure equivalent C/Pascal workloads across native compiler profiles.

Host-side toolchain experiment only: not target ABI, freestanding, QEMU, or
language-semantic conformance.
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import platform
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
RUNS = int(os.environ.get("WSM_TOOLCHAIN_RUNS", "15"))
ITERATIONS = int(os.environ.get("WSM_TOOLCHAIN_ITERATIONS", "5"))
OUT = Path(os.environ.get("WSM_TOOLCHAIN_OUT", "target/toolchain-iteration-benchmark"))
OUT.mkdir(parents=True, exist_ok=True)

WORKLOADS = {
    "integer-loop": {
        "c": ROOT / "benchmarks/toolchain/probe.c",
        "pascal": ROOT / "benchmarks/toolchain/probe.pas",
        "expected": "result=47999989",
    },
    "framed-envelope": {
        "c": ROOT / "benchmarks/toolchain/envelope_probe.c",
        "pascal": ROOT / "benchmarks/toolchain/envelope_probe.pas",
        "expected": "envelope=pass negatives=6 checksum=65744427",
    },
    "bounded-lookup": {
        "c": ROOT / "benchmarks/toolchain/lookup_probe.c",
        "pascal": ROOT / "benchmarks/toolchain/lookup_probe.pas",
        "expected": "table=pass hits=256 misses=16 checksum=229760",
    },
}
COMPILERS = ("fpc", "tcc", "clang", "gcc")
PROFILES = {
    "fast-feedback": ("fpc", "tcc", "clang", "gcc"),
    "optimized": ("fpc", "clang", "gcc"),
}
EDIT_BUILD_TEST_TEMPLATES = {
    "c": ROOT / "benchmarks/toolchain/iteration_probe.c",
    "pascal": ROOT / "benchmarks/toolchain/iteration_probe.pas",
}


def run_checked(args: list[str], cwd: Path, timeout: int = 30) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        args, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        check=False, timeout=timeout,
    )
    if result.returncode:
        raise RuntimeError(
            f"command failed ({result.returncode}): {' '.join(args)}\n"
            f"stdout:\n{result.stdout[-4000:]}\nstderr:\n{result.stderr[-4000:]}"
        )
    return result


def command_version(command: str) -> str:
    executable = shutil.which(command)
    if not executable:
        raise RuntimeError(f"required compiler not found: {command}")
    args = ([executable, "-iV"] if command == "fpc"
            else [executable, "-v"] if command == "tcc"
            else [executable, "--version"])
    result = subprocess.run(
        args, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        check=False, timeout=10,
    )
    return next((line.strip() for line in result.stdout.splitlines() if line.strip()), "unknown")[:240]


def target_identity(command: str) -> str:
    executable = shutil.which(command)
    if executable is None:
        raise RuntimeError(f"required compiler not found: {command}")
    if command in ("gcc", "clang"):
        return run_checked([executable, "-dumpmachine"], ROOT, timeout=10).stdout.strip()
    if command == "fpc":
        cpu = run_checked([executable, "-iTP"], ROOT, timeout=10).stdout.strip()
        system = run_checked([executable, "-iTO"], ROOT, timeout=10).stdout.strip()
        return f"{cpu}-{system}"
    return f"native-host:{platform.machine()}-{platform.system().lower()} (TCC has no target-triple query)"


def compiler_command(compiler: str, profile: str, source: Path,
                     work: Path, binary: Path) -> tuple[list[str], str]:
    if compiler == "fpc":
        optimization = "-O-" if profile == "fast-feedback" else "-O2"
        return (
            ["fpc", optimization, "-vw", f"-FE{work}", f"-FU{work}", f"-o{binary}", str(source)],
            f"{optimization} -vw (native compile+link)",
        )
    if compiler == "tcc":
        if profile != "fast-feedback":
            raise ValueError("TCC optimized profile is intentionally not comparable/available")
        return (
            ["tcc", "-std=c99", "-Wall", str(source), "-o", str(binary)],
            "-std=c99 -Wall (TCC default fast native profile)",
        )
    optimization = "-O0" if profile == "fast-feedback" else "-O2"
    return (
        [compiler, "-std=c99", optimization, "-Wall", "-Wextra", "-Werror",
         str(source), "-o", str(binary)],
        f"-std=c99 {optimization} -Wall -Wextra -Werror (native compile+link)",
    )


def percentile90(values: list[float]) -> float:
    ordered = sorted(values)
    return ordered[max(0, math.ceil(0.90 * len(ordered)) - 1)]


def summarize(values: list[float]) -> dict[str, float]:
    return {"p50": round(statistics.median(values), 3),
            "p90": round(percentile90(values), 3)}



def run_edit_build_test_cycles(
    versions: dict[str, str], targets: dict[str, str]
) -> tuple[list[dict[str, Any]], dict[str, dict[str, Any]], dict[str, str]]:
    """Measure a real source edit -> compile/link -> execute-and-check cycle.

    Every compiler reuses one temporary working directory and one source path.
    Each iteration changes an embedded revision constant, rebuilds the same
    executable, and verifies that the changed revision reached the output.
    This is not a dependency-graph incremental build or an OS integration test.
    """
    if ITERATIONS < 3:
        raise RuntimeError("WSM_TOOLCHAIN_ITERATIONS must be at least 3")

    templates = {
        "c": EDIT_BUILD_TEST_TEMPLATES["c"].read_text(encoding="utf-8"),
        "pascal": EDIT_BUILD_TEST_TEMPLATES["pascal"].read_text(encoding="utf-8"),
    }
    source_hashes = {
        language: hashlib.sha256(EDIT_BUILD_TEST_TEMPLATES[language].read_bytes()).hexdigest()
        for language in ("c", "pascal")
    }
    rows: list[dict[str, Any]] = []
    result: dict[str, dict[str, Any]] = {}

    for profile, compilers in PROFILES.items():
        for compiler in compilers:
            language = "pascal" if compiler == "fpc" else "c"
            template = templates[language]
            placeholder = "EditRevision = 0;" if language == "pascal" else "#define EDIT_REVISION 0"
            source_name = "iteration_probe.pas" if language == "pascal" else "iteration_probe.c"
            output_key = f"{compiler}/{profile}"

            with tempfile.TemporaryDirectory(prefix=f"wsm-edit-cycle-{compiler}-{profile}-") as temp:
                work = Path(temp)
                source = work / source_name
                binary = work / "iteration-probe"
                flags = ""
                for revision in range(1, ITERATIONS + 1):
                    cycle_start = time.perf_counter_ns()
                    edit_start = cycle_start
                    changed_source = template.replace(
                        placeholder,
                        f"EditRevision = {revision};" if language == "pascal"
                        else f"#define EDIT_REVISION {revision}",
                    )
                    if changed_source == template:
                        raise RuntimeError(
                            f"{language} edit template does not contain expected placeholder {placeholder!r}"
                        )
                    source.write_text(changed_source, encoding="utf-8")

                    # Keep the changed source newer than the previous executable
                    # even on filesystems/compiler timestamp checks with coarse resolution.
                    future_ns = time.time_ns() + revision * 2_000_000_000
                    os.utime(source, ns=(future_ns, future_ns))
                    edit_end = time.perf_counter_ns()

                    command, flags = compiler_command(compiler, profile, source, work, binary)
                    build_start = time.perf_counter_ns()
                    build = run_checked(command, work)
                    build_end = time.perf_counter_ns()

                    test_start = time.perf_counter_ns()
                    execution = run_checked([str(binary)], work)
                    test_end = time.perf_counter_ns()
                    output = execution.stdout.strip()
                    expected = f"revision={revision} result=47999989"
                    if output != expected:
                        raise RuntimeError(
                            f"edit/build/test {output_key} iteration {revision}: "
                            f"output {output!r}, expected {expected!r}; "
                            f"compiler stdout={build.stdout[-2000:]!r}; "
                            f"compiler stderr={build.stderr[-4000:]!r}; "
                            f"program stderr={execution.stderr[-2000:]!r}"
                        )
                    if compiler == "fpc" and "Compiling " not in build.stdout:
                        raise RuntimeError(
                            f"FPC edit/build/test iteration {revision} did not report recompilation: "
                            f"{build.stdout[-2000:]!r}"
                        )

                    rows.append({
                        "compiler": compiler,
                        "profile": profile,
                        "iteration": revision,
                        "edit_ms": round((edit_end - edit_start) / 1_000_000, 3),
                        "build_link_ms": round((build_end - build_start) / 1_000_000, 3),
                        "test_ms": round((test_end - test_start) / 1_000_000, 3),
                        "cycle_ms": round((test_end - cycle_start) / 1_000_000, 3),
                        "source_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                        "binary_bytes": binary.stat().st_size,
                        "output": output,
                    })

            group = [row for row in rows if row["compiler"] == compiler and row["profile"] == profile]
            result[output_key] = {
                "language": language,
                "compiler_version": versions[compiler],
                "target": targets[compiler],
                "flags": flags,
                "iterations": len(group),
                "edit_ms": summarize([float(row["edit_ms"]) for row in group]),
                "build_link_ms": summarize([float(row["build_link_ms"]) for row in group]),
                "test_ms": summarize([float(row["test_ms"]) for row in group]),
                "cycle_ms": summarize([float(row["cycle_ms"]) for row in group]),
                "binary_bytes": group[-1]["binary_bytes"],
                "all_revision_outputs_verified": len({row["output"] for row in group}) == ITERATIONS,
                "source_sha256_first": group[0]["source_sha256"],
                "source_sha256_last": group[-1]["source_sha256"],
            }

    return rows, result, source_hashes

def main() -> int:
    if RUNS < 5:
        raise RuntimeError("WSM_TOOLCHAIN_RUNS must be at least 5")
    if ITERATIONS < 3:
        raise RuntimeError("WSM_TOOLCHAIN_ITERATIONS must be at least 3")

    versions = {name: command_version(name) for name in COMPILERS}
    targets = {name: target_identity(name) for name in COMPILERS}
    sources: dict[str, dict[str, str]] = {}
    for name, workload in WORKLOADS.items():
        sources[name] = {
            "c_sha256": hashlib.sha256(workload["c"].read_bytes()).hexdigest(),
            "pascal_sha256": hashlib.sha256(workload["pascal"].read_bytes()).hexdigest(),
        }

    samples: list[dict[str, Any]] = []
    flags: dict[str, dict[str, str]] = {}
    for profile, compilers in PROFILES.items():
        for compiler in compilers:
            key = f"{profile}/{compiler}"
            flags[key] = {}
            for workload_name, workload in WORKLOADS.items():
                source = workload["pascal"] if compiler == "fpc" else workload["c"]
                for index in range(1, RUNS + 1):
                    sample_class = "first" if index == 1 else "repeat"
                    with tempfile.TemporaryDirectory(
                        prefix=f"wsm-{workload_name}-{compiler}-{profile}-"
                    ) as temp:
                        work = Path(temp)
                        binary = work / "probe"
                        command, flag_description = compiler_command(
                            compiler, profile, source, work, binary
                        )
                        flags[key][workload_name] = flag_description
                        start = time.perf_counter_ns()
                        build = run_checked(command, work)
                        compiled = time.perf_counter_ns()
                        execution = run_checked([str(binary)], work)
                        finished = time.perf_counter_ns()
                        output = execution.stdout.strip()
                        expected = str(workload["expected"])
                        if output != expected:
                            raise RuntimeError(
                                f"{workload_name}/{compiler}/{profile} run {index}: "
                                f"output {output!r}, expected {expected!r}; "
                                f"compiler stderr={build.stderr[-1000:]!r}; "
                                f"program stderr={execution.stderr[-1000:]!r}"
                            )
                        compile_ms = (compiled - start) / 1_000_000
                        run_ms = (finished - compiled) / 1_000_000
                        samples.append({
                            "workload": workload_name, "compiler": compiler,
                            "profile": profile, "run": index, "sample_class": sample_class,
                            "compile_ms": round(compile_ms, 3), "run_ms": round(run_ms, 3),
                            "build_test_ms": round((finished - start) / 1_000_000, 3),
                            "binary_bytes": binary.stat().st_size, "output": output,
                        })

    raw = OUT / "samples.tsv"
    with raw.open("w", encoding="utf-8", newline="") as stream:
        stream.write("workload\tcompiler\tprofile\trun\tsample_class\tcompile_ms\trun_ms\t"
                     "build_test_ms\tbinary_bytes\toutput\n")
        for row in samples:
            stream.write(
                f"{row['workload']}\t{row['compiler']}\t{row['profile']}\t{row['run']}\t"
                f"{row['sample_class']}\t{row['compile_ms']}\t{row['run_ms']}\t"
                f"{row['build_test_ms']}\t{row['binary_bytes']}\t{row['output']}\n"
            )

    results: dict[str, dict[str, Any]] = {}
    for profile, compilers in PROFILES.items():
        for compiler in compilers:
            for workload_name in WORKLOADS:
                group = [r for r in samples if r["profile"] == profile
                         and r["compiler"] == compiler and r["workload"] == workload_name]
                repeated = [r for r in group if r["sample_class"] == "repeat"]
                first = next(r for r in group if r["sample_class"] == "first")
                results[f"{workload_name}/{compiler}/{profile}"] = {
                    "target": targets[compiler],
                    "flags": flags[f"{profile}/{compiler}"][workload_name],
                    "expected_output": WORKLOADS[workload_name]["expected"],
                    "first_build": first,
                    "repeat_samples": len(repeated),
                    "compile_ms": summarize([float(r["compile_ms"]) for r in repeated]),
                    "run_ms": summarize([float(r["run_ms"]) for r in repeated]),
                    "build_test_ms": summarize([float(r["build_test_ms"]) for r in repeated]),
                    "binary_bytes": repeated[-1]["binary_bytes"],
                    "all_outputs_equal": len({r["output"] for r in group}) == 1,
                }

    cycle_rows, cycle_results, cycle_source_hashes = run_edit_build_test_cycles(versions, targets)

    cycle_raw = OUT / "iterations.tsv"
    with cycle_raw.open("w", encoding="utf-8", newline="") as stream:
        stream.write("compiler\tprofile\titeration\tedit_ms\tbuild_link_ms\ttest_ms\tcycle_ms\t"
                     "source_sha256\tbinary_bytes\toutput\n")
        for row in cycle_rows:
            stream.write(
                f"{row['compiler']}\t{row['profile']}\t{row['iteration']}\t"
                f"{row['edit_ms']}\t{row['build_link_ms']}\t{row['test_ms']}\t"
                f"{row['cycle_ms']}\t{row['source_sha256']}\t{row['binary_bytes']}\t"
                f"{row['output']}\n"
            )

    summary = {
        "schema": 3,
        "purpose": "hosted native compile/run plus source-edit/build/test latency; not target or semantic conformance",
        "host": {
            "system": platform.platform(), "machine": platform.machine(),
            "processor": platform.processor() or "NOT_REPORTED",
            "python": sys.version.split()[0], "cpu_count": os.cpu_count(),
        },
        "runs_per_workload_compiler_profile": RUNS,
        "edit_build_test_iterations_per_compiler_profile": ITERATIONS,
        "sample_method": (
            "First build is reported separately. Repeats are independent builds in "
            "fresh temp directories; they are not incremental builds."
        ),
        "compiler_versions": versions, "target_identities": targets,
        "source_sha256": {**sources, "edit-build-test": cycle_source_hashes}, "flags": flags,
        "not_comparable": {"tcc/optimized": (
            "TCC has no directly comparable -O2 profile in this matrix; measured in fast-feedback only."
        )},
        "workloads": {
            "integer-loop": "existing arithmetic loop control",
            "framed-envelope": "host-side WSMENV01/FNV-1a32 verifier; not QEMU or semantic evidence",
            "bounded-lookup": "256-entry linear lookup with positive and missing-key cases",
        },
        "results": results,
        "edit_build_test": cycle_results,
        "edit_build_test_method": (
            "Each cycle edits one revision constant in the same source path and persistent temp workspace, "
            "runs a complete compiler-driver compile+link, then executes and verifies the exact revision. "
            "Link time is included in build_link_ms, not isolated across different compiler drivers. "
            "This is not an incremental dependency-graph build or a full WSM OS/QEMU integration test."
        ),
        "interpretation_limit": (
            "No compiler winner is selected from hosted measurements alone. Owner-machine "
            "measurements and target evidence remain separate."
        ),
    }
    (OUT / "summary.json").write_text(
        json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print("workload\tcompiler\tprofile\tcompile_p50_ms\trun_p50_ms\tbuild_test_p50_ms\tbinary_bytes")
    for key, result in results.items():
        print(f"{key}\t{result['compile_ms']['p50']:.3f}\t{result['run_ms']['p50']:.3f}\t"
              f"{result['build_test_ms']['p50']:.3f}\t{result['binary_bytes']}")
    print("edit-build-test\tcompiler\tprofile\tcycle_p50_ms\tbuild_link_p50_ms\ttest_p50_ms")
    for key, result in cycle_results.items():
        print(f"edit-build-test\t{key}\t{result['cycle_ms']['p50']:.3f}\t"
              f"{result['build_link_ms']['p50']:.3f}\t{result['test_ms']['p50']:.3f}")
    print(f"edit/build/test raw samples: {cycle_raw}")
    print(f"raw samples: {raw}")
    print(f"summary: {OUT / 'summary.json'}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, subprocess.SubprocessError, RuntimeError, ValueError) as exc:
        print(f"TOOLCHAIN-BENCH-FAIL: {exc}", file=sys.stderr)
        raise SystemExit(1)
