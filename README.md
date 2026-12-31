# Kuiper Linux on Bytepipe

Prepare a Kuiper Linux SD card for Bytepipe 3CG or 3EG, using prebuilt files or building components from source.

Use Linux for software builds. SD-card preparation works on Linux with the scripts below, or on Windows with ADI’s Kuiper Imager (see [Prepare the SD card on Windows](#prepare-the-sd-card-on-windows)). HDL builds also support Windows. Source builds use Vivado/Vitis **2023.2**, ADI Linux **2023_r2_p1**, and Xilinx U-Boot **xilinx-v2023.2**.

> **Prebuilt scripts:** `use-prebuilt-*.sh` scripts copy ready-made files from `prebuilt/`: BOOT.BIN and the device tree go to the SD card’s BOOT partition; XSA and U-Boot go to `workspace/` for BOOT.BIN assembly. They select the requested model where applicable and overwrite the destination file. No compilation is required.
>
> **Variants:** `prebuilt/` holds three bitstream variants — `basic`, `dpd` and `dpd_pl_fh` — and the scripts take `--variant` to choose one. The default is `basic`. **The BOOT.BIN and the device tree must come from the same variant**; they encode different PL addresses and crossing them breaks the transmit path silently. The previous ADI HDL generation is kept as `--variant legacy`. See [`prebuilt/README.md`](prebuilt/README.md).

## Setup

```bash
git clone https://github.com/NextGenRF-Design-Inc/KuiperLinuxBytepipe.git
cd KuiperLinuxBytepipe
bash sw/setup-workspace.sh
```

Run the commands below from this directory. Scripts locate the repository automatically and support `--help`.

## Prepare the SD card

Install flashing tools:

```bash
sudo apt update
sudo apt install -y curl python3 util-linux parted udev coreutils
```

Identify the SD card, then download, verify, flash, and install the kernel:

```bash
lsblk -o NAME,SIZE,MODEL,TRAN,RM,MOUNTPOINTS
bash sw/install-kernel.sh prebuilt --device /dev/sdX
```

**Replace `/dev/sdX` with the whole SD-card device. All data on it will be erased.** The script requires confirmation before writing.

Run the `export BOOT_PATH=...` command printed when installation finishes.

For an already flashed card:

```bash
export BOOT_PATH="/path/to/BOOT"
bash sw/install-kernel.sh prebuilt "$BOOT_PATH"
```

Use `stock` instead of `prebuilt` to select Kuiper’s stock kernel.

### Prepare the SD card on Windows

The flashing scripts in this section are Linux only. On Windows, write the card with ADI’s Kuiper Imager and copy the kernel by hand. Only the FAT32 **BOOT** partition is visible to Windows; that is the only partition the manual steps touch.

1. Get the [ADI Kuiper Imager](https://github.com/analogdevicesinc/kuiper-imager). It fetches, writes and verifies Kuiper images itself, so no separate download, unzip or checksum step is needed. From its [releases](https://github.com/analogdevicesinc/kuiper-imager/releases) take the Windows archive — a self-contained folder rather than an installer — unpack it and run `kuiper-imager.exe`. Releases are currently pre-release (`v1.0.0-rc3` at the time of writing).

2. In the imager’s **Image** card, choose **Download a release** and pick the stock Kuiper release from the picker. A GitHub token is only needed for CI builds, not for the stable channel. **Pick `2025-03-18-ADI-Kuiper-full` if it is offered** — that is the release the `prebuilt/` kernel and boot files in this repository were built against, and the one `sw/flash-kuiper.py` pins on Linux.

3. In the **Storage** card, select the SD card — it is tagged *Removable*, and the system disk cannot be selected. Leave **Verify** on, then **Write** and confirm the drive named in the dialog. **All data on the card will be erased.** Windows prompts for elevation (UAC) at the moment the write starts. Skip the imager’s **Configure** step afterwards: it targets ADI eval boards and carriers, and Bytepipe’s boot files come from `prebuilt/` in the steps below.

4. Reinsert the card. Windows mounts the BOOT partition as a drive letter (for example `E:`) and may offer to format the other partitions — **decline that.**

5. Install the kernel by copying it to BOOT, replacing the image already there:

   ```powershell
   Copy-Item .\prebuilt\Image E:\Image -Force
   ```

   For Kuiper’s stock kernel, copy `E:\zynqmp-common\Image` to `E:\Image` instead.

6. **Install `boot.scr`. This one is not optional, and leaving it out does not look like an error.**

   ```powershell
   Copy-Item .\prebuilt\boot.scr E:\boot.scr -Force
   ```

   A stock Kuiper flash does **not** put a `boot.scr` on the card — it ships `uEnv.txt` instead. `boot.scr` is what tells U-Boot to load the kernel and device tree from the SD card at all. Without it the board still boots, from whatever U-Boot finds next, which on a Bytepipe with a provisioned eMMC means **the eMMC's own kernel and tree**. The files you copied in steps 5 and 7 are then never read.

   The symptom is four deferred probes and no mention of a missing file:

   ```
   platform fd400000.phy:     deferred probe pending
   platform fd4a0000.display: deferred probe pending
   platform fd0c0000.ahci:    deferred probe pending
   platform ff9d0000.usb:     deferred probe pending
   ```

   That is the PS-GTR chain going down behind an unbound VersaClock, because the eMMC kernel has no `COMMON_CLK_VC5`. If you see it, check `uname -r` **on the board** before anything else: it should be `6.1.70-psgtr`, and if it is not, `boot.scr` is the first thing to look for.

7. Copy the chosen variant's `BOOT.BIN` and `system.dtb` from `prebuilt/` to the root of the BOOT drive. **They must come from the same variant** — they encode different PL addresses, and crossing them breaks the transmit path with no error at all, so check both before you copy. See [`prebuilt/README.md`](prebuilt/README.md) for the file names.

Then eject the card with *Safely Remove Hardware* so Windows flushes its write cache.

## Install boot files

Choose prebuilt or compiled files for each component. Each script performs its complete workflow.

| Boot file | Prebuilt | Compile |
|---|---|---|
| `BOOT.BIN` | [Use →](#prebuilt-bootbin) | [Build →](#compile-bootbin) |
| `system.dtb` | [Use →](#prebuilt-device-tree) | [Build →](#compile-device-tree) |

### Prebuilt BOOT.BIN

[Script](sw/use-prebuilt-boot-bin.sh) — use `3EG` instead of `3CG` where appropriate.

```bash
bash sw/use-prebuilt-boot-bin.sh 3CG "$BOOT_PATH"
```

For a variant other than `basic`:

```bash
bash sw/use-prebuilt-boot-bin.sh --variant dpd_pl_fh 3CG "$BOOT_PATH"
```

Install the matching device tree from the same variant folder, below.

On Windows, copy it by hand to the root of the BOOT drive, **renaming it to
`BOOT.BIN`** — the source files are named per model and variant, the
destination never is:

```powershell
Copy-Item .\prebuilt\basic\BOOT_3CG.BIN E:\BOOT.BIN -Force
```

| Variant | Source |
|---|---|
| `basic` | `prebuilt\basic\BOOT_3CG.BIN` |
| `dpd` | `prebuilt\dpd\BOOT_3CG_dpd.BIN` |
| `dpd_pl_fh` | `prebuilt\dpd_pl_fh\BOOT_3CG_dpd_pl_fh.BIN` |
| `legacy` | `prebuilt\basic\legacy-0x84a0a000\BOOT_3CG.BIN` |

Use `3EG` in place of `3CG` where appropriate. `dpd\BOOT_3EG_dpd.BIN` is a
byte-identical copy of `basic\BOOT_3EG.BIN`; the folder is complete so that
every variant and model pair exists.

### Prebuilt device tree

[Script](sw/use-prebuilt-dtb.sh)

```bash
bash sw/use-prebuilt-dtb.sh "$BOOT_PATH"
```

Match the variant you installed BOOT.BIN from, and use `--file` to pick a
specific tree inside that folder — for example DPD on the `basic` bitstream:

```bash
bash sw/use-prebuilt-dtb.sh --variant dpd_pl_fh "$BOOT_PATH"
bash sw/use-prebuilt-dtb.sh --file system_boost.dtb "$BOOT_PATH"
```

On Windows, copy the tree by hand, **renaming it to `system.dtb`**:

```powershell
Copy-Item .\prebuilt\basic\system.dtb E:\system.dtb -Force
```

| Variant | Default tree |
|---|---|
| `basic` | `prebuilt\basic\system.dtb` |
| `dpd` | `prebuilt\dpd\system_dpd.dtb` |
| `dpd_pl_fh` | `prebuilt\dpd_pl_fh\system_dpd_pl_fh.dtb` |
| `legacy` | `prebuilt\basic\legacy-0x84a0a000\system.dtb` |

Any other tree in the same folder may be used instead — for example
`prebuilt\basic\system_boost.dtb` for DPD on the `basic` bitstream — but it
must come from the folder the BOOT.BIN came from. **The variant that BOOT.BIN
came from and the variant this tree comes from must be the same**: crossing them
leaves `cf_axi_dds` bound to an address the fabric does not implement, with no
error at copy time.

After booting, `dmesg | grep cf_axi_dds` prints the address it bound to. That is
the cheapest check that the bitstream and the tree agree.

On Windows there is no `dmesg` on the host — read it on the board over the
serial console at 115200 baud, after booting the card.

## Build from source

Install dependencies once:

```bash
bash sw/install-build-deps.sh
```

For HDL and BOOT.BIN builds, set the directory containing `Vivado/` and `Vitis/`:

```bash
export XILINX_ROOT="/opt/Xilinx"
```

### Compile BOOT.BIN

Prepare both inputs first:

| Build input | Prebuilt | Compile |
|---|---|---|
| `system_top.xsa` | `bash sw/use-prebuilt-xsa.sh 3CG` | `bash sw/compile-xsa.sh 3CG` |
| `system_top.xsa` (a variant) | `bash sw/use-prebuilt-xsa.sh --variant dpd_pl_fh 3CG` | `make -C hdl VARIANT=dpd-plfh` |
| `u-boot.elf` | `bash sw/use-prebuilt-uboot.sh` | `bash sw/compile-uboot.sh` |

Then build and install BOOT.BIN:

```bash
bash sw/compile-boot-bin.sh 3CG "$BOOT_PATH"
```

Keep the XSA, FSBL, and BOOT.BIN model consistent. The script uses the supplied FSBL and builds ARM Trusted Firmware from source.

For Windows HDL builds:

```bat
set "XILINX_ROOT=C:\Xilinx"
sw\compile-xsa.cmd 3CG
```

#### CMOS interface

The scripts above build the LVDS interface. For CMOS, load the Vivado 2023.2 settings and run the HDL Makefile from `workspace/` with `mode=cmos`:

```bash
source "$XILINX_ROOT/Vivado/2023.2/settings64.sh"
cd workspace
make -f ../hdl/Makefile DEV=xczu3cg-sbva484-1-e mode=cmos XSA_NAME=system_top.xsa
```

On Windows, after `settings64.bat`: `make -f ..\hdl\Makefile.windows DEVICE=xczu3cg MODE=cmos XSA_NAME=system_top.xsa`. Use `xczu3eg` for a 3EG.

The output replaces `workspace/system_top.xsa`, so the BOOT.BIN build then uses the CMOS bitstream. The ADRV9002 driver detects the interface type from the bitstream and loads its CMOS profile; the device tree is the same for both.

### Compile device tree

[Script](sw/compile-dtb.sh) — builds and installs `system.dtb`.

```bash
bash sw/compile-dtb.sh "$BOOT_PATH"
```

## Finish and boot

Install `boot.scr` and flush pending writes:

```bash
bash sw/finalize-sd.sh "$BOOT_PATH"
```

On Linux you do not have to remember this: `sw/flash-kuiper.py` installs
`boot.scr` right after the kernel, and every script that writes to the BOOT
partition installs it too, so the card cannot end up without one by skipping a
step. This command is the final check and the `sync`.

It matters because `boot.scr` is what points U-Boot at the SD card's own kernel
and device tree, and **a stock Kuiper flash ships `uEnv.txt` and no `boot.scr`
at all**. Without one the board still boots — from whatever U-Boot finds next,
which on a Bytepipe with a provisioned eMMC is the eMMC's own kernel and tree —
and everything installed above is silently ignored. It presents as
`fd400000.phy`, `fd4a0000.display`, `fd0c0000.ahci` and `ff9d0000.usb` all stuck
in `deferred probe pending`, which points at the clock chip rather than at the
real cause. Confirm with `uname -r` **on the board**: it must report
`6.1.70-psgtr`.

Safely eject the card, boot Bytepipe from SD, and check the serial console at **115200 baud**. Run `iio_info` to inspect detected IIO devices.

## Build notes

- Linux and U-Boot build scripts require fresh source directories; they stop rather than overwrite existing checkouts.
- Keep the HDL project path free of spaces.
- BOOT.BIN builds recreate `workspace/build_boot_bin` and `workspace/output_boot_bin`.
- The supplied boot script expects BOOT at `mmc 0:1` and root at `/dev/mmcblk0p2`.
- The kernel and FSBL remain prebuilt. Kernel patch history and the original validation image are not documented; hardware compatibility and matching kernel modules still need verification.

[Kuiper release notes](https://wiki.analog.com/resources/tools-software/linux-software/adi-kuiper_images/release_notes)
