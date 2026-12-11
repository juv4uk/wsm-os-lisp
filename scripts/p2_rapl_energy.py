#!/usr/bin/env python3
"""Read-only Intel RAPL snapshots and phase energy deltas.

The utility never writes to sysfs. Missing powercap sensors are recorded as
unavailable, never converted into a misleading zero-energy measurement.
"""
from __future__ import annotations

import argparse
import csv
import json
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_ROOT = Path("/sys/class/powercap")
TSV_FIELDS = [
    "substrate",
    "scenario",
    "repeat",
    "phase",
    "domain",
    "energy_uj",
    "status",
    "counter_wrapped",
    "elapsed_ms",
    "max_energy_range_uj",
    "max_power_uw",
    "note",
]


def _read_text(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8").strip()
    except (OSError, UnicodeError):
        return None


def _read_int(path: Path) -> int | None:
    raw = _read_text(path)
    if raw is None:
        return None
    try:
        return int(raw, 10)
    except ValueError:
        return None


def _domain_directories(root: Path) -> list[Path]:
    candidates: list[Path] = []
    try:
        candidates.extend(root.glob("intel-rapl:*"))
    except OSError:
        pass
    nested = root / "intel-rapl"
    if nested.is_dir():
        try:
            candidates.extend(nested.glob("intel-rapl:*"))
        except OSError:
            pass
    unique: dict[str, Path] = {}
    for candidate in candidates:
        try:
            if candidate.is_dir() and (candidate / "energy_uj").is_file():
                unique[str(candidate.resolve())] = candidate
        except OSError:
            continue
    return sorted(unique.values(), key=lambda path: path.name)


def take_snapshot(root: Path = DEFAULT_ROOT) -> dict[str, Any]:
    """Read every exposed Intel RAPL energy counter once."""
    domains: dict[str, dict[str, Any]] = {}
    errors: list[dict[str, str]] = []
    for directory in _domain_directories(root):
        name = _read_text(directory / "name") or directory.name
        energy = _read_int(directory / "energy_uj")
        if energy is None:
            errors.append({"domain": name, "error": "energy_uj_unreadable"})
            continue
        max_power_values = [
            value
            for path in directory.glob("constraint_*_max_power_uw")
            if (value := _read_int(path)) is not None and value > 0
        ]
        domains[name] = {
            "energy_uj": energy,
            "max_energy_range_uj": _read_int(directory / "max_energy_range_uj"),
            "max_power_uw": max(max_power_values) if max_power_values else None,
            "sysfs_id": directory.name,
        }
    return {
        "schema": 1,
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "monotonic_ns": time.monotonic_ns(),
        "root_exists": root.exists(),
        "available": bool(domains),
        "domains": domains,
        "errors": errors,
        "unavailable_reason": None if domains else (
            "no_readable_intel_rapl_energy_uj_domains"
        ),
    }


def snapshot_to_file(root: Path, output: Path) -> dict[str, Any]:
    data = take_snapshot(root)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        json.dumps(data, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    return data


def calculate_deltas(
    before: dict[str, Any], after: dict[str, Any]
) -> list[dict[str, Any]]:
    """Calculate conservative counter deltas without inventing wrap counts."""
    before_domains = before.get("domains") or {}
    after_domains = after.get("domains") or {}
    try:
        elapsed_ns = max(0, int(after["monotonic_ns"]) - int(before["monotonic_ns"]))
    except (KeyError, TypeError, ValueError):
        elapsed_ns = 0
    elapsed_ms = elapsed_ns // 1_000_000
    rows: list[dict[str, Any]] = []

    if not before.get("available") or not after.get("available"):
        return [{
            "domain": "none",
            "energy_uj": None,
            "status": "unavailable",
            "counter_wrapped": None,
            "elapsed_ms": elapsed_ms,
            "max_energy_range_uj": None,
            "max_power_uw": None,
            "note": (
                before.get("unavailable_reason")
                or after.get("unavailable_reason")
                or "no_matching_readable_domain"
            ),
        }]

    for name, start_data in sorted(before_domains.items()):
        end_data = after_domains.get(name)
        if end_data is None:
            rows.append({
                "domain": name,
                "energy_uj": None,
                "status": "domain_missing_after",
                "counter_wrapped": None,
                "elapsed_ms": elapsed_ms,
                "max_energy_range_uj": start_data.get("max_energy_range_uj"),
                "max_power_uw": start_data.get("max_power_uw"),
                "note": "domain disappeared between snapshots",
            })
            continue

        start = int(start_data["energy_uj"])
        end = int(end_data["energy_uj"])
        max_range = end_data.get("max_energy_range_uj") or start_data.get(
            "max_energy_range_uj"
        )
        max_power = end_data.get("max_power_uw") or start_data.get("max_power_uw")
        wrapped = end < start
        candidate_delta: int | None = end - start
        if wrapped:
            if isinstance(max_range, int) and max_range > 0:
                candidate_delta = (end - start) % max_range
            else:
                candidate_delta = None

        max_possible_uj: int | None = None
        if isinstance(max_power, int) and max_power > 0 and elapsed_ns > 0:
            # uW * ns / 1e9 = uJ
            max_possible_uj = (max_power * elapsed_ns) // 1_000_000_000

        status = "ok"
        note = "monotonic counter delta"
        if candidate_delta is None:
            status = "ambiguous"
            note = "counter decreased without a usable max_energy_range_uj"
        elif wrapped:
            if max_possible_uj is None:
                status = "ambiguous"
                note = (
                    "counter decreased; modulo delta is shown, but wrap count "
                    "and counter reset cannot be excluded"
                )
            elif isinstance(max_range, int) and max_possible_uj >= max_range:
                status = "ambiguous"
                note = (
                    "counter decreased; maximum possible energy during interval "
                    "could span one or more full counter ranges"
                )
            else:
                status = "partial"
                note = (
                    "one modulo wrap is consistent with the configured max power; "
                    "counter reset cannot be excluded"
                )
        elif isinstance(max_range, int) and max_range > 0:
            if max_possible_uj is None:
                status = "partial"
                note = (
                    "counter increased; no max-power bound is available to rule "
                    "out an unobserved full wrap"
                )
            elif max_possible_uj >= max_range:
                status = "ambiguous"
                note = (
                    "maximum possible energy during interval could span a full "
                    "counter range; delta is not exact"
                )
        else:
            status = "partial"
            note = "counter increased; sysfs did not expose max_energy_range_uj"

        rows.append({
            "domain": name,
            "energy_uj": candidate_delta,
            "status": status,
            "counter_wrapped": wrapped,
            "elapsed_ms": elapsed_ms,
            "max_energy_range_uj": max_range,
            "max_power_uw": max_power,
            "note": note,
        })
    return rows


def append_tsv(
    before_path: Path,
    after_path: Path,
    output_path: Path,
    substrate: str,
    scenario: str,
    repeat: int,
    phase: str,
) -> list[dict[str, Any]]:
    before = json.loads(before_path.read_text(encoding="utf-8"))
    after = json.loads(after_path.read_text(encoding="utf-8"))
    rows = calculate_deltas(before, after)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    write_header = not output_path.exists() or output_path.stat().st_size == 0
    with output_path.open("a", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(
            stream,
            fieldnames=TSV_FIELDS,
            delimiter="\t",
            lineterminator="\n",
            extrasaction="ignore",
        )
        if write_header:
            writer.writeheader()
        for row in rows:
            writer.writerow({
                "substrate": substrate,
                "scenario": scenario,
                "repeat": repeat,
                "phase": phase,
                **row,
            })
    return rows


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    snap = sub.add_parser("snapshot", help="take a read-only sysfs snapshot")
    snap.add_argument("--root", type=Path, default=Path(os.environ.get(
        "WSM_RAPL_ROOT", str(DEFAULT_ROOT)
    )))
    snap.add_argument("--output", type=Path, required=True)
    record = sub.add_parser("record", help="append one phase delta to TSV")
    record.add_argument("--before", type=Path, required=True)
    record.add_argument("--after", type=Path, required=True)
    record.add_argument("--output", type=Path, required=True)
    record.add_argument("--substrate", required=True)
    record.add_argument("--scenario", required=True)
    record.add_argument("--repeat", type=int, required=True)
    record.add_argument("--phase", required=True)
    args = parser.parse_args(argv)

    if args.command == "snapshot":
        data = snapshot_to_file(args.root, args.output)
        status = "AVAILABLE" if data["available"] else "UNAVAILABLE"
        print(f"RAPL_SNAPSHOT={status} domains={len(data['domains'])}")
        if not data["available"]:
            print(f"RAPL_REASON={data['unavailable_reason']}")
        return 0

    rows = append_tsv(
        args.before, args.after, args.output,
        args.substrate, args.scenario, args.repeat, args.phase,
    )
    available = [row for row in rows if row["status"] != "unavailable"]
    if not available:
        print("RAPL_DELTA=UNAVAILABLE")
    else:
        counts: dict[str, int] = {}
        for row in available:
            counts[row["status"]] = counts.get(row["status"], 0) + 1
        detail = ",".join(f"{key}:{counts[key]}" for key in sorted(counts))
        print(f"RAPL_DELTA=RECORDED {detail}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"RAPL-ENERGY-ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
