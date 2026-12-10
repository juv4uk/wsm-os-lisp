# Pre-GSP / ACR / PMU Comparison: nvdriver vs GP107

**Purpose**: External reference comparison only. Does not imply GP107 support or automatic porting.
**Created**: 2026-12-11
**Verification State**: See manifest.json evidence_levels

## 1. Pre-GSP Firmware / Boot Path

| Topic | nvdriver Status | GP107 REA Status | Porting Decision |
|-------|-----------------|------------------|------------------|
| GSP-RM boot sequence | Waves 6-9 HANDOFF.md | PENDING GP107 analysis | Do not auto-port; extract GP107 firmware independently |
| VBIOS read through `fw::pci_rom_offset` | 0 for plain PCI ROM | PENDING | GP107 ROM layout may differ; analyze separately |
| Pre-GSP HALs | GM20x/GM107 path in PR #858 | PENDING | Do not reuse without GP107 verification |
| Peer BAR1 P2P enable | `RMDynBar1P2PEnable=1` + `RMDisableFeatureDisablement=1` | PENDING | GP107 PCIe layout may differ |
| GSP max RPC payload | 64 KiB for 20-54 KiB R620 controls | PENDING | GP107 RPC max may differ; derive from GP107 binary |
| `execute_gsp_boot_with_abi()` | generalized across Turing-Blackwell | PENDING | Do not assume GP107 compatibility |

> **Critical**: nvdriver waves 6-9 are documented for GV100/GA10x/AD10x. Do not auto-port boot path to GP107 without GP107-specific firmware extraction and analysis.

## 2. ACR (Async Copy Rectangle) / Memory Operations

| Topic | nvdriver Status | GP107 REA Status | Notes |
|-------|-----------------|------------------|-------|
| `ZERO_FB` / ATS | GB10/DGX Spark | PENDING | GP107 THP in-place fault policy separate |
| 2 MiB PMD coalescing | `coalesce_2m_pmd_base()` in `map_fault_page()` | PENDING | GP107 PDE0 coalescing may differ |
| `select_ats_service_mode()` | `PopulateInPlaceThp, MigratePageable` | PENDING | Service mode GP107-specific |
| 2 MiB PMD base coalescing | `coalesce_2m_pmd_base()` so physically contiguous 2 MiB map as PMD | PENDING | Requires GP107 page table analysis |

> **Critical**: Do not reuse ACR algorithms from GV100/AD107 for GP107. Each architecture has its own page table walk and PMD formatting.

## 3. PMU (Power Management Unit)

| Topic | nvdriver Status | GP107 REA Status | Porting Notes |
|-------|-----------------|------------------|---------------|
| Per-rail boot-voltage NAFLL cap | GV100 `v100_p0_gpc_ndiv` | PENDING | GP107 has its own clock dividers |
| HBM2 clock scaling | `v100_hbm_ndiv=82` for 1107 MHz | PENDING | GTX 1050 Ti uses GDDR5, not HBM2; different entirely |
| Multi-gen HBM2/HBM2e profiles | P100 (`p100_hbm_ndiv`), A100 (`ga100_hbm_ndiv`) | PENDING | GTX 1050 Ti has GDDR5, not HBM2 |
| Pascal GDDR5X timing | `gddr5x_timing_profile=0` | PENDING | GP107 is Pascal but GDDR5, not GDDR5X |
| VRAM sizing 3-tier | Maxwell `0x10f20c`, Pascal `0x100ce0` bitfield, Ampere+ `0x1183a4 << 20` | PENDING | GP107 VRAM layout from actual binary |

> **Critical**: GTX 1050 Ti (GP107) uses **GDDR5 memory**, not HBM2. Do not apply HBM2 overclocking or PMU profiles from V100/A100 to GP107.

## 4. Firmware / Falcon Analysis

| Topic | nvdriver Status | GP107 REA Status | Notes |
|-------|-----------------|------------------|-------|
| GV100 firmware paths | `nvidia/620.70.06/gsp_tu10x.bin`, `gsp_ga10x.bin` | PENDING | GP107 has its own firmware pack |
| Bootloader firmware names | `bootloader_firmware_name`, `booter_firmware_names` | PENDING | GP107 firmare may use different naming |
| Pre-GSP element framing | `frame_element_payload`, `parse_reply`, `element_pages` | PENDING | GP107 element framing may differ |
| `gsp_bringup.rs` | `execute_gsp_boot_with_abi()`, `reset_gsp_falcon_for_family` | PENDING | Family-specific; GP107 = Pascal family |
| `gsp_ucode.rs` | `bootloader_firmware_name`, `booter_firmware_names` | PENDING | Per-family ucode; not portable |

> **Critical**: nvdriver's firmware extraction (`tools/extract_gv100_firmware.py`) is GV100-specific. GP107 firmware must be extracted independently from the actual GPU's stock driver.

## 5. GPU Clock and Power Management

| Topic | nvdriver Status | GP107 REA Status | Notes |
|-------|-----------------|------------------|-------|
| `v100_hbm_ndiv=82` (1107 MHz) | GV100 HBM2 overclock | ❌ NOT APPLICABLE | GP107 uses GDDR5, not HBM2 |
| `v100_p0_gpc_ndiv=190` (default) | GV100 dynamic P0 | ❌ NOT APPLICABLE | GP107 has its own GPC NDIV |
| `p100_hbm_ndiv=62` (837 MHz) | P100 HBM2 overclock | ❌ NOT APPLICABLE | Different memory type |
| `ga100_hbm_ndiv` | A100 HBM2e | ❌ NOT APPLICABLE | Different architecture |
| GDDR5X timing profile | `gddr5x_timing_profile=0` | PENDING | GTX 1050 Ti is Pascal GDDR5, not GDDR5X |
| `force_pcie_gen=0` | PCIe link gen override | PENDING | GP107 PCIe layout may differ |

> **Critical**: GTX 1050 Ti uses GDDR5 memory, not HBM2 or GDDR5X. Clock tuning parameters from V100/A100/P100 are NOT applicable.

## 6. UVM Integration Differences

| Topic | nvdriver | GP107 REA | Porting Notes |
|-------|----------|-----------|---------------|
| `system_memory_pool_retain_mb` | `/sys/module/nvidia_uvm/parameters/system_memory_pool_retain_mb` | PENDING | GP107 may have different param |
| `force_p2p=0x11` | PCIe BAR1 P2P Read+Write | PENDING | GP107 PCIe P2P layout may differ |
| `dyn_bar1_p2p=1` | Dynamic BAR1 P2P | PENDING | Requires GP107 PCIe analysis |
| `nv_rs_sysmem_pool` | lock-guarded pool trim on client close | PENDING | GP107 UVM may have different pool mgmt |
| `nv_rs_rmapi_trim_page_pools_on_client_close()` | invoked on release | PENDING | GP107-specific UVM exit path |

> **Critical**: UVM memory pool and P2P configuration are highly version-and-chip-specific. Do not reuse nvdriver parameters for GP107 without verification.

## 7. Summary of Pre-GSP/ACR/PMU States

| Category | State | Justification |
|----------|-------|---------------|
| Pre-GSP boot path | `PENDING` | nvdriver waves 6-9 are GV100/GA10x/AD10x; GP107 needs independent analysis |
| ACR / memory ops | `PENDING` | Algorithms are architecture-specific; GP107 (GDDR5) differs from HBM2/Ada |
| PMU / power management | `PENDING` | GTX 1050 Ti GDDR5 ≠ HBM2/HBM2e/GDDR5X; dividers/limits differ |
| Firmware / falcon | `PENDING` | GV100 extraction (`extract_gv100_firmware.py`) not portable to GP107 |
| Clock / power tuning | `NOT_APPLICABLE` (for HBM2 params) | GP107 uses GDDR5; HBM2 params do not apply |
| UVM integration | `PENDING` | Pool sizes, P2P config, trim paths are chip-specific |

## 8. Engineering Recommendations

1. **Extract GP107 firmware from stock NVIDIA 580.178.04 driver** — do not use nvdriver's GV100 extraction tools
2. **Analyze GP107 BTF independently** — `uvm_mutex_t`, `uvm_spinlock_irqsave_t` field offsets from actual `.ko`
3. **Document GP107 memory type** — GDDR5, not HBM2; clock dividers and profiles are different
4. **Build GP107-specific PMU tables** from actual hardware registers, not nvdriver's V100/A100 tables
5. **Create GP107 ACR fault policy** from actual UVM fault handling, not GV100/AD107 templates
6. **Keep NVDRIVER_REFERENCE as external layer** — do not auto-port any pre-GSP/ACR/PMU results to GP107

> **Final**: All pre-GSP/ACR/PMU states remain `PENDING` or `NOT_APPLICABLE` until GP107-specific analysis is complete. Do not upgrade based on nvdriver results for other GPUs.