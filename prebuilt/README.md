# Prebuilt files

Three variant folders plus the files that do not depend on the variant.

```
basic/        no DPD, no hopping       TX1 DDS at 0x84a04000
dpd/          DPD bitstream            TX1 DDS at 0x84a04000
dpd_pl_fh/    DPD + PL hop generator   TX1 DDS at 0x84a04000
<root>        kernels, U-Boot, boot.scr, FSBLs -- variant agnostic

basic/legacy-0x84a0a000/   the previous ADI HDL generation, bitstream-matched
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

## The VersaClock runs from its internal 25 MHz crystal (2026-12-30)

**Adam's decision, now true of the shipped blobs.** Eleven of the twelve device
trees here declared the 5P49V5935's reference as an external 24 MHz fixed-clock:

    vc5-xin { compatible = "fixed-clock"; clock-frequency = <0x16e3600>; };
    clock-generator@6a { compatible = "idt,5p49v5935"; clocks = <&vc5_xin>;
                         clock-names = "xin"; ... };

The part's reference is its **integrated 25 MHz crystal**. With an "xin" the vc5
driver computes every output divider from 24 MHz, i.e. **4.17% off**; with none
it registers `internal-xtal` at its hardcoded 25 MHz, which is right.

`sw/patch-vc5-xin-dtb.py` removes both the property pair and the orphaned node.
Applied to the **six current-HDL trees**; `dpd/system_dpd.dtb` never had an xin
and needed nothing. Each verified by node inventory: exactly one node removed
(206 -> 205, or 205 -> 204 for the fh trees), no `0x16e3600` constant left, the
SATA `ceva,*` properties still present, and `leds`/`heartbeat-led` intact.

Then applied to **`basic/legacy-0x84a0a000/`'s five trees as well**, on Adam's
instruction 2026-12-31: a wrong reference frequency is wrong on every bitstream,
and the internal crystal is what this board is to use everywhere. This departs
from the SATA fix's policy, which still leaves that folder alone -- the
difference is that SATA has never been booted on the legacy bitstream at all,
while the reference frequency is simply a fact about the part.

Each verified the same way: 207 -> 206 nodes, no `0x16e3600` left, no
`clock-names = "xin"` in `clock-generator@6a`, and a `dtc` diff of the whole
tree showing **only** the property pair and the orphaned node removed. The
legacy set's own deltas are intact -- TX1 still at `0x84a0a000` in all five,
`adi,fh-mode` still 3/3/0/1/2, the boost property still on four of the five --
as are the `ceva,ahci` node and `leds`/`heartbeat-led`.

Because this overwrites artifacts that carry measured results, the **pre-patch
md5s** are recorded here so the measured record stays traceable:

| File | pre-patch md5 | post-patch md5 |
|---|---|---|
| `system.dtb` | `07690991f6a0eb43934db3a92cb692fc` | `7166eff09d7a7a33913fabdaced21818` |
| `system_boost.dtb` | `be8d92c9b81626d61dfba42a89533350` | `efca8aa0deae2fef37b2a1aeb77fbf13` |
| `system_boost_fh0.dtb` | `93874a5cde6fca18fdf602364b31cd93` | `0438309b485a4ee61555ab9661b533dc` |
| `system_boost_fh1.dtb` | `7d9e1b4fbfac5ee8e6ac564901d15398` | `7c9052b438605a3d2c95635446643630` |
| `system_boost_fh2.dtb` | `bbd19f33aa366235684e14abb929751d` | `d4f9a71819a896a7b4c62a547eb5f599` |

The pre-patch blobs remain in git at `164e41e..0455145`; `git show
0455145:prebuilt/basic/legacy-0x84a0a000/system_boost.dtb` returns the exact
blob the 10.75 dB ACPR figure was measured on.

**Confirmed on hardware 2026-12-31** -- XCZU3CG, eMMC CID `0x32f5e09a`, the
matched legacy pair plus the fixed kernel (`BOOT_3CG.BIN` `ece67b3a`, patched
`system.dtb` `7166eff0`, `Image` `29b685f0` = `6.1.70-psgtr`). The stock kernel
cannot answer this question at all -- it has no `COMMON_CLK_VC5`, so `1-006a`
never binds and there is no `internal-xtal` to read.

```
vc5 bound at 1-006a
internal-xtal                 25000000 Hz
  clock-generator.mux         25000000   <- on the crystal, no xin
    clock-generator.pll     2500000000
      clock-generator.fod0    27000000 -> out1 -> out2
      clock-generator.fod2    52000000 -> out3
      clock-generator.fod3   125000000 -> out4
cf_axi_dds ... at 0x84A0A000   <- tree and bitstream matched
adrv9002-phy Rev 12.0, FW 0.22.39, Stream 0.7.15.0, API 68.14.10
9 iio devices
```

Two differences from the current-HDL trees, both expected and both consequences
of this folder deliberately not having the SATA fix:

* **`out2` is chained off `out1`** here. That is not a legacy trait -- the
  current-HDL `basic` tree does the same on this board. Same 27 MHz either way.
  See the out2 note above.
* **`out4` sits at enable count 0** because SATA never binds, and `fod1` is left
  at a leftover 266667002 Hz with nothing attached.

**SATA fails here exactly as the fix predicts**: `ahci-ceva fd0c0000.ahci:
couldn't get PHY in node ahci: -22`, which is the precise error the
protocol-instance cell was wrong for. That is a confirmation of the SATA fix's
diagnosis, from the one tree that still lacks it.

**DisplayPort also still fails on this tree** -- `xilinx-psgtr fd400000.phy:
lane 3 (type 8, protocol 4): PLL lock timeout`, then `zynqmp-display ... failed
with error -110`. This tree has **no xin at all**, so this is the cleanest
evidence yet that the xin was never the DisplayPort cause. See the DP note
above; it is still not established what is.

**Confirmed on hardware** (XCZU3EG, eMMC CID `0x06aa3782`, `dpd_pl_fh` +
patched `system_dpd_pl_fh.dtb` md5 `203f032a7978f45057a4069d7f317d51`):

```
no clock-names in clock-generator@6a
internal-xtal                     25000000 Hz
clock-generator.out1  27000000 Hz  parent=clock-generator.fod0
clock-generator.out2  27000000 Hz  parent=clock-generator.fod1
clock-generator.out3  52000000 Hz  parent=clock-generator.fod2
clock-generator.out4 125000000 Hz  parent=clock-generator.fod3
zero psgtr messages of any kind -- no PLL lock timeout, no phy poweron failure
ahci-ceva 2 ports 6 Gbps, UDC super-speed, zynqmp-display bound, radio Rev 12.0
```

**Confirmed again end-to-end on 2026-12-31**, this time booting a stock-Kuiper
card from SD rather than swapping files on a running board -- 3CG, `root=/dev/
mmcblk0p2`, all four files verified on the running system (`Image` `29b685f0`,
`system.dtb` `638ba758`, `BOOT.BIN` `9e2ffa67`, `boot.scr` `b0c3c8c2`):

```
internal-xtal 25000000 Hz          fod2 -> out3  52000000   fod3 -> out4 125000000
fd400000.phy  xilinx-psgtr         ff9d0000.usb  dwc3-xilinx
ahci-ceva  AHCI 0001.0301  2 ports 6 Gbps      zynqmp-display  probed
PLL lock timeouts: 0
deferred probe pending: 1 -- fd4a0000.display:zynqmp-dp-snd-card only
```

This is the configuration a user actually gets from the README, so it is the one
that matters: the four-deferred-probe failure is gone and only the known
`zynqmp-dp-snd-card` item remains.

**Why `zynqmp-dp-snd-card` never binds, identified 2026-12-31.** The
`xlnx,zynqmp-dpsub-1.7` node declares `assigned-clocks` for the three DP clocks
and carries **no `assigned-clock-rates`**, so `dp_audio_ref` is never programmed
and `xilinx-dp-snd-codec` fails with "Failed to get required clock freq" (-22).
DP **video** is unaffected. Xilinx's ZynqMP reference trees set
`assigned-clock-rates = <27000000>, <24576000>, <27000000>`. Not fixed here --
no variant needs DP audio, and it warrants its own boot test.

**The psgtr protocol-instance cell is a SATA fix only.** Reverting it alone on
`basic/system.dtb` (`0x01` -> `0x00`, one line, OOB params left in place) broke
SATA with `couldn't get PHY in node ahci: -22` and left DisplayPort probing;
restoring it brought SATA back. Tested both directions on a 3CG, 2026-12-31. Do
not expect it to change DisplayPort.

**out2's parent is configuration-dependent, and this file said otherwise.** It
briefly claimed "with the xin gone all four outputs take their own FOD", which is
**refuted**: on 2026-12-31, 3CG + `basic/system.dtb` + `Image`, with no xin,
`out2` is chained off `out1` and `fod1` sits unused at 266667002 Hz. On the 3EG
with `system_dpd_pl_fh.dtb` it took `fod1`. Both were measured; the parent
depends on the tree, not on the xin.

It does not matter either way -- `out1` and `out2` are both 27 MHz, so out2 gets
the rate it wants from either parent. **What the reparent patch is actually for
is `out3` and `out4`**, which must leave `fod0` to reach 52 and 125 MHz, and
those are on their own FODs in every configuration measured. Do not read an out2
parent as a pass/fail signal.

**What this is NOT.** It is not established as a fix for anything. The one
DisplayPort failure seen on the 3EG was on a tree carrying this xin, but another
tree that also carries it bound DP on the same part, so the xin is not shown to
cause it. This change is made because a wrong reference frequency has no place
in a shipped device tree, not because it is known to repair a symptom. **Do not
cite it as a DP fix.**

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

**`basic/legacy-0x84a0a000/` does not get the SATA fix.** It is a matched set
for a different bitstream and the artifacts this project's DPD and ACPR figures
were measured on, and SATA has never been booted on that bitstream at all, so
the fix there would be an untested change to a measured record. (The vc5 xin
*was* removed from those five trees on 2026-12-31 -- see that section for why
the two were decided differently, and for the pre-patch hashes.)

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
| `basic/legacy-0x84a0a000/*` (5) | **no, by design** -- and the -22 it fails with confirms why the fix exists | n/a | **`system.dtb` yes -- 3CG, 2026-12-31**, matched pair, crystal confirmed |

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
| `dpd/BOOT_3EG_dpd.BIN` | **yes, with RF** | **2026-12-30: DPD measured at 10.78 / 9.61 dB at 4.8 GHz** on an XCZU3EG (eMMC CID `0x06aa3782`) with `dpd/system_dpd.dtb` and `Image_dpd`, all four PS-GTR devices bound -- see the 3EG section below. Earlier, 2026-12-28: booted on an XCZU3EG board **with `dpd/system_dpd.dtb` and the kernel now called `Image_dpd.pre-psgtr`** — cores bound with TX1 at `0x84A04000`, the `BytePipe 0010` port-switch message present, `adi,dac-full-scale-boost` live on `tx@1`, `tx1_dpd_init_config` reading `enable: 1` with `lutSize 1, model 4`, eight IIO devices. These same bytes had already run as `basic/BOOT_3EG.BIN` on 2026-12-17 with four channels streaming, which covered the bitstream; this run covers the DPD configuration |
| `dpd/BOOT_3CG_dpd.BIN`, `dpd/system_dpd.dtb` | **claimed** | `README_dpd.md` records this pair as byte-identical to the 2026-12-03 image used in the kernel-0010 work that reached about −42 dBc. Not re-verified |
| `dpd_pl_fh/BOOT_3EG_dpd_pl_fh.BIN`, `dpd_pl_fh/3EG/system_top.xsa` | **yes, and now with RF** | 2026-12-17: booted on an XCZU3EG board, all five PL cores bound, hop generator measured 167 / 83 / 41 ms at the three half-periods. **2026-12-30: DPD 10.79 / 9.50 dB at 4.8 GHz and per-region DPD while hopping**, on eMMC CID `0x06aa3782` -- see the 3EG section below |
| `dpd_pl_fh/*` (3CG) | **yes, and now with RF** | 2026-12-17: booted, all cores bound at `0x84A04000`, hop generator measured at three half-periods an octave apart, all matching 100 MHz. 2026-12-30: `BOOT_3CG_dpd_pl_fh.BIN` (md5 `14c99d2562d8fc8f6d7df0389f6bb8e5`) confirmed live as the bench board's `/boot/BOOT.BIN` for every DPD and hopping measurement below |
| `Image_dpd` | **yes -- and it is the DPD measurement kernel** | md5 `5260feef2c30529fbaccaf4cda62537c`, confirmed live on the bench board's `/boot/Image`. Every DPD/FH figure below was measured on it |
| `Image` | **yes** | 2026-12-30 on an XCZU3CG, md5 `29b685f06e9c38adc7f1f41a0c51ba25`, reporting `6.1.70-psgtr`, with all four PS-GTR devices bound |
| `Image_dpd.pre-psgtr` | **yes** | the kernel the 2026-12-03 work ran on. Superseded, kept so that record stays identifiable by hash |
| `Image.pre-psgtr` | **assumed** | stock ADI kernel, not separately exercised |
| `u-boot.elf`, `boot.scr`, FSBLs | **yes** | every boot on this bench uses them |
| `basic/legacy-0x84a0a000/BOOT_3CG.BIN` and its trees | **yes, extensively** | the bitstream this project's DPD and ACPR results were measured on; `system.dtb` re-booted 2026-12-31 after the xin patch |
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

### The 3EG artifacts are now measured on 3EG silicon, with RF (2026-12-30)

The previous version of this section said no XCZU3EG board had ever had RF
applied and that the 3EG dpd rows were configuration-only. **That is now false.**
Measured on an XCZU3EG, eMMC CID serial **`0x06aa3782`**, with a PA attached.

**Confirming the part matters here, because no BOOT.BIN carries a part
identifier.** All four CPUs come online (`0-3`); both 3CG units in this project
always logged `CPU2`/`CPU3` "failed to come online", the dual-core-part-on-a-
quad-core-dtsi signature. That is the cheapest hard check that a 3EG is really
a 3EG.

| 3EG artifact | md5 | result |
|---|---|---|
| `basic/BOOT_3EG.BIN` + `basic/system.dtb` + `Image` | `acd69c06` | **boots clean.** Radio Rev 12.0, six PL cores at `0x84a0…`, 0 probe errors, **all four PS-GTR bound**, 0 PLL timeouts, SATA 6 Gbps, USB super-speed, `internal-xtal` 25 MHz. DisplayPort failed on the FIRST boot of this pairing, before the xin removal, and bound after it — one observation each way, see below |
| `basic/BOOT_3EG.BIN` + `dpd/system_dpd.dtb` + `Image_dpd` | `acd69c06` | boots, all four PS-GTR bound, **DPD 10.78 / 9.61 dB at 4.8 GHz** |
| `dpd_pl_fh/BOOT_3EG_dpd_pl_fh.BIN` + `system_dpd_pl_fh.dtb` + `Image_dpd` | `c2ae2a35` | boots, all four PS-GTR bound, **DPD 10.79 / 9.50 dB**, per-region DPD while hopping works |

**`basic` and `dpd` share one 3EG boot image, and that is documented above as
deliberate** -- `basic/BOOT_3EG.BIN` and `dpd/BOOT_3EG_dpd.BIN` are byte-identical
because nothing in the PL enables DPD. The two rows above therefore differ only
in device tree and kernel, which is the intended design and not a packaging
error. Worth stating because two "different" variants loading the same image
otherwise looks like a mistake.

**The VC5 / PS-GTR fix carries to the 3EG unchanged:** `1-006a` bound to `vc5`,
out1/out2 27 MHz, **out3 52 MHz, out4 125 MHz, each on its own FOD**, 0 PLL lock
timeouts, `ahci-ceva` 2 ports 6 Gbps, UDC `super-speed`, `zynqmp-display` bound.
The clock rates remain the only direct proof of the reparent patch.

**DisplayPort failed on one boot of four and bound on the other three.**
`lane 3 (type 8, protocol 4): PLL lock timeout` -> `phy poweron failed -110` ->
`probe of fd4a0000.display failed with error -110`. Two mechanisms were proposed
and each was refuted by the next boot: "the carrier" died when
`dpd/system_dpd.dtb` bound DP on the same part, and "the 24 MHz `vc5-xin`" died
when `system_dpd_pl_fh.dtb`, which has that xin, also bound DP. **One
observation per combination, no repeats, so nothing is established** -- a PLL
lock timeout is a marginal phenomenon and this may simply be intermittent. SATA
and USB were unaffected every time.

**Eight of the nine trees here declare a 24 MHz `vc5-xin`** (`fixed-clock`,
`clock-frequency = <0x16e3600>`) while the 5P49V5935's integrated crystal is
**25 MHz**. Only `dpd/system_dpd.dtb` is clean. Its effect is NOT established;
what is established is that it is there, in the shipped Linux DTBs and not only
in the U-Boot DTB where it was previously thought to live.

**Per-region ACPR improvement on the 3EG**, lower / upper, dB, seven banks
retrained on that carrier because DPD coefficients are PA-specific:

    anchor | 3EG standalone | 3EG hopped | 3CG standalone | 3CG hopped
     4455  |  5.08 /  4.73  | 4.70/ 4.98 |  5.16 /  4.76  | 4.46/ 4.82
     4527  |  5.99 /  5.61  | 4.86/ 5.53 |  5.86 /  5.56  | 5.14/ 5.79
     4600  |  6.82 /  7.32  | 5.90/ 6.78 |  7.33 /  7.47  | 7.13/ 7.39
     4673  | 17.15 / 18.35* | 6.77/ 9.01 |  9.63 / 10.33  | 9.59/ 8.97
     4756  | 11.59 / 11.38  | 8.92/11.48 | 11.75 / 11.51  |11.17/10.59
     4819  |  9.43 /  8.72  | 9.24/ 8.58 |  9.63 /  9.02  | 7.40/ 7.80
     4892  |  6.42 /  5.36  | 5.29/ 4.90 |  6.67 /  5.62  | 6.16/ 4.98

`*` **not comparable**: 4673's DPD-off baseline was -26.31 dBc against -33..-36
at every other anchor, so the 17 dB is a bad off-state, not a better correction;
its DPD-on of -43.46 dBc is in line.

Standalone per-region matches the 3CG within ~0.5 dB everywhere comparable.
**Hopped per-region runs below the 3CG at the mid anchors** -- 4756 is 8.92
against 11.17 even with banks retrained on this carrier, while its standalone
11.59 matches. Specific to hopping here, and unexplained. Retraining the banks
gained only **+0.41 dB** on average, so bank mismatch is not the explanation.
Every hopped frame read live attenuation word 120 = 6.00 dB as the table asked.

**All of these are LOWER BOUNDS**, at ~0.3 dB of analyser-floor margin, same as
the 3CG figures.

**The ELB path on this carrier is healthy and no LNA sits in it** -- worth
stating given that an off A-input LNA invalidates absolute levels (see below).
The loopback monitor reads txPeak -2.13 vs rxPeak -6.47 dB and txAvg -8.99 vs
rxAvg -13.26 dB, a **4.3 dB** gap against the 3CG's 3.1-3.3 dB, with 12 of 12
iterations successful. An off LNA would add 20-35 dB and a broken ELB about 45.
The ACPR figures come from a BB60C on the PA output rather than through any
receiver, so they do not depend on LNA state at all.

**`tx1_external_path_delay_ps` 549800 carries to this carrier unchanged** -- no
~30 dB collapse, so its ELB group delay matches the other PA carrier's. Do not
assume that for a cabled loopback; re-measure there.

**Two operational cautions for 3EG work:**

* **It boots transmitting, with a PA attached** -- both channels `rf_enabled` at
  -10 dB on every one of five boots. Park before anything else.
* **Init cals fail intermittently**, error 13313 (`0x3401`) / 13315 (`0x3403`),
  *"Check that no signal is being applied to the Rx ports"*, on roughly half the
  profile loads -- far more often than on either 3CG. Not deterministic: a retry
  succeeds, and the seven-bank campaign completed by retrying on a different RX
  carrier. One failure left the radio wedged with every PHY attribute returning
  `No such device`, cleared by a reboot. Budget retries.

### All three variants now boot on the 3EG

`basic`, `dpd` and `dpd_pl_fh` have each been booted on XCZU3EG silicon with the
fixed kernel and the xin-removed trees, all four PS-GTR devices bound in every
case. `dpd` and `dpd_pl_fh` additionally carry RF: **10.78 / 9.61 dB** and
**10.79 / 9.50 dB** at 4.8 GHz.

**All five FH modes were run on `dpd_pl_fh` 3EG**, every one read from the LIVE
attenuation index: modes 2 and 3 work (dual hop best at **10.26 / 9.87 dB** at
4756, beating mode 2 at five of seven anchors), modes 0 and 1 apply no hop
attenuation at all and so cannot be measured, and **mode 4 `PFIR_SWITCH` is a
silent transmitter** -- it honours the attenuation word and radiates nothing,
42.4 dB below mode 3 and sitting on the analyser floor. Mode 4 is reachable only
through debugfs, which does no validation; the device tree caps at `DUAL_HOP`.

**No DPD measured on `basic`, deliberately** -- it is the no-DPD bitstream and
the agreed scope for it is a boot test. The tree does still carry `adi,dpd` on
both TX nodes, because DPD comes from the kernel and the device tree rather than
the PL.

### What the 3EG rows still do NOT cover

No XCZU3EG has been exercised on `basic/system_boost*.dtb`, and
`basic/legacy-0x84a0a000/BOOT_3EG.BIN` has still never been booted anywhere.

### These filenames are the only provenance these boot images have

**No `BOOT.BIN` here contains any part identifier** -- a grep of all six for
`zu3cg`/`zu3eg`/`xczu3*`/`3cg`/`3eg` returns nothing. So a 3CG image cannot be
told from a 3EG image by inspecting it; the only ways are a hash against a known
record or booting it and seeing whether the PL configures. **Verify by hash, not
by name.**

This is not hypothetical. On the bench SD card on 2026-12-30,
`/boot/BOOT.BIN.dpd3cg` was actually `basic/BOOT_3EG.BIN` and
`/boot/BOOT.BIN.dpd3eg` was actually `dpd/BOOT_3CG_dpd.BIN` -- a 3CG/3EG mix-up
in both directions, in the filenames of boot images, on a board whose only
recovery from a bad one is pulling the card.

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
