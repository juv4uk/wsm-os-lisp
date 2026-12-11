#!/usr/bin/env bash
# A7 — reproduce the pinned Rust/WASI Lisp-machine substrate witness.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-rust-lisp-machine.sh
