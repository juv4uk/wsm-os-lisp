# Pre-GSP / ACR / PMU Results Table: nvdriver vs GP107

**Purpose**: Documentation of investigation state. Does not imply GP107 support or automatic porting.
**Created**: 2026-12-11
**Verification State**: See manifest.json evidence_levels

## 1. Pre-GSP Firmware Results

| nvdriver Result | GPU Family | GP107 Status | Porting Notes |
|-----------------|-----------|--------------|---------------|
| Waves 6-9 HANDOFF.md | GV100/GA10x/AD10x | `PENDING` | Do not auto-port; extract GP107 firmware independently |
| GSP-RM boot sequence | GV100 (SXM2/SXM3/PCIe) | `PENDING` | GP107 (GTX 1050 Ti) has different PCIe ROM layout |
| `execute_gsp_boot_with_abi()` | Turing-Blackwell generalized | `PENDING` | Pascal family (GP107) may have different ABI |
| `reset_gsp_falcon_for_family` | Family-specific | `PENDING` | GP107 = Pascal family; falcon init may differ |
| `gsp_bringup.rs` generalized | Turing-Blackwell | `PENDING` | Do not assume GP107 compatibility |
| Pre-GSP element framing | `frame_element_payload`, `parse_reply` | `PENDING` | GP107 element framing from actual `.ko` BTF |

> **Critical**: nvdriver Pre-GSP results are for GV100/Ada/Turing/Blackwell. GP107 requires independent firmware extraction and boot analysis.

## 2. ACR / Memory Results

| nvdriver Result | GPU Family | GP107 Status | Porting Notes |
|-----------------|-----------|--------------|---------------|
| `ZERO_FB` / ATS | GB10/DGX Spark (Ada) | `NOT_APPLICABLE` | GTX 1050 Ti (GP107) uses GDDR5, not HBM2/ATS |
| 2 MiB PMD coalescing | `coalesce_2m_pmd_base()` | `PENDING` | GP107 PDE0 coalescing from actual `.ko` |
| `select_ats_service_mode()` | `PopulateInPlaceThp, MigratePageable` | `NOT_APPLICABLE` | ATS = Address Translation Services; GP107 no ATS |
| 2 MiB PMD base | Physically contiguous 2 MiB → PMD | `PENDING` | GP107 page table walk may differ |
| HBM2 overclock `v100_hbm_ndiv=82` | 1107 MHz / +26.2% | `NOT_APPLICABLE` | GDDR5 memory on GTX 1050 Ti; no HBM2 |
| HBM2 overclock `v100_hbm_ndiv=80` | 1080 MHz / +23% | `NOT_APPLICABLE` | Same; GDDR5 ≠ HBM2 |
| HBM2 overclock `v100_hbm_ndiv=78` | 1053 MHz / +20% | `NOT_APPLICABLE` | Same |
| Pascal GDDR5X timing `gddr5x_timing_profile=0` | GP102/GP104 | `PENDING` | GTX 1050 Ti is GP107 with GDDR5, not GDDR5X |
| VRAM 3-tier sizing | Maxwell `0x10f20c`, Pascal `0x100ce0`, Ampere+ `0x1183a4<<20` | `PENDING` | Extract from GP107 `.ko`; may differ from nvdriver's Pascal |

> **Critical**: GTX 1050 Ti uses GDDR5 memory, not HBM2 or GDDR5X. Do not apply HBM2 overclocking parameters to GP107.

## 3. PMU / Power Management Results

| nvdriver Result | GPU Family | GP107 Status | Porting Notes |
|-----------------|-----------|--------------|---------------|
| `v100_hbm_ndiv=82` (1107 MHz) | GV100 HBM2 | `NOT_APPLICABLE` | GDDR5 ≠ HBM2 |
| `v100_hbm_ndiv=80` (1080 MHz) | GV100 HBM2 | `NOT_APPLICABLE` | Same |
| `v100_hbm_ndiv=78` (1053 MHz) | GV100 HBM2 | `NOT_APPLICABLE` | Same |
| `p100_hbm_ndiv=62` (837 MHz) | P100 HBM2 | `NOT_APPLICABLE` | Different memory type |
| `ga100_hbm_ndiv` | A100 HBM2e | `NOT_APPLICABLE` | Different architecture |
| `v100_p0_gpc_ndiv=190` (default, capped at 1290 MHz) | GV100 dynamic P0 | `NOT_APPLICABLE` | GP107 has its own GPC NDIV |
| `idle_pstate=0` | Activity-wake idle governor | `PENDING` | GP107 may have different idle states |
| `hwmon_poll_ms` | Cache TTL for hwmon telemetry | `PENDING` | GP107 hwmon may differ |
| `vram_limit_mb=0` | Caps exposed VRAM | `PENDING` | GP107 VRAM size from actual hardware |

> **Critical**: All HBM2 parameters are NOT APPLICABLE to GP107 (GTX 1050 Ti GDDR5). GP107 PMU must be derived from actual hardware.

## 4. Firmware / Falcon Results

| nvdriver Result | GPU Family | GP107 Status | Porting Notes |
|-----------------|-----------|--------------|---------------|
| GV100 firmware paths | `nvidia/620.70.06/gsp_tu10x.bin`, `gsp_ga10x.bin` | `NOT_PORTABLE` | GP107 has its own firmware pack |
| Bootloader firmware names | `bootloader_firmware_name`, `booter_firmware_names` | `PENDING` | GP107 firmware may use different naming |
| `execute_gsp_boot_with_abi()` | Turing-Blackwell | `PENDING` | Pascal family boot may differ |
| `gsp_bringup.rs` | Generalized | `PENDING` | Do not reuse without GP107 verification |
| Real `GspSystemInfo` in `gsp_transport.rs` | Populated | `PENDING` | GP107 system info structure may differ |
| Multi-gen `bootloader_firmware_name` | `bootloader_firmware_name`, `booter_firmware_names` | `PENDING` | Per-family; GP107 specific |

> **Critical**: nvdriver's firmware extraction (`tools/extract_gv100_firmware.py`) is GV100-specific. GP107 firmware must be extracted from the actual stock NVIDIA driver for GTX 1050 Ti.

## 5. Clock / Power Tuning Results

| nvdriver Result | GPU Family | GP107 Status | Porting Notes |
|-----------------|-----------|--------------|---------------|
| `v100_hbm_ndiv=82` | GV100 | `NOT_APPLICABLE` | GDDR5 ≠ HBM2 |
| `v100_hbm_ndiv=80` | GV100 | `NOT_APPLICABLE` | Same |
| `v100_hbm_ndiv=78` | GV100 | `NOT_APPLICABLE` | Same |
| `p100_hbm_ndiv=62` | P100 | `NOT_APPLICABLE` | Different memory |
| `force_pcie_gen=0` | PCIe gen override | `PENDING` | GP107 PCIe layout may differ |
| `dyn_bar1_p2p=1` | Dynamic BAR1 P2P | `PENDING` | GP107 PCIe P2P from actual hardware |
| `enable_resizable_bar=1` | ReBAR enable | `PENDING` | GP107 ReBAR from actual hardware |
| `live_pci_irq=1` | MSI-X/PCI IRQ handling | `PENDING` | GP107 IRQ from actual hardware |

> **Critical**: HBM2 clock parameters do not apply to GP107. GPU uses GDDR5; derive clock parameters from actual hardware.

## 6. UVM Integration Results

| nvdriver Result | GPU Family | GP107 Status | Porting Notes |
|-----------------|-----------|--------------|---------------|
| `system_memory_pool_retain_mb` | `/sys/module/nvidia_uvm/parameters/` | `PENDING` | GP107 may have different param |
| `force_p2p=0x11` | PCIe BAR1 P2P Read+Write | `PENDING` | GP107 P2P from actual hardware |
| `dyn_bar1_p2p=1` | Dynamic BAR1 P2P | `PENDING` | GP107 P2P from actual hardware |
| `nv_rs_sysmem_pool` | lock-guarded pool | `PENDING` | GP107 pool from actual `.ko` |
| `nv_rs_rmapi_trim_page_pools_on_client_close()` | on client release | `PENDING` | GP107 exit path from actual `.ko` |
| `live_pci_irq=1` | storm-guarded MSI-X | `PENDING` | GP107 IRQ from actual hardware |

> **Critical**: UVM memory pool, P2P, and trim paths are highly chip-specific. Do not reuse nvdriver parameters for GP107 without verification.

## 7. Summary of Results States

| Category | State | Justification |
|----------|-------|---------------|
| Pre-GSP boot path | `PENDING` | nvdriver waves 6-9 are GV100/GA10x/AD10x; GP107 needs independent analysis |
| ACR / memory ops | `PENDING` | Algorithms are architecture-specific; GP107 (GDDR5) differs from HBM2/Ada |
| PMU / power management | `PENDING` / `NOT_APPLICABLE` | HBM2 params do not apply to GDDR5; GP107 PMU from actual hardware |
| Firmware / falcon | `PENDING` | nvdriver extraction GV100-specific; GP107 firmware independent |
| Clock / power tuning | `NOT_APPLICABLE` (HBM2 params) | GP107 GDDR5; derive from actual hardware |
| UVM integration | `PENDING` | Pool sizes, P2P, trim paths chip-specific |

## 8. Engineering Recommendations

1. **Extract GP107 firmware from stock NVIDIA 580.178.04** — do not use nvdriver's GV100 extraction tools
2. **Analyze GP107 BTF independently** — `uvm_mutex_t`, `uvm_spinlock_irqsave_t` field offsets from actual `.ko` BTF
3. **Document GP107 memory type** — GDDR5, not HBM2; clock dividers and profiles are different
4. **Build GP107-specific PMU tables** from actual hardware registers, not nvdriver's V100/A100 tables
5. **Create GP107 ACR fault policy** from actual UVM fault handling, not GV100/AD107 templates
6. **Keep NVDRIVER_REFERENCE as external layer** — do not auto-port any pre-GSP/ACR/PMU results to GP107
7. **All pre-GSP/ACR/PMU states remain PENDING** until GP107-specific analysis is complete

> **Final**: Do not upgrade any evidence levels based on nvdriver results for other GPUs. Build GP107-specific knowledge from actual GP107 hardware and binary evidence.