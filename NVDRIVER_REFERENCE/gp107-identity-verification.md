# GP107 Identity Verification

**Purpose**: Document the factual identity of the target GPU for this investigation.
**Verification State**: `NOT_VERIFIED` — requires actual hardware PCI/subsystem readout.
**Created**: 2026-12-11

> **Critical**: Do not assume or auto-assign PCI IDs. Each must be verified from actual hardware or firmwaresupplied binary baselines.

## 1. Target Specification

| Field | Value | Source | Verification Status |
|-------|-------|--------|---------------------|
| **Model** | GTX 1050 Ti | Product branding | ✅ Known from specification |
| **Chip** | GP107 | NVIDIA Pascal silicon | ✅ Known from GPU specs |
| **Architecture** | Pascal | NVIDIA GPU generation | ✅ Known from chip family |
| **Vendor ID** | 0x10de | PCI SIG | ✅ Known from NVIDIA |
| **Device ID** | `PENDING` | Actual hardware PCI config | ❌ NOT_VERIFIED — requires `lspci` or equivalent |
| **Subsystem Vendor ID** | `PENDING` | Actual hardware | ❌ NOT_VERIFIED |
| **Subsystem Device ID** | `PENDING` | Actual hardware | ❌ NOT_VERIFIED |
| **PCI Revision** | `PENDING` | Actual hardware PCI config | ❌ NOT_VERIFIED |
| **VBIOS Version** | `PENDING` | Firmware extraction from stock driver | ❌ NOT_VERIFIED |
| **VBIOS SHA-256** | `NOT_LOADED` | SHA-256 of VBIOS ROM image | ❌ NOT_LOADED |
| **Board ID / SKU** | `PENDING` | Firmware/BIOS data | ❌ NOT_VERIFIED |
| **Serial Number** | `NOT_RECORDED` | Physical hardware — do not publish | ⚠️ Privacy consideration |

## 2. Documented (but unverified) PCI IDs from Community

| ID Format | Reported Value | Source | Confidence |
|-----------|---------------|--------|------------|
| `10de:1c80` | GP107 [GTX 1050 Ti] | Various online databases | 📋 Not verified for this specific unit |
| `10de:1c82` | GP107 [GTX 1050 Ti] | Various online databases | 📋 Not verified for this specific unit |
| `10de:1c84` | GP107M [Laptop variant] | Various online databases | 📋 Different revision (mobile) |

> **Do not use** any of the above as confirmation for this investigation. Each must be verified from the actual unit's PCI configuration space.

## 3. Verification Method

To verify GP107 identity for this investigation:

1. **PCI Configuration Read**:
   ```
   lspci -v -s <device-address>
   # Or: setpci -H0 -B<bus><dev>.<func>
   ```
   Record: Vendor, Device, Class, Revision, PROG, REV

2. **BIOS / VBIOS Extraction** (from stock NVIDIA 580.178.04 driver):
   - Extract VBIOS ROM from the `.ko` or installshield
   - Compute SHA-256 of the extracted ROM
   - Record version string from VBIOS header

3. **Subsystem IDs** (from lspci or Windows Device Manager):
   - Subsystem Vendor ID
   - Subsystem Device ID
   - These can differ from primary IDs

4. **Physical Inspection** (if applicable):
   - Board markings
   - Memory type (GDDR5 for GP107 vs HBM2 for other Pascal)
   - cooler / PCB revision

## 4. Evidence State

| Evidence Type | State | Justification |
|--------------|-------|---------------|
| GPU chip identity (GP107) | `NOT_VERIFIED` | Requires actual PCI/subsystem readout |
| Device ID (`10de:**`) | `PENDING` | Community-reported; not verified for this unit |
| VBIOS version/hash | `NOT_LOADED` | No extraction performed yet |
| Board ID / SKU | `NOT_VERIFIED` | Requires firmware analysis |
| Serial number | `NOT_RECORDED` | Deliberately not recorded for privacy |

> **Next Engineering Task**: Extract and verify actual GPU identity from hardware or stock driver firmware before upgrading any evidence level.

## 5. Architectural Separation Reminder

| GPU | Chip | Architecture | Evidence State |
|-----|------|-------------|----------------|
| **GTX 1050 Ti (this investigation)** | GP107 | Pascal | `NOT_VERIFIED` (this investigation) |
| GTX 1070 / GTX 1070 Ti | GP104 | Pascal | Separate; results NOT applicable |
| RTX 4060 | AD107 | Ada Lovelace | ❌ Not GP107; 77/77 CUDA parity is AD107-only |
| GTX 1080 Ti | GP102 | Pascal | Separate die; results NOT applicable |

> **Key**: Do not conflate GP107 with GP104 or AD107. Each is a separate die with different silicon, memory controllers, and firmware interfaces.