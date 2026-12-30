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
that bitstream with `system_boost.dtb` and the kernel now called
`Image_dpd.pre-psgtr`.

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

**Before measuring anything received on this variant**, read "The RX1A/RX2A LNAs
are off by default" below: the carrier's LNAs sit in the A-input paths, are off
at power-on, and cost about 35 dB on-vs-off. `basic` also boots with both
transmitters `rf_enabled` at -10 dB.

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

`Image`, `Image_dpd`, `Image.pre-psgtr`, `Image_dpd.pre-psgtr`, `u-boot.elf`,
`boot.scr` and both FSBLs. Kernels take their addresses from the device tree, so
`Image_dpd` runs on any of the three variants — which is what makes "install the
kernel alone" the cheap way to add DPD to a working board. FSBLs are per part,
not per variant.

**`Image` and `Image_dpd` carry the PS-GTR fix as of 2026-12-30**; the kernels
they replaced are the `.pre-psgtr` pair, kept so the 2026-12-03 DPD measurement
record stays identifiable. Identify a kernel by md5, not by filename — the names
changed and the bytes did not.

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

### The kernel half: `Image` and `Image_dpd` are now the FIXED kernels

The device-tree change alone does **not** fix SATA -- it moves the failure from
the phy lookup to `PLL lock timeout`. The rest is in the kernel:
`CONFIG_COMMON_CLK_VC5=y` plus
`sw/0004-clk-versaclock5-let-an-output-reparent-to-its-own-FOD.patch`. Without
the patch the VersaClock's outputs stay chained off fod0 and USB 3.0 and SATA
see a 27 MHz PS-GTR reference instead of 52 and 125 MHz.

**`Image` and `Image_dpd` ARE the fixed kernels as of 2026-12-30**, so every
script that installs `prebuilt/Image` or `prebuilt/Image_dpd` now installs a
kernel on which DisplayPort, USB 3.0 and SATA probe. No script changed: they
already referenced these two names, which is the point of renaming rather than
adding.

The kernels they replaced are kept as `Image.pre-psgtr` and
`Image_dpd.pre-psgtr`, because `Image_dpd.pre-psgtr` is the kernel this
project's **2026-12-03** DPD results were measured on and replacing a filename
does not make a measured record wrong. Identify any of the four by md5, never by
name:

| Kernel | size | md5 | `BytePipe 0010` | VC5 driver | `uname -r` |
|---|---|---|---|---|---|
| `Image` | 38,670,848 | `29b685f06e9c` | 0 | yes | `6.1.70-psgtr` |
| `Image_dpd` | 38,670,848 | `5260feef2c30` | **4** | yes | `6.1.70-psgtr` |
| `Image.pre-psgtr` | 38,539,776 | `2c52a68d0f8e` | 0 | yes | `6.1.70-g2e8908932dfd-dirty` |
| `Image_dpd.pre-psgtr` | 38,605,312 | `1591bb0cd16a` | 4 | **no** | `6.1.70-35304-g2e8908932dfd-dirty` |

Counts are `strings -n 8 <file> | grep -c 'BytePipe 0010'` and
`strings <file> | grep -c 'idt,5p49v5935'`.

**Two cautions about that table.** `Image.pre-psgtr` already carried the VC5
driver and `Image_dpd.pre-psgtr` never did, so the two previously shipped
kernels were built from different configs -- worth knowing before assuming they
differ only by the DPD patches. And **the VC5 column cannot prove the reparent
patch**: it only shows the driver is compiled in. The reparent change adds no
string. The one proof is the clock rates on a running board, below.

Both fixed kernels are `6.1.70-psgtr` and both are built from tag `2023_r2_p1`;
`Image_dpd` additionally carries the same navassa stack as its predecessor,
which is why its `BytePipe 0010` count is 4.

### Test status of this fix

| File | SATA DT fix | Kernel fix | Booted |
|---|---|---|---|
| `dpd_pl_fh/system_dpd_pl_fh.dtb` + `Image_dpd` | yes | yes | **yes -- measured, see below** |
| `basic/system.dtb` + `basic/BOOT_3CG.BIN` + `Image` | yes | yes | **yes -- 3CG, 2026-12-30** |
| `basic/system_boost.dtb` + `Image_dpd` | yes | yes | **yes -- all DPD/FH figures below** |
| `basic/system_boost_fh2.dtb` | yes | n/a | **yes -- 3CG, 2026-12-30** |
| `basic/system_boost_fh0.dtb`, `_fh1.dtb` | yes | n/a | **no -- and now redundant, see below** |
| `dpd/system_dpd.dtb` | yes | n/a | **no** |
| `Image` (fixed) | n/a | yes | **yes -- 3CG, 2026-12-30** |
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
| `basic/system_boost.dtb` | **yes -- and it is the DPD/FH measurement tree** | md5 `90e7b63d4513ff51b99ee146fe70e4c3`, confirmed live on the bench board's `/boot/system.dtb`. Every DPD and frequency-hopping figure in this project from 2026-12-30 was measured on it |
| `basic/system.dtb` | **yes** | 2026-12-30 on an XCZU3CG (eMMC CID serial `0x32f5e09a`) with `basic/BOOT_3CG.BIN` and `Image` (md5 `29b685f0…`, the fixed kernel), all three md5-confirmed live (`541a3c0c…`, `9e2ffa67…`, `29b685f0…`). Radio and all PL cores bound, all four PS-GTR devices bound, VersaClock at 27/27/52/125 MHz, `ahci-ceva` at 6 Gbps. **First boot of this tree, and of that triple**. RF over cabled loopback also measured on this triple -- see "RF through the ELB cables" below |
| `basic/system_boost_fh2.dtb` | **yes** | 2026-12-30 on an XCZU3CG, md5 `27de5c825f80dde76da6ef21d56227b3`: ADRV9002 Rev 12.0, nine IIO devices, **0 probe errors**, five PL cores with TX1 DDS at `0x84a04000`, all four PS-GTR devices bound |
| `basic/system_boost_fh0.dtb`, `_fh1.dtb` | **no, and largely redundant** | they differ from `system_boost.dtb` only in `adi,fh-mode`, and **`fh_mode` turned out to be a runtime debugfs knob** -- the device tree's `adi,fh-mode` only matters at probe, so hop modes are selected at run time without a DTB swap or a reboot. Kept because the probe-time value still decides what the driver accepts (a mode-3 tree is the only one that may carry `adi,fh-hop-signal-2`) |
| `dpd/BOOT_3EG_dpd.BIN` | **configuration only — no RF** | 2026-12-28: booted on an XCZU3EG board **with `dpd/system_dpd.dtb` and the kernel now called `Image_dpd.pre-psgtr`** — cores bound with TX1 at `0x84A04000`, the `BytePipe 0010` port-switch message present, `adi,dac-full-scale-boost` live on `tx@1`, `tx1_dpd_init_config` reading `enable: 1` with `lutSize 1, model 4`, eight IIO devices. These same bytes had already run as `basic/BOOT_3EG.BIN` on 2026-12-17 with four channels streaming, which covered the bitstream; this run covers the DPD configuration |
| `dpd/BOOT_3CG_dpd.BIN`, `dpd/system_dpd.dtb` | **claimed** | `README_dpd.md` records this pair as byte-identical to the 2026-12-03 image used in the kernel-0010 work that reached about −42 dBc. Not re-verified |
| `dpd_pl_fh/BOOT_3EG_dpd_pl_fh.BIN`, `dpd_pl_fh/3EG/system_top.xsa` | **yes** | 2026-12-17: booted on an XCZU3EG board, all five PL cores bound, and the hop generator measured 167 / 83 / 41 ms at the three half-periods |
| `dpd_pl_fh/*` (3CG) | **yes, and now with RF** | 2026-12-17: booted, all cores bound at `0x84A04000`, hop generator measured at three half-periods an octave apart, all matching 100 MHz. 2026-12-30: `BOOT_3CG_dpd_pl_fh.BIN` (md5 `14c99d2562d8fc8f6d7df0389f6bb8e5`) confirmed live as the bench board's `/boot/BOOT.BIN` for every DPD and hopping measurement below |
| `Image_dpd` | **yes -- and it is the DPD measurement kernel** | md5 `5260feef2c30529fbaccaf4cda62537c`, confirmed live on the bench board's `/boot/Image`. Every DPD/FH figure below was measured on it |
| `Image` | **yes** | 2026-12-30 on an XCZU3CG, md5 `29b685f06e9c38adc7f1f41a0c51ba25`, reporting `6.1.70-psgtr`, with all four PS-GTR devices bound |
| `Image_dpd.pre-psgtr` | **yes** | the kernel the 2026-12-03 work ran on. Superseded, kept so that record stays identifiable by hash |
| `Image.pre-psgtr` | **assumed** | stock ADI kernel, not separately exercised |
| `u-boot.elf`, `boot.scr`, FSBLs | **yes** | every boot on this bench uses them |
| `basic/legacy-0x84a0a000/BOOT_3CG.BIN` and its trees | **yes, extensively** | the bitstream this project's DPD and ACPR results were measured on |
| `basic/legacy-0x84a0a000/BOOT_3EG.BIN`, `3EG/system_top.xsa` | **no** | no XCZU3EG board has been available |

### DPD performance HAS now been measured on these artifacts (2026-12-30)

The previous version of this section said **"No DPD performance has been
measured on any of these artifacts"** and that the project's figures were from
2026-12-03 on different artifacts. **That is now false**, and the artifacts are
identified by hash rather than by name:

```
/boot/BOOT.BIN    14c99d2562d8fc8f6d7df0389f6bb8e5  = dpd_pl_fh/BOOT_3CG_dpd_pl_fh.BIN
/boot/system.dtb  90e7b63d4513ff51b99ee146fe70e4c3  = basic/system_boost.dtb
/boot/Image       5260feef2c30529fbaccaf4cda62537c  = Image_dpd
```

All three read back off the running bench board, an XCZU3CG (eMMC CID serial
`0x2e2cb508`), so this is an exact prebuilt triple and the results below are
reproducible from this folder alone.

**Quote the ACPR geometry with every figure below:** 40 MHz span, 9 MHz channel,
+-10 MHz offsets, reference level 0, analog attenuation -6 dB, `user_dpd` at
61.44 MSPS. The 100 MHz / 10 MHz / 11 MHz geometry is a different definition and
returns a lower number for the same state.

| What | DPD off | DPD on | improvement |
|---|---|---|---|
| 4.8 GHz static | -33.87 / -34.22 | -44.84 / -44.00 | **10.97 / 9.79 dB** |
| best region bank (4756 MHz) | - | - | **11.75 / 11.51 dB** |
| per-region DPD while hopping, mode 2 | - | - | **11.18 / 10.59 dB** at 4756 |
| per-region DPD while hopping, mode 3 (dual hop) | - | - | **10.42 / 9.75 dB** at 4756 |

Seven region banks were trained across 4455-4892 MHz and each hopped frame takes
its own region's bank, in both LO-retune modes. Per-frame attenuation also works:
seven distinct values were applied, flattening channel power from a 7.51 dB
spread to **0.78 dB**.

**Every figure is a LOWER BOUND.** At these settings the corrected adjacent
channel rests about 0.3 dB above the analyser noise floor, and across all seven
anchors the measured improvement equals the available dynamic range
`(channel power - floor) - |DPD off|` to within 0.4 dB. The band's shape is
therefore the PA's 7.4 dB output profile and the instrument's floor, not DPD's
ceiling.

**Two things these artifacts do NOT do.** The LO-mux hop modes (0 and 1) apply
**no** per-entry hop attenuation at all -- the frame comes up at the parked
minimum, 34 dB colder than the table asks -- so per-region DPD cannot be measured
in them. And `basic/system_boost_fh0.dtb` / `_fh1.dtb` are not how you select a
hop mode: `fh_mode` is a runtime debugfs knob.

### What the dpd 3EG rows mean, and what they do not

The 3EG dpd rows below still record configuration only: cores bound at the right
address, the `BytePipe 0010` port-switch message present,
`adi,dac-full-scale-boost` live in the device tree, and `tx1_dpd_init_config`
reading `enable: 1`. Every one of those is a register or device-tree read with
**the transmitter `primed` at -40 dB and nothing radiating**. No XCZU3EG board
has had RF applied. **DPD being armed is not DPD working** -- for those rows,
treat them as "it boots into the DPD configuration", which is all they say.

### The TCXO is on by a hardware default, not by anything in this folder

Verified 2026-12-30 on a fresh boot of `basic/BOOT_3CG.BIN` +
`basic/system.dtb` + `Image`, before any GPIO write: all twelve analog GPIOs
read `dir=0 val=0`, **AGPIO7 included**, and `adrv9002-phy Rev 12.0` still
initialised with zero `spi0.0` failures. So that triple is **self-sufficient** --
it does not depend on anything in a rootfs to bring the reference up.

Recorded because the inverse would be a trap: if the reference had been asserted
before that boot, every row above would have silently depended on a file that is
not in this repository. What no artifact here guarantees is the hardware default
itself.

**What AGPIO7 does is contested between the two knowledge bases** -- one has it
as the TCXO *enable* (high = oscillator on), the other as a TCXO/external-clock
*select*. They are not equally supported: the enable reading has measurements
behind it, including a 69 dB collapse attributed to driving it low, and the
select reading has none that could be found. Not resolved here, and the pin was
never driven low. Treat driving AGPIO7 as dangerous either way, and note its
direction is **per nibble** -- setting a direction on AGPIO4, 5 or 6 leaves
AGPIO7 an output too.

### The RX1A/RX2A LNAs are off by default, and that invalidates any absolute level

**Read this before quoting any received power measured through an A input.**

The HDK carrier has a TQP3M9035 LNA in front of **each receiver's A input** —
RX1A (J7) and RX2A (J13). The B inputs (J5, J9) bypass them. **The LNAs are off
by default**, and an off LNA costs about **20 dB of insertion loss**, so on-vs-off
is roughly **35 dB at 2.45 GHz**. Measured here on an XCZU3CG: **20.0 dB** of RX1
noise floor between the enable high and low, back to back with only the enable
register changed.

An off LNA is **not** a fixed attenuator — its path is nonlinear, so a level taken
with it off cannot be corrected by adding a constant.

**This misleads in a specific and expensive way.** On 2026-12-30, with the RX1 LNA
off, TX1 produced *nothing measurable* at either receiver on this variant, even at
0 dB attenuation, and was written up as a dead transmitter. With the RX1 LNA on,
its tone sits **+20.5 dB above the floor** and tracks its attenuator. The
transmitter was fine; the receiver was 35 dB deaf. Expect an off LNA to look like
a transmitter or cable fault.

The enables are **ADRV9002 analog GPIOs**, not the ORx GPIOs, and which ones
depends on board revision — read the strap on PS MIO3/MIO2/MIO0:

| Strap | Revision | RX1 LNA | RX2 LNA |
|---|---|---|---|
| 7 | HwVer 2 | AGPIO6 | AGPIO5 |
| 3 | HwVer 3 | AGPIO1 | AGPIO9 |

They are driven through the driver's debugfs (`agpioN_direction`, `agpioN_value`).
Two cautions:

* **A profile load returns the AGPIOs to inputs.** Re-enable after every load, or
  every level is ~35 dB low again.
* **On HwVer 2 the RX1 LNA shares its direction nibble with AGPIO7**, and the
  direction is per-nibble in hardware. Register `0x35a` powers up with bit 7
  clear, so arming that nibble carelessly drives AGPIO7 low. See the TCXO section
  above for why that matters and why it fails late rather than immediately.

### RF through the ELB cables on `basic` + 3CG (2026-12-30)

Measured on an XCZU3CG (eMMC CID serial `0x32f5e09a`) with
`basic/BOOT_3CG.BIN` + `basic/system.dtb` + `Image`, cabled TX→RX loopback, **no
PA and no antenna**. Drive set with the ADRV9002 analog attenuator only.

| Path | Result |
|---|---|
| TX2 → RX2A, DDS tone | **linear**: 10.0 / 10.0 / 9.9 dB per 10 dB attenuator step |
| TX2 → RX2A, DMA streaming (`iio_writedev`) | occupied band **+53.2 dB** over the floor |
| TX1 → RX1A, DDS tone, RX1 LNA **on** | **+20.5 dB** over the floor, tracks the attenuator |
| TX1 → RX1A, DDS tone, RX1 LNA **off** | nothing measurable, even at 0 dB attenuation |

**Unresolved:** at equal LNA state, TX1 at 0 dB lands 55 dB below TX2 at −40 dB, so
TX1's end-to-end path is about **95 dB weaker** than TX2's. RX1 is ruled out — it
hears TX2's crosstalk at +23.5 dB — and so is the RX1 LNA, whose noise floor rose
when enabled. The deficit is on the TX1 side or in that cable. Settling it needs a
power meter or analyser on TX1 (J3), or swapping the two cables end for end.
**Do not read this as a fault in these artifacts**: both transmitters work, and
the asymmetry was measured on one board's cabling.

Two further facts about this variant, both of which cost time to find:

* **It boots TRANSMITTING.** `tx0` and `tx1` come up `rf_enabled` at −10 dB.
  Nothing in the variant parks them. **Park both before anything else**, and note
  this is not specific to `basic` — the same was seen on this board's own image
  and on a 3EG carrier with a PA attached.
* **The external loopback receiver is not available on `basic`'s profile.**
  `in_voltage{0,1}_orx_en` returns `-ENODEV`, because the profile reports
  `TX1/TX2 DPD enable: 0` and `RX Channel Mask: 0xc3`, which lacks the ELB1/ELB2
  bits (`0x300`). `adi,dpd` *is* present on both TX nodes in `basic/system.dtb` —
  a device-tree property is a request, the profile decides. Use a DPD profile if
  you need ORx.
* **`basic`'s profile comes up with TX and RX LOs 50 MHz apart** — TX at
  2450 MHz, RX at 2400 MHz, with 9 MHz of RF bandwidth. Harmless in service, but
  it silently breaks any loopback test that assumes they match.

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
