# Prebuilt files

Three variant folders plus the files that do not depend on the variant.

```
basic/        no DPD, no hopping       TX1 DDS at 0x84a04000
dpd/          DPD bitstream            TX1 DDS at 0x84a04000
dpd_pl_fh/    DPD + PL hop generator   TX1 DDS at 0x84a04000
<root>        kernels, U-Boot, boot.scr, FSBLs -- variant agnostic

basic/legacy-0x84a0a000/   the previous ADI HDL generation, kept intact
```

## The folders are keyed by address map

**This is the one thing to understand before taking a file out of here.** A
device tree names the address of each PL core, and a tree that does not match
the installed bitstream makes `cf_axi_dds` bind an address the fabric does not
implement. It fails silently, and `BOOT.BIN` has no fallback image, so if the
board cannot be reached afterwards, recovery means pulling the card.

Everything in the three variant folders is now on **`0x84a04000`**, built from
the same ADI HDL generation, so a tree from any of them fits a bitstream from
any of them. What does *not* fit is anything under
`basic/legacy-0x84a0a000/`.

After any change:

```
dmesg | grep cf_axi_dds
```

It prints the address it bound to. Cheapest confirmation there is.

## `basic/legacy-0x84a0a000/` — why it is still here

The previous `BOOT_3CG.BIN` and its device trees put TX1 at `0x84a0a000`. They
are **the most thoroughly exercised artifacts in this repository** — this
project's DPD results, including the 10.75 dB ACPR figure, were measured on
that bitstream with `system_boost.dtb` and the `Image_dpd` kernel.

They were moved rather than deleted because replacing the bitstream does not
retroactively make them wrong; it makes them *a matched set for a different
bitstream*. The whole set moved together, including the 3EG pair, so nothing in
there can be mispaired with anything outside it.

`basic/legacy-0x84a0a000/BOOT_3EG.BIN` has still never been run on a board. The
**current-HDL** 3EG pair in `basic/` has — see the test status below.

## What is in each folder

### `basic/` — no DPD, no hopping

| File | Notes |
|---|---|
| `BOOT_3CG.BIN` | built from `3CG/system_top.xsa` |
| `BOOT_3EG.BIN` | built from `3EG/system_top.xsa` |
| `3CG/system_top.xsa`, `3EG/system_top.xsa` | the `basic` variant from current source |
| `system.dtb` | stock tree, no DPD |
| `system_boost.dtb` | adds `adi,dac-full-scale-boost` |
| `system_boost_fh0/1/2.dtb` | as above with `adi,fh-mode` 0, 1 and 2 |

The boost trees sit here, not in `dpd/`, because DPD comes from the **kernel and
the device tree**, not from the bitstream — `axi_adrv9001` has no DPD parameter.
`basic/BOOT_3CG.BIN` + `basic/system_boost.dtb` + `Image_dpd` is a complete DPD
configuration.

### `dpd/` — DPD bitstream

`BOOT_3CG_dpd.BIN`, `BOOT_3EG_dpd.BIN` and `system_dpd.dtb`.

**`BOOT_3EG_dpd.BIN` is a byte-identical copy of `basic/BOOT_3EG.BIN`**, and
that is deliberate. `basic` and `dpd` are the same bitstream under the current
build system — nothing in the PL enables DPD — so there is no distinct 3EG
image to build. The copy exists so this folder is complete and
`use-prebuilt-boot-bin.sh` works for every variant and model pair. Check it with
`md5sum`: if the two ever stop matching, one of them was rebuilt and the pairing
needs re-establishing.

`BOOT_3CG_dpd.BIN` is **not** a copy of `basic/BOOT_3CG.BIN` — it is an older
artifact from the DPD work with a genuinely different bitstream. A `dpd` 3CG
build from current source would equal `basic/BOOT_3CG.BIN`.

### `dpd_pl_fh/` — DPD + PL hop generator

`BOOT_3CG_dpd_pl_fh.BIN` and `BOOT_3EG_dpd_pl_fh.BIN`, `3CG/` and `3EG/`
XSAs, `system_dpd_pl_fh.dtb` and
`VARIANT.txt`. Adds `bytepipe_hop_gen` on the hop pin, **inert until armed** —
`gpio_o[52]` selects the PL source, `gpio_o[53]` arms, `gpio_o[87:64]` is the
half-period in 100 MHz clocks. See `hdl/VARIANTS.md`.

### Root — variant agnostic

`Image`, `Image_dpd`, `u-boot.elf`, `boot.scr` and both FSBLs. Kernels take
their addresses from the device tree, so `Image_dpd` runs on any of the three —
which is what makes "install the kernel alone" the cheap way to add DPD to a
working board. FSBLs are per part, not per variant.

## SATA, USB 3.0 and DisplayPort fix (2026-12-30)

All seven **current-HDL** device trees here carry two changes inside
`ahci@fd0c0000`, applied with `sw/patch-sata-dtb.py` and each verified by a dtc
diff showing exactly nine added lines and one changed one:

* the psgtr protocol-instance cell `0` -> `1`. The specifier is
  `<lane, phy_type, instance, refclk>`, so the old value asked for `SATA_0` on
  lane 1 while `icm_matrix[1]` permits only `SATA_1`, and `xpsgtr_xlate()`
  returned -EINVAL.
* the eight `ceva,p[01]-*` OOB timing properties, without which `ahci_ceva`
  returns -EINVAL and reports it only through `dev_warn`.

`sw/bytepipe.dts` carries the same two changes, and a build from it agrees with
the patched blobs property-for-property inside that node (`phys` differs only in
the `&psgtr` phandle, which is per-tree).

**`basic/legacy-0x84a0a000/` was deliberately left untouched.** It is a matched
set for a different bitstream and the artifacts this project's DPD and ACPR
figures were measured on; patching it would both break the guarantee that
nothing in it can be mispaired with anything outside and overwrite a measured
record.

### The kernel half: `Image_psgtr` and `Image_dpd_psgtr`

The device-tree change alone does **not** fix SATA -- it moves the failure from
the phy lookup to `PLL lock timeout`. The rest is in the kernel:
`CONFIG_COMMON_CLK_VC5=y` plus
`sw/0004-clk-versaclock5-let-an-output-reparent-to-its-own-FOD.patch`. Without
the patch the VersaClock's outputs stay chained off fod0 and USB 3.0 and SATA
see a 27 MHz PS-GTR reference instead of 52 and 125 MHz.

`Image` and `Image_dpd` are **left exactly as they were**, because `Image_dpd`
is the kernel this project's DPD results were measured on. The fixed kernels are
added alongside:

| Kernel | size | md5 | `BytePipe 0010` | VC5 driver |
|---|---|---|---|---|
| `Image` | 38,539,776 | `2c52a68d0f8e` | 0 | yes |
| `Image_dpd` | 38,605,312 | `1591bb0cd16a` | 4 | **no** |
| `Image_psgtr` | 38,670,848 | `29b685f06e9c` | 0 | yes |
| `Image_dpd_psgtr` | 38,670,848 | `5260feef2c30` | **4** | yes |

Counts are `strings -n 8 <file> | grep -c 'BytePipe 0010'` and
`strings <file> | grep -c 'idt,5p49v5935'`.

**Two cautions about that table.** `Image` already carried the VC5 driver and
`Image_dpd` never did, so the two shipped kernels were built from different
configs -- worth knowing before assuming they differ only by the DPD patches.
And **the VC5 column cannot prove the reparent patch**: it only shows the driver
is compiled in. The reparent change adds no string. The one proof is the clock
rates on a running board, below.

Both fixed kernels are `6.1.70-psgtr` and both are built from tag `2023_r2_p1`;
`Image_dpd_psgtr` additionally carries the same navassa stack as `Image_dpd`,
which is why its `BytePipe 0010` count is 4, matching it.

### Test status of this fix

| File | SATA DT fix | Kernel fix | Booted |
|---|---|---|---|
| `dpd_pl_fh/system_dpd_pl_fh.dtb` + `Image_dpd_psgtr` | yes | yes | **yes -- measured, see below** |
| `basic/system.dtb`, `system_boost*.dtb` (5) | yes | n/a | **no** |
| `dpd/system_dpd.dtb` | yes | n/a | **no** |
| `Image_psgtr` | n/a | yes | **no** |
| `basic/legacy-0x84a0a000/*` (5) | **no, by design** | n/a | n/a |

Measured 2026-12-30 on an XCZU3CG board booting Kuiper from SD, with
`BOOT.BIN` left on `dpd_pl_fh` and only the kernel and tree replaced:

```
out1  27000000 parent=fod0      out3  52000000 parent=fod2
out2  27000000 parent=fod1      out4 125000000 parent=fod3
PLL lock timeouts: 0
fd400000.phy xilinx-psgtr   fd4a0000.display zynqmp-display
fd0c0000.ahci ahci-ceva     ff9d0000.usb     dwc3-xilinx
ahci-ceva: AHCI 0001.0301 32 slots 2 ports 6 Gbps -- ata1, ata2
udc fe200000.usb super-speed      drm card0-DP-1
```

All four outputs reached their intended rates on their own FODs, which is the
only direct evidence that the reparent patch works. The radio was unaffected:
ADRV9002 Rev 12.0, five PL cores with TX1 DDS at `0x84a04000`, nine IIO entries,
twelve `dpd` debugfs attributes.

`ata1`/`ata2` report `SATA link down` and the DP connector finds no mode because
nothing is plugged into either; `udc` shows `not attached` for the same reason.
**Nothing past the physical layer is proven** -- that needs a drive, a monitor
and a USB host cable.

`basic` and `dpd` were not booted with the fix because that needs a `BOOT.BIN`
swap, and this folder has no fallback image: if the board does not come back,
recovery is pulling the card. Their trees took the identical `+9/-1` patch.

## Test status

"Tested" means run on a board and observed, not built and checked over.

| File | Tested | Evidence |
|---|---|---|
| `basic/BOOT_3CG.BIN` | **yes** | 2026-12-17: booted, every PL core bound at the expected address, 16 384 I/Q pairs captured off RX1 with live content, LO set and read back at 2.4, 2.45 and 3.5 GHz |
| `basic/BOOT_3EG.BIN` | **yes** | 2026-12-17: booted on an XCZU3EG board, all five PL cores bound at the expected addresses, eight IIO devices, four channels at 61.44 MSPS / 40 MHz, both receivers streaming live samples |
| `basic/3EG/system_top.xsa` | **yes** | the BOOT.BIN above was built from it |
| `basic/3CG/system_top.xsa` | **yes** | the BOOT.BIN above was built from it; its bitstream md5 agrees with the `impl_1` output and with the copy bootgen embedded |
| `basic/system_boost.dtb` | **yes** | byte-identical to the tree running on the bench board when TX1 bound at `0x84A04000` |
| `basic/system.dtb` | **no** | the same 4-byte TX1 patch as `system_boost.dtb`, verified by `dtc` diff but not booted |
| `basic/system_boost_fh0/1/2.dtb` | **no** | as above; they differ from `system_boost.dtb` only in `adi,fh-mode` |
| `dpd/BOOT_3EG_dpd.BIN` | **configuration only — no RF** | 2026-12-28: booted on an XCZU3EG board **with `dpd/system_dpd.dtb` and `Image_dpd`** — cores bound with TX1 at `0x84A04000`, the `BytePipe 0010` port-switch message present, `adi,dac-full-scale-boost` live on `tx@1`, `tx1_dpd_init_config` reading `enable: 1` with `lutSize 1, model 4`, eight IIO devices. These same bytes had already run as `basic/BOOT_3EG.BIN` on 2026-12-17 with four channels streaming, which covered the bitstream; this run covers the DPD configuration |
| `dpd/BOOT_3CG_dpd.BIN`, `dpd/system_dpd.dtb` | **claimed** | `README_dpd.md` records this pair as byte-identical to the 2026-12-03 image used in the kernel-0010 work that reached about −42 dBc. Not re-verified |
| `dpd_pl_fh/BOOT_3EG_dpd_pl_fh.BIN`, `dpd_pl_fh/3EG/system_top.xsa` | **yes** | 2026-12-17: booted on an XCZU3EG board, all five PL cores bound, and the hop generator measured 167 / 83 / 41 ms at the three half-periods |
| `dpd_pl_fh/*` (3CG) | **yes** | 2026-12-17: booted, all cores bound at `0x84A04000`, and the hop generator measured at three half-periods an octave apart, all matching 100 MHz |
| `Image_dpd` | **yes** | the kernel running on the bench board |
| `Image` | **assumed** | stock ADI kernel, not separately exercised |
| `u-boot.elf`, `boot.scr`, FSBLs | **yes** | every boot on this bench uses them |
| `basic/legacy-0x84a0a000/BOOT_3CG.BIN` and its trees | **yes, extensively** | the bitstream this project's DPD and ACPR results were measured on |
| `basic/legacy-0x84a0a000/BOOT_3EG.BIN`, `3EG/system_top.xsa` | **no** | no XCZU3EG board has been available |

### What "tested" means for the dpd rows, and what it does not

**No DPD performance has been measured on any of these artifacts.** The dpd rows
record that the configuration comes up: cores bound at the right address, the
`BytePipe 0010` port-switch message present, `adi,dac-full-scale-boost` live in
the device tree, and `tx1_dpd_init_config` reading `enable: 1`. Every one of
those is a register or device-tree read with **the transmitter `primed` at
−40 dB and nothing radiating**.

What that does *not* establish: ACPR, any before/after comparison, LUT
convergence, or whether the predistorter improves anything. The project's
performance figures — about −42 dBc, and 10.75 dB ACPR — are from 2026-12-03 and
earlier, on different artifacts, and nothing since has touched them.

**DPD being armed is not DPD working.** Treat these rows as "it boots into the
DPD configuration", which is what they say and all they say.

### A note on how the I/Q test was judged

`iio_readdev` exits 0 and returns the full byte count even when the radio is
delivering nothing — the first capture on this bitstream was 65 536 bytes of
zeros. **Check the samples, not the exit code.** The capture that counted had
31 and 42 distinct values on I and Q, differing buffer halves, and a spectral
peak 24.9 dB above the median near DC, which is what an idle receiver looks
like. The radio has to be in `rf_enabled`, and under a hopping profile it will
not go there on command.

`Image_dpd.WRONG-no-0010` is deliberately **not** tracked: a kernel built
without patch 0010, kept on disk only so its hash can be recognised if it turns
up on a card. Do not install it.

Detailed DPD notes are in [`README_dpd.md`](README_dpd.md).
