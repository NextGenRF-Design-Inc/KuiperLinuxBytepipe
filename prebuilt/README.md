# Prebuilt files

Three variant folders plus the files that do not depend on the variant.

```
basic/        stock bitstream          TX1 DDS at 0x84a0a000
dpd/          DPD bitstream            TX1 DDS at 0x84a04000
dpd_pl_fh/    DPD + PL hop generator   TX1 DDS at 0x84a04000
<root>        kernels, U-Boot, boot.scr, FSBLs -- variant agnostic
```

## The folders are keyed by address map, not by what the name suggests

**This is the one thing to understand before taking a file out of here.** The
folders group files by *which bitstream they fit*, because mixing across that
boundary is what breaks a board, and it breaks it silently.

A device tree names the address of each PL core. The ADI HDL moved the TX1 DDS
core between the generation that built `basic/` and the one that built `dpd/`
and `dpd_pl_fh/`:

| | TX1 DDS `reg` |
|---|---|
| `basic/` bitstream | `0x84a0a000` |
| `dpd/` and `dpd_pl_fh/` bitstreams | `0x84a04000` |

Put a `0x84a04000` device tree on a `basic/` bitstream and `cf_axi_dds` probes
an address the fabric does not implement. The reverse fails the same way. There
is no fallback image in `BOOT.BIN`, so if the board cannot be reached
afterwards, recovery means pulling the card.

**So a device tree lives in the folder whose bitstream it fits, even when its
name says otherwise.** `basic/system_boost.dtb` enables DPD — it carries
`adi,dac-full-scale-boost` — and it still lives in `basic/`, because its
addresses are the stock ones. It is a *DPD device tree for the stock
bitstream*, and that combination is the one this project's DPD results were
actually measured on. Likewise the three `system_boost_fh*.dtb` select
frequency-hopping modes and are in `basic/` for the same reason.

If you want DPD on the stock bitstream, you want `basic/system_boost.dtb` and
the `Image_dpd` kernel — not anything from `dpd/`.

## Check the probe address after any change

```
dmesg | grep cf_axi_dds
```

It prints the address it bound to. That is the cheapest confirmation that the
bitstream and the device tree agree, and it is worth doing every time.

## What is in each folder

### `basic/` — stock bitstream, `0x84a0a000`

| File | What |
|---|---|
| `BOOT_3CG.BIN` | XCZU3CG boot image |
| `BOOT_3EG.BIN` | XCZU3EG boot image |
| `3CG/system_top.xsa`, `3EG/system_top.xsa` | the XSAs those were built from |
| `system.dtb` | stock device tree, no DPD |
| `system_boost.dtb` | stock addresses **plus** `adi,dac-full-scale-boost` |
| `system_boost_fh0/1/2.dtb` | as above, `adi,fh-mode` 0, 1 and 2 instead of 3 |

### `dpd/` — DPD bitstream, `0x84a04000`

| File | What |
|---|---|
| `BOOT_3CG_dpd.BIN` | XCZU3CG boot image |
| `system_dpd.dtb` | matching device tree, with boost |

These two are a matched pair. There is no 3EG counterpart.

### `dpd_pl_fh/` — DPD + PL hop generator, `0x84a04000`

| File | What |
|---|---|
| `BOOT_3CG_dpd_pl_fh.BIN` | XCZU3CG boot image |
| `3CG/system_top.xsa` | the XSA it was built from |
| `system_dpd_pl_fh.dtb` | `system_boost.dtb` with TX1 moved to `0x84a04000` |
| `VARIANT.txt` | what the build was, and its achieved timing |

Adds `bytepipe_hop_gen` on the hop pin. It is **inert until armed** — a board
running this behaves as one without it until the host deliberately arms it.
Controls are EMIO: `gpio_o[52]` selects the PL source, `gpio_o[53]` arms, and
`gpio_o[87:64]` is the half-period in 100 MHz clocks. See `hdl/VARIANTS.md`.

### Root — variant agnostic

| File | Why it is not in a variant folder |
|---|---|
| `Image` | stock kernel; takes its addresses from the device tree |
| `Image_dpd` | DPD kernel; likewise, so it works on **any** of the three |
| `u-boot.elf`, `boot.scr` | no knowledge of the PL address map |
| `zynqmp_fsbl_3cg.elf`, `zynqmp_fsbl_3eg.elf` | per part, not per variant |

`Image_dpd` being agnostic is the useful consequence: to add DPD to a working
board, install the kernel alone and leave the bitstream where it is.

## Test status

"Tested" here means run on a board and observed, not built and checked over.

| File | Tested | Evidence |
|---|---|---|
| `basic/BOOT_3CG.BIN` | **yes** | ran on the bench 3CG board up to 2026-12-17; `cf_axi_dds` bound at `0x84A0A000`; this project's DPD results were measured on it |
| `basic/3CG/system_top.xsa` | **yes** | it is what that BOOT.BIN was built from |
| `basic/system.dtb` | **yes** | boots; stock configuration |
| `basic/system_boost.dtb` | **yes** | installed and running 2026-12-17; `tx1_dpd_init_config` read `enable: 1` |
| `basic/system_boost_fh0/1/2.dtb` | **no** | differ from `system_boost.dtb` only in `adi,fh-mode`; none has been booted |
| `basic/BOOT_3EG.BIN`, `basic/3EG/system_top.xsa` | **no** | no XCZU3EG board on this bench |
| `dpd/BOOT_3CG_dpd.BIN`, `dpd/system_dpd.dtb` | **claimed** | `README_dpd.md` records this pair as byte-identical to the 2026-12-03 boot image used in the kernel-0010 work that reached about −42 dBc. Not re-verified since, and not booted in the session that created this layout |
| `dpd_pl_fh/*` | **yes** | 2026-12-17: booted, `cf_axi_dds` bound at `0x84A04000`, every PL core probed, and the hop generator measured at three half-periods an octave apart, all matching 100 MHz |
| `Image_dpd` | **yes** | the kernel running on the bench board |
| `Image` | **assumed** | stock ADI kernel, not separately exercised here |
| `u-boot.elf`, `boot.scr`, FSBLs | **yes** | every boot on this bench uses them |

`Image_dpd.WRONG-no-0010` is deliberately **not** tracked. It is a kernel built
without patch 0010 and is kept on disk only so its hash can be recognised if it
turns up on a card. Do not install it.

Detailed DPD notes, including what the ACPR figures actually ran on, are in
[`README_dpd.md`](README_dpd.md).
