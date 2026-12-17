# HDL build variants

Three builds, selected with `VARIANT`:

```bash
make -f ../hdl/Makefile all DEV=xczu3cg-sbva484-1-e mode=lvds VARIANT=dpd-plfh
```

`make -f ../hdl/Makefile dpd-plfh DEV=…` does the same thing, and
`make -f ../hdl/Makefile variants` prints the summary without building.

| Variant | Bitstream | Needs |
|---|---|---|
| `basic` | the design as shipped | stock kernel, stock device tree |
| `dpd` | **identical to `basic`** | `Image_dpd`, a device tree with `adi,dac-full-scale-boost` |
| `dpd-plfh` | `basic` + `bytepipe_hop_gen` | as `dpd`; no device-tree change beyond it |

## Why `basic` and `dpd` are the same bitstream

Because nothing in the programmable logic enables DPD, and saying otherwise
would be inventing a difference to fit the name.

- `axi_adrv9001` has no DPD parameter. Its full parameter set is identical
  between `prebuilt/3CG/system_top.xsa` and a build from current source —
  `CMOS_LVDS_N 0`, `USE_RX_CLK_FOR_TX 0`, `DDS_DISABLE 0`, `TDD_DISABLE 0`,
  both `DISABLE_*_SSI 0`.
- DPD is enabled by **the kernel** — `Image_dpd` carries patch 0010 (the RX
  port-switch call, without which the loopback arrives about 46 dB low while
  everything still reports success) and three debugfs write handlers that stock
  lacks — and by **the device tree**, which must carry
  `adi,dac-full-scale-boost` on `tx@1`. The boost cannot be set at runtime:
  every profile load resets the register, and the init calibrations have to
  carry the boosted full scale anyway.

The variant still earns its name, because **what a bitstream must be paired
with is as much a property of the build as its contents.** Each build writes
`VARIANT.txt` beside the XSA naming its kernel and device tree. Mixing a
BOOT.BIN with the other variant's device tree corrupts captures *silently* —
nothing fails, the data is just wrong — and this repo has already lost time to a
running bitstream whose provenance nobody recorded.

## What `dpd-plfh` adds

`bytepipe_hop_gen` toggles the hop line from the PL, muxed onto `dgpio_2`.

| Control | Meaning |
|---|---|
| `gpio_o[52]` | select: 0 = EMIO drives `dgpio_2` (default), 1 = PL |
| `gpio_o[53]` | arm |
| `gpio_o[87:64]` | half-period, in `sys_cpu_clk` cycles |

`sys_cpu_clk` is the PS `pl_clk0` at **100 MHz**, so `cycles = microseconds ×
100`. Every transition of the hop line — rising *and* falling — is one hop edge
to the ADRV9002, so a symmetric square wave consumes one table entry per half
period.

The channel enables needed no HDL: `axi_adrv9001` already muxes them
(`rx1_enable = tdd_if1_mode ? tdd_rx1_rf_en : gpio_rx1_enable_in`). The hop line
was the only genuine gap.

It adds **no AXI peripheral**, so the device tree is unchanged — the address map
is identical to `basic`'s and to `sw/bytepipe.dts`.

### The clock, and why not `dev_clk_in`

`dev_clk_in` looks like the obvious choice and is wrong. It is declared at the
top level and pin-assigned (`PACKAGE_PIN D5`, FMC_HPC0_CLK0_M2C_P) but **used
nowhere in the shipped design** — the same is true of ADI's own `zcu102` and
`a10soc` adrv9001 projects — so it carries no `create_clock`, and nothing
establishes that the part drives it on this carrier.

A build that clocked the generator from it placed, routed and reported *"All
user specified timing constraints are met"*, because Vivado timed nothing in the
module: every flop came back as `TIMING-17 Non-clocked sequential cell`, with
`Slack: inf` and `Path Group: (none)`. **A clean timing report is not evidence
that a clock exists.** Those critical warnings live in
`system_top_methodology_drc_routed.rpt`; `impl_1/runme.log` does not echo them,
so grepping the log for `CRITICAL WARNING` returns 0 either way.

On `pl_clk0` the same module reports `clocked by clk_pl_0 {period=10.000ns}`,
zero TIMING-17, and +4.834 ns worst slack across 50 675 endpoints.

## This design closes timing by a hair — check it every build

`make.tcl` now reads `STATS.WNS` / `STATS.WHS` off the run object and **exits
non-zero** when either is negative, after writing the XSA and recording
`NOT MET -- DO NOT FLASH` in `VARIANT.txt`. The artifacts stay on disk so the
reports can be read; the build fails so nobody flashes them by accident.

Measured on this part, three builds of the same source:

| build | WNS | met? |
|---|---|---|
| `basic` | +0.055 ns | yes |
| `dpd-plfh`, first attempt | **−0.010 ns** | **no** |
| `dpd-plfh`, re-implemented | +0.037 ns | yes |

The failure was **not** the hop generator — `clk_pl_0` had +4.012 ns of slack.
It was a recovery check on an IDELAYCTRL reset inside ADI's `axi_adrv9001`
(`i_delay_cntrl_rx1/i_delay_rst_reg/rst_reg` → `i_rx_1_phy/i_serdes/i_delay_ctrl/RST`),
in the `**async_default**` group on the 500 MHz `clk_pl_2`, with 93% of the
delay in routing. The same path passes at **+1.28 ns** in another build of
identical logic, so it is placement variance on a marginal path.

It closes by re-running implementation alone — synthesis is reused, so this is
minutes, not a rebuild:

```tcl
open_project <builddir>/lvds/iio_<part>_lvds.xpr
reset_run impl_1
set_property strategy Performance_ExtraTimingOpt [get_runs impl_1]
launch_runs impl_1 -to_step write_bitstream -jobs 6
wait_on_run -quiet impl_1
open_run impl_1
write_hw_platform -fixed -force -include_bit -file <builddir>/system_top.xsa
```

Two reports to read, not one:

- `impl_1/system_top_timing_summary_routed.rpt` — the **Design Timing
  Summary** table and the verdict line. Adding logic to one clock domain can
  tip a marginal path in a different one, purely through placement.
- `impl_1/system_top_methodology_drc_routed.rpt` — every `TIMING-17`
  (non-clocked sequential cell). `impl_1/runme.log` does **not** echo these, so
  grepping the log for `CRITICAL WARNING` returns 0 either way.

A third check worth keeping: the **timed endpoint count**. `basic` reports
80 604, `dpd-plfh` 80 654. The ~50 extra are the generator's flops entering the
timed set. The first `dev_clk_in` build reported 80 604 — `basic`'s number — which
on its own would have shown the generator was outside timing altogether.

## Build one variant per directory

The XSA is called `system_top.xsa` in **every** variant, deliberately.
`sw/build_zynqmp_boot_bin_external_fsbl.sh` takes the XSA as an argument and
then hard-codes the name anyway — `platform create -hw system_top.xsa`, and
`.../hw/system_top.bit` — and `write_hw_platform` names the embedded bitstream
after the XSA. So an XSA called anything else cannot be turned into a BOOT.BIN.
Separate variants by directory:

```bash
mkdir -p workspace/var_dpd_plfh && cd workspace/var_dpd_plfh
make -f ../../hdl/Makefile all DEV=xczu3cg-sbva484-1-e mode=lvds VARIANT=dpd-plfh
```

## How the selection is implemented

- `Makefile` validates `VARIANT` and passes it to `make.tcl` as a fourth
  `-tclargs` value.
- `make.tcl` sets `::bytepipe_hop_gen`, adds `bytepipe_hop_gen.v` only when it
  is 1, and sets the `BYTEPIPE_HOP_GEN` Verilog define on `sources_1`.
- `system.tcl` creates the `sys_cpu_clk_out` BD port only when that variable is
  set, so `basic` and `dpd` keep exactly the port list they had before this
  generator existed.
- `system_top.v` and `system_wrapper.v` guard every added line with
  `` `ifdef BYTEPIPE_HOP_GEN ``. With it undefined, the `dgpio` wires are a
  plain alias of the stock `gpio_o[44:32]` / `gpio_t[44:32]` slices — so
  `basic` carries **no hop logic at all**, not a disarmed copy of it.

## Where the prebuilt artifacts live

`prebuilt/` is laid out to match these variants:

```
prebuilt/basic/        no DPD, no hopping      TX1 DDS at 0x84a04000
prebuilt/dpd/          DPD bitstream          TX1 DDS at 0x84a04000
prebuilt/dpd_pl_fh/    DPD + hop generator    TX1 DDS at 0x84a04000
prebuilt/<root>        kernels, U-Boot, boot.scr, FSBLs -- variant agnostic

prebuilt/basic/legacy-0x84a0a000/   the previous generation
```

The `use-prebuilt-*` scripts take `--variant`, defaulting to `basic`.

**Those folders are keyed by the PL address map.** Everything in the three
variant folders is built from the ADI HDL generation in this tree, with the TX1
DDS core at `0x84a04000`, so a device tree from any of them fits a bitstream
from any of them — including one you build here.

The exception is `prebuilt/basic/legacy-0x84a0a000/`, which holds the previous
generation with TX1 at `0x84a0a000`. A device tree from there does **not** fit
a bitstream built from this tree, and vice versa. Both parts are built from this tree
now: `BOOT_3CG.BIN` and `BOOT_3EG.BIN` are both in `basic/`.

The practical consequence, and the reason the folders exist at all: a tree from
the wrong folder makes `cf_axi_dds` bind an address the fabric does not
implement, and `BOOT.BIN` has no fallback image. `dmesg | grep cf_axi_dds`
prints the address it bound to and is the cheapest check after any change.

`prebuilt/README.md` carries the pairing matrix and records, per file, which
artifacts have actually been run on a board and which have only been built.
