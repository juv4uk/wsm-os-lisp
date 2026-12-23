# Third-party notices

The root [LICENSE](LICENSE) applies to work authored for this repository by
Анархіст. It does not replace the license of a third-party binary or dependency.

## `artifacts/bootx64.efi`

- **Origin:** `rust-osdev/bootloader`, version `0.11.17`.
- **Material:** compiled UEFI bootloader binary; it is not WSM-authored assembly
  and is not covered by `LicenseRef-VOLNOSTI`.
- **Upstream release source:** [rust-osdev/bootloader v0.11.17](https://github.com/rust-osdev/bootloader/tree/v0.11.17).
- **Upstream license:** `MIT OR Apache-2.0`. This repository redistributes this
  binary under the MIT alternative. The full MIT notice and permission text are
  preserved in [third_party/bootloader/LICENSE-MIT](third_party/bootloader/LICENSE-MIT).
- **Upstream copyright notice:** Copyright (c) 2018 Philipp Oppermann.

The bootloader remains third-party work. Its presence in this repository or in a
WSM image does not transfer its authorship to the repository owner and does not
extend the root license to the binary.
