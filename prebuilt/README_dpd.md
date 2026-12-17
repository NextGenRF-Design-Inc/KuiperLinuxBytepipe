# The `_dpd` prebuilt files

> **These files moved into variant folders.** See
> [`README.md`](README.md) for the layout and why the folders are keyed by PL
> address map. Paths below are given in full; bare filenames elsewhere in this
> file refer to the same files in their new homes.

| DPD file | Stock counterpart | Bytes | Installed on the card as |
|---|---|---|---|
| `Image_dpd` | `Image` | 38,605,312 | `Image` |
| `dpd/system_dpd.dtb` | `basic/system.dtb` | 33,267 | `system.dtb` |
| `dpd/BOOT_3CG_dpd.BIN` | `basic/BOOT_3CG.BIN` | 7,228,544 | `BOOT.BIN` |

`Image_dpd` stays at the top level because it is variant agnostic: it takes its
addresses from the device tree, so it runs on any of the three bitstreams. That
is why "install the kernel alone" is the recommended route below.

The `system_boost*.dtb` trees are in **`basic/`**, not here, because their
addresses are the stock ones — they are DPD trees for the `basic` bitstream.

Same convention as the rest of this directory: the name here is the *source*
name, and the install scripts copy it to the canonical boot name — as
`BOOT_3CG.BIN` becomes `BOOT.BIN`. Use `sw/use-prebuilt-dpd.sh`.

---

## `Image_dpd` — the only file most people need

**md5 `1591bb0cd16a785ea137491537746c90`.** This is
the kernel build tree's `Image-0011-2026-12-03`, the kernel this project's DPD
results were measured on. It carries two things the stock ADI Kuiper kernel
does not.

**1. The RX port-switch call** (patch `0010-adrv9002-bytepipe-dpd-rx-port-switch`).
Without it the firmware sets up the wrong observation front end on the receiver
carrying the TX's external loopback, and **the loopback arrives at the DPD about
46 dB too low**. Everything still *looks* healthy — iterations report success and
coefficients come back — while ACPR gets 20 to 27 dB worse. Measured on a kernel
lacking it: `txPeakPower_100th_dB -354` against `rxPeakPower_100th_dB -4837`, a
44.8 dB gap, with `rxAvgPower` pinned near −5500 and not tracking drive at all.

**2. Three debugfs write handlers** absent from stock:

```
adrv9002_tx_ext_path_delay_set     makes tx%u_external_path_delay_ps writable
adrv9002_dpd_config_write          makes tx%u_dpd_config writable
adrv9002_dpd_capture_show          exposes tx%u_dpd_capture
```

On stock those attribute *files* exist but read `-r--------` and writes return
EACCES, because only the handlers are missing. Section 6 of the DPD tutorial
("calibrate at your carrier", worth about 4 dB) cannot be performed at all
without them, and `tx%u_dpd_capture` is what the DPD analysis plots are built on.

### Check you have the right kernel — several look alike

```bash
strings -n 8 Image_dpd | grep -c 'BytePipe 0010'
```

**4 means patched. 0 means it is not the DPD kernel.** Patch 0010 adds log
strings as well as the call, which is what makes this detectable — the *call*
alone would add no symbol, so symbol comparison cannot settle it. Patch 0006,
which loads the RX gain table for the ELB channel, adds one string the same way.

Two further tells: the patched build reports
`6.1.70-35304-g2e8908932dfd-dirty` — note the **`-35304-`** —
and after a DPD profile load `dmesg` should contain:

```
TX1 DPD: RX port switch programmed (disabled), as bare metal (BytePipe 0010)
```

**No such line means no DPD**, whatever else looks healthy.

the build tree's `Image-0010-2026-12-01` (md5 `fec840d0d3891953d5f586902520e3f3`)
also has the call; 0011 is 0010 plus the TDD TES profile pair built in.

### `Image_dpd.WRONG-no-0010` — do not use it

md5 `43a9fa82361e8758bb4e41ba21bdaa9c`, recovered from a board's `X9002BOOT`
partition and shipped here in error on 2026-12-16. It has the three debugfs
handlers but **not** the port-switch call, and it is not distinguishable from the
real one by size, version prefix or symbol set — only by the `BytePipe 0010`
string, which it lacks. Kept rather than deleted because its md5 appears in
earlier notes. It also has an **FDD** built-in profile, which is why boards
running it come up with both transmitters `rf_enabled`.

---

## `dpd/system_dpd.dtb` + `dpd/BOOT_3CG_dpd.BIN` are a MATCHED PAIR

**Do not mix either with its stock counterpart.** They describe different
bitstreams:

| | TX DDS `reg` |
|---|---|
| `basic/system.dtb` (stock) | `0x84a0a000` |
| `dpd/system_dpd.dtb` | `0x84a04000` |

A stock-bitstream board probes `cf_axi_dds 84a0a000.axi-adrv9002-tx-lpc`, so
`system_dpd.dtb` on a stock `BOOT.BIN` points the transmit driver at an address
the fabric does not implement. The reverse fails the same way.

`system_dpd.dtb` also adds `adi,dac-full-scale-boost;`, which stock lacks, and is
byte-identical to `/root/system.dtb.boost` on the DPD board's rootfs. The rest of
the diff is phandle renumbering plus a moved `idt,5p49v5935` clock assignment.

`BOOT_3CG_dpd.BIN` is byte-identical to
the 2026-12-03 boot-image backup `BOOT.BIN.p1_2026-12-03`, the boot image during the
kernel-0010 port-switch work that reached about −42 dBc. **Its ELB does work —
once the kernel has 0010.**

### Most people do not need this pair

`Image_dpd` takes its addresses from the device tree, so the port-switch call and
the debugfs handlers work on **either** bitstream. Install the kernel alone
(`sw/use-prebuilt-dpd.sh kernel`) unless you have a reason to reproduce the DPD
board exactly.

### What the 10.75 dB ACPR actually ran on

Not this pair, and not an SD card. Kernel Image-0011, BOOT.BIN md5
`18f179574647ff867b81e3b56092a704` (the "tddhop3" build, copy at
the 2026-12-03 backup `BOOT.BIN.tddhop3`), `system_dpd.dtb`, booted from
**eMMC `mmcblk1p1`** on the DPD board.

---

## The frequency-hopping device trees

`system_boost_fh0.dtb`, `system_boost_fh1.dtb`, `system_boost_fh2.dtb` — the
boost tree with `adi,fh-mode` set to 0, 1 and 2 respectively. Each differs from
`system_boost.dtb` by that one property and nothing else, and all keep the DAC
boost and the stock address map, so the DPD result is not disturbed while a hop
mode is being tested.

| File | `adi,fh-mode` | md5 |
|---|---|---|
| `system_boost.dtb` | 3 (stock) | `be8d92c9b81626d61dfba42a89533350` |
| `system_boost_fh0.dtb` | 0, PLL mux preprocess | `93874a5cde6fca18fdf602364b31cd93` |
| `system_boost_fh1.dtb` | 1, mux real time | `7d9e1b4fbfac5ee8e6ac564901d15398` |
| `system_boost_fh2.dtb` | 2, retune real time | `bbd19f33aa366235684e14abb929751d` |

```bash
bash sw/use-prebuilt-dpd.sh fh1 "$BOOT_PATH"
```

**Why these exist.** The stock tree asks for mode 3, retune dual hop, and
`dpd_fh/README.md` §14 rates dual hop as needing an HDL change because a second
hop signal needs a second pin. Modes 0–2 are device-tree-only, so they can at
least be tried without touching the FPGA.

**Set expectations before spending a power cycle on them.** Measured on this
board with the stock tree: under a hopping profile the transmitter **cannot be
keyed up at all** — writes to `out_voltage1_ensm_mode` and
`out_voltage1_hardwaregain` are *accepted and silently discarded*, reading back
`primed` and `-40 dB`. That is because the channel enables move to pin control
under `fhModeOn = 1`, and this bitstream routes no pin: `Hop Signal 1 pin` reads
`Unassigned`, and writing `fh_hop1_pin_set` is accepted while leaving it
unassigned. **A device tree cannot route a PL signal**, so these three most
likely move the failure rather than remove it. Try one, read back the ENSM after
a hopping profile load, and stop if it still will not key up.

If a mode does change the behaviour, the next thing to try is removing the
`adi,fh-hop-signal-2` subnode, which is the dual-hop configuration and is left
in place here deliberately so that only one property changes at a time.

## There is no `boot_dpd.scr`, deliberately

The DPD board's own boot script is an **eMMC** script:

| | root | kernel load |
|---|---|---|
| DPD board's `BOOT.SCR` | `/dev/mmcblk1p2` | `fatload mmc 1:1` |
| stock `boot.scr` | `/dev/mmcblk0p2` | `fatload mmc 0:1` |

`mmc 1` is the eMMC and `mmc 0` the SD slot, so it would send U-Boot to the
wrong device. Stock `boot.scr` is correct for SD and has nothing DPD-specific in
it.

## There is no `BOOT_3EG_dpd.BIN`

For 3EG use `BOOT_3EG.BIN` + `system.dtb` + `Image_dpd`. The DPD capability is
entirely in the kernel, which is part-independent, so no 3EG variant is needed
and a copy of the stock file under a `_dpd` name would only imply a difference it
does not have.

No 3EG bitstream with the DPD address map exists anywhere in this BSP — every
`system.dtb` in the tree uses `0x84a0a000`, and the HDL baseline that produced
`0x84a04000` is built for `xczu3cg-sbva484-1-e`. Since the kernel works on either
bitstream, that gap does not matter.

## Note for 6.12

ADI commit `2d6b48bfecb7` already makes the same `Rx_PortSwitch_Configure` call
unconditionally. The 6.12 series in the 6.12 patch set's driver patches drops the call
and keeps the 0010 log line — see `PORT_NOTES.md` there.

## Warning: the transmitters may come up ENABLED at boot

Measured on a board running `Image_dpd.WRONG-no-0010`, reproducible on
consecutive boots, before anything was configured:

```
UPTIME=41s at first contact      <- already radiating 41 s before anything reached it
TX1 / TX2  ensm=rf_enabled  atten=-10.000000 dB
axi-adrv9002-tx-lpc   raw=1  scale=0.125000
axi-adrv9002-tx2-lpc  raw=1  scale=0.125000
```

Scale 0.125 is one eighth of full scale — a real tone on both transmitters.

**Cause:** that kernel's built-in profile is FDD, so the channels come up keyed.
The device tree's `adi,axi-dds-default-frequency` / `-scale` load the DDS tones,
but whether they radiate depends on the profile's channel state. `Image_dpd`
(0011) builds in a **TDD** profile and **comes up `primed` at −40 dB —
verified** on an SD rootfs, read as found before anything touched it. So with
0011 this problem is gone.

**But `Image_dpd` needs a watchdog drop-in on a Kuiper rootfs**, or the board
resets every ~80 s: it enables the Cadence WDT (60 s, reset-on-timeout) and a
stock Kuiper rootfs does not pet it. See `DPD_FROM_BLANK_MEDIA.md` §4.

Either way: **power the PA down before rebooting**, or park as the first action
after boot:

```bash
P=/sys/bus/iio/devices/iio:device1
for c in 0 1; do echo -40 > $P/out_voltage${c}_hardwaregain; echo primed > $P/out_voltage${c}_ensm_mode; done
```

## Verified / not verified

| | Status |
|---|---|
| `Image_dpd` contains the port-switch call | **verified** — 4× `BytePipe 0010`, md5 matches the artifact the DPD results used |
| Stock kernel lacks it | **verified** — 0 occurrences, and the 44.8 dB loopback deficit measured on hardware |
| Stock kernel's path delay is read-only | **verified** on hardware — `-r--------`, write returns EACCES |
| `Image_dpd.WRONG-no-0010` makes the attributes writable | **verified** on hardware — path delay held 3800 |
| The two device trees expect different TX DDS addresses | **verified** by `dtc` decompile and by the driver's probe line |
| `Image_dpd` (0011) boots on a Kuiper SD rootfs | **verified** — but it **requires** the watchdog drop-in, or the board resets every ~80 s |
| `Image_dpd` restores DPD end to end | **verified** — `rxAvgPower` −1505 in the working row, tracking a 5 dB step by −5.29 dB, iterations 4-for-4, coefficients non-unity |
| TX come up `primed` under 0011 | **verified** — `primed` at −40 dB, read as found before anything touched them |
| The ACPR figure itself | **NOT VERIFIED.** No analyser sweep taken through this path |
