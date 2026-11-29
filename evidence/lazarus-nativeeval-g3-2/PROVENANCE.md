# Pinned oracle provenance

- Source: `wsm-lazarus` commit `f5f795ce095f301e987d74aed57948d1bc4e137c` (`main`, 2026-11-26), path `evidence/nativeeval-g3-2/witness.json`.
- Local copy: `evidence/lazarus-nativeeval-g3-2/witness.json`.
- SHA-256 (both source and copy): `b89a7b5d76ab43cdd5091b7294064a3ad196a7995656438a51e3af9679483d78`.
- Schema: `lazarus-native-d3-physical-witness/v1`.
- `sens_pin`: `1f1bf676eeac605e065035d9dd2adaae807f1788`.
- `sens_contract`: `12.0`.
- `core4_execution`: `NOT_IMPLEMENTED` in the upstream record; this repository does **not** overwrite that field. The Rust substrate witness is a separate observation with schema `wsm-rust-wasi-lisp-witness/1`.

The file is copied byte-for-byte. `scripts/check-rust-lisp-machine.sh` fails if its SHA-256 changes. The copy is an oracle input, not a source of language law: SENS Contract 12.0 remains the only active semantic authority.
