#!/usr/bin/env python3
"""Record active human edit-cycle time separately from machine/CI timings."""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_DIR = Path("target/fpc-embedded-parity")
DEFAULT_STATE = DEFAULT_DIR / "human-cycle-state.json"
DEFAULT_OUTPUT = DEFAULT_DIR / "human-cycle.tsv"
TSV_FIELDS = [
    "task_id",
    "started_utc",
    "stopped_utc",
    "wall_seconds",
    "active_seconds",
    "paused_seconds",
    "acceptance_run",
    "note",
]


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def boot_id() -> str:
    try:
        return Path("/proc/sys/kernel/random/boot_id").read_text(
            encoding="ascii"
        ).strip()
    except OSError:
        return "unavailable"


def valid_task_id(value: str) -> bool:
    return bool(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:-]{0,127}", value))


def start_state(task_id: str, current_boot_id: str,
                monotonic_ns: int, started_utc: str) -> dict[str, Any]:
    if not valid_task_id(task_id):
        raise ValueError("task_id must match [A-Za-z0-9][A-Za-z0-9._:-]{0,127}")
    return {
        "schema": 1,
        "task_id": task_id,
        "status": "running",
        "boot_id": current_boot_id,
        "started_utc": started_utc,
        "resumed_monotonic_ns": monotonic_ns,
        "active_ns": 0,
        "last_action_utc": started_utc,
    }


def _check_boot(state: dict[str, Any], current_boot_id: str) -> None:
    if state.get("boot_id") != current_boot_id:
        raise ValueError(
            "system boot changed; monotonic clock continuity is not proven; "
            "do not infer active time"
        )


def pause_state(state: dict[str, Any], current_boot_id: str,
                monotonic_ns: int, action_utc: str) -> dict[str, Any]:
    _check_boot(state, current_boot_id)
    if state.get("status") != "running":
        raise ValueError("pause requires a running timer")
    resumed = int(state["resumed_monotonic_ns"])
    if monotonic_ns < resumed:
        raise ValueError("monotonic clock moved backwards")
    updated = dict(state)
    updated["active_ns"] = int(state.get("active_ns", 0)) + monotonic_ns - resumed
    updated["status"] = "paused"
    updated["resumed_monotonic_ns"] = None
    updated["last_action_utc"] = action_utc
    return updated


def resume_state(state: dict[str, Any], current_boot_id: str,
                 monotonic_ns: int, action_utc: str) -> dict[str, Any]:
    _check_boot(state, current_boot_id)
    if state.get("status") != "paused":
        raise ValueError("resume requires a paused timer")
    updated = dict(state)
    updated["status"] = "running"
    updated["resumed_monotonic_ns"] = monotonic_ns
    updated["last_action_utc"] = action_utc
    return updated


def stop_state(state: dict[str, Any], current_boot_id: str,
               monotonic_ns: int, stopped_utc: str,
               acceptance_run: str = "", note: str = "") -> dict[str, Any]:
    _check_boot(state, current_boot_id)
    status = state.get("status")
    if status not in {"running", "paused"}:
        raise ValueError("stop requires a running or paused timer")
    active_ns = int(state.get("active_ns", 0))
    if status == "running":
        resumed = int(state["resumed_monotonic_ns"])
        if monotonic_ns < resumed:
            raise ValueError("monotonic clock moved backwards")
        active_ns += monotonic_ns - resumed
    started = datetime.fromisoformat(str(state["started_utc"]))
    stopped = datetime.fromisoformat(stopped_utc)
    wall_seconds = (stopped - started).total_seconds()
    if wall_seconds < 0:
        raise ValueError("UTC wall clock moved backwards")
    active_seconds = active_ns / 1_000_000_000
    if active_seconds > wall_seconds + 1.0:
        raise ValueError("active monotonic time exceeds UTC wall time")
    return {
        "task_id": state["task_id"],
        "started_utc": state["started_utc"],
        "stopped_utc": stopped_utc,
        "wall_seconds": round(wall_seconds, 3),
        "active_seconds": round(active_seconds, 3),
        "paused_seconds": round(max(0.0, wall_seconds - active_seconds), 3),
        "acceptance_run": acceptance_run,
        "note": note.replace("\t", " ").replace("\r", " ").replace("\n", " "),
    }


def write_state(path: Path, state: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(path.name + ".tmp")
    temporary.write_text(
        json.dumps(state, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    temporary.replace(path)


def read_state(path: Path) -> dict[str, Any]:
    if not path.is_file():
        raise ValueError(f"no active human-cycle state at {path}")
    return json.loads(path.read_text(encoding="utf-8"))


def append_result(path: Path, row: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    create_header = not path.exists() or path.stat().st_size == 0
    with path.open("a", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(
            stream,
            fieldnames=TSV_FIELDS,
            delimiter="\t",
            lineterminator="\n",
            extrasaction="ignore",
        )
        if create_header:
            writer.writeheader()
        writer.writerow(row)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state", type=Path, default=DEFAULT_STATE)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    sub = parser.add_subparsers(dest="command", required=True)

    start = sub.add_parser("start", help="start an active editing interval")
    start.add_argument("--task", required=True)

    for command in ("pause", "resume"):
        sub.add_parser(command, help=f"{command} the active editing interval")

    stop = sub.add_parser("stop", help="finish and append one human-cycle row")
    stop.add_argument("--acceptance-run", default="")
    stop.add_argument("--note", default="")

    sub.add_parser("status", help="show the current timer state")
    args = parser.parse_args(argv)

    now_utc = utc_now()
    now_ns = time.monotonic_ns()
    current_boot = boot_id()

    if args.command == "start":
        if args.state.exists():
            raise ValueError(
                f"an active timer already exists at {args.state}; stop or inspect it first"
            )
        state = start_state(args.task, current_boot, now_ns, now_utc)
        write_state(args.state, state)
        print(f"HUMAN_CYCLE=STARTED task={args.task} at={now_utc}")
        return 0

    state = read_state(args.state)
    if args.command == "status":
        print(
            f"HUMAN_CYCLE={state['status'].upper()} task={state['task_id']} "
            f"started={state['started_utc']}"
        )
        return 0
    if args.command == "pause":
        updated = pause_state(state, current_boot, now_ns, now_utc)
        write_state(args.state, updated)
        print(f"HUMAN_CYCLE=PAUSED task={state['task_id']} at={now_utc}")
        return 0
    if args.command == "resume":
        updated = resume_state(state, current_boot, now_ns, now_utc)
        write_state(args.state, updated)
        print(f"HUMAN_CYCLE=RESUMED task={state['task_id']} at={now_utc}")
        return 0

    row = stop_state(
        state, current_boot, now_ns, now_utc,
        args.acceptance_run, args.note,
    )
    append_result(args.output, row)
    args.state.unlink()
    print(
        "HUMAN_CYCLE=RECORDED "
        f"task={row['task_id']} active_s={row['active_seconds']} "
        f"wall_s={row['wall_seconds']} paused_s={row['paused_seconds']}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"HUMAN-CYCLE-ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
