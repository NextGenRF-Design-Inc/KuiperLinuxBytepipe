# Kuiper Linux on Bytepipe

Prepare a Kuiper Linux SD card for Bytepipe 3CG or 3EG, using prebuilt files or building components from source.

Linux and Windows are both supported. Every step below has a Windows equivalent — see [Windows](#windows) — except building U-Boot, the device tree and ARM Trusted Firmware, which need a Linux cross toolchain. Source builds use Vivado/Vitis **2023.2**, ADI Linux **2023_r2_p1**, and Xilinx U-Boot **xilinx-v2023.2**.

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

After booting, `dmesg | grep cf_axi_dds` prints the address it bound to. That is
the cheapest check that the bitstream and the tree agree.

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

Safely eject the card, boot Bytepipe from SD, and check the serial console at **115200 baud**. Run `iio_info` to inspect detected IIO devices.

## Windows

Every script in `sw/` has a Windows sibling: `.ps1` beside each `.sh`, taking the
same arguments in PowerShell form. They do the same work, in the same order,
with the same refusals. The BOOT partition is a drive letter such as `E:\`
wherever the Linux instructions say `$BOOT_PATH`.

[Prepare the SD card on Windows](#prepare-the-sd-card-on-windows) above covers
the same ground by hand, with a GUI imager and `Copy-Item`. Use it when
something here will not run — no Python, no administrator rights, a card this
machine's reader cannot address. Otherwise prefer the scripts: they check the
destination is really a FAT BOOT partition, and they install BOOT.BIN and the
device tree from one variant, which the manual route leaves to you to get
right.

PowerShell blocks script files by default. Either run each one as
`powershell -ExecutionPolicy Bypass -File sw\<script>.ps1 ...`, or set the
policy once for your user:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

### Setup

```powershell
git clone https://github.com/NextGenRF-Design-Inc/KuiperLinuxBytepipe.git
cd KuiperLinuxBytepipe
.\sw\setup-workspace.ps1
```

### Prepare the SD card

Needs Python 3 and `curl.exe` (shipped with Windows 10 and later). Find the
card's **disk number** — not its drive letter — and check it is the one you
mean:

```powershell
Get-Disk | Select-Object Number, FriendlyName, BusType, Size
```

Then, **from an elevated PowerShell** (Run as administrator), download, verify,
flash and install the kernel:

```powershell
.\sw\install-kernel.ps1 prebuilt -Disk 2
```

It refuses anything that is not removable media, the system or boot disk, a
disk backing this repository, the download cache or the working directory, a
disk hosting a page file, a dynamic or clustered disk, and a reader with no
card in it. It asks you to type `ERASE <number>` before writing, re-checks the
disk's identity after you answer and again after the write, and verifies the
image by reading it back. It prints the `$env:BOOT_PATH` line to use for the
rest of the steps.

If you would rather write the card with a GUI imager — ADI's own
[Kuiper Imager](https://github.com/analogdevicesinc/kuiper-imager) fetches and
verifies the release for you; Raspberry Pi Imager, Balena Etcher and Win32 Disk
Imager take the extracted `.img` — then pick **`2025-03-18-ADI-Kuiper-full`**,
the release the files in `prebuilt/` were built against and the one
`sw/flash-kuiper.py` pins. Leave the Kuiper Imager's own **Configure** step
alone: it targets ADI eval boards, and Bytepipe's boot files come from
`prebuilt/` in the steps below.

When you reinsert the card, Windows mounts the BOOT partition as a drive letter
and may offer to format the other partitions — **decline that.** The root
filesystem is ext4 and Windows cannot read it; formatting it destroys the card.

Then install the kernel onto the BOOT drive on its own:

```powershell
.\sw\install-kernel.ps1 prebuilt E:\
```

### Install boot files

As on Linux, and with the same rule: **BOOT.BIN and the device tree must come
from the same variant.** They encode different PL addresses, and crossing them
does not produce an error — `cf_axi_dds` binds an address the fabric does not
implement and the transmit path fails silently, so a mismatched pair looks like
a working board that will not transmit. The scripts below take `-Variant` for
this reason and install the matching file for you; if you ever copy these files
by hand instead, check the pair twice against
[`prebuilt/README.md`](prebuilt/README.md).

```powershell
.\sw\use-prebuilt-boot-bin.ps1 -Variant basic 3CG E:\
.\sw\use-prebuilt-dtb.ps1      -Variant basic E:\
.\sw\use-prebuilt-dpd.ps1 boost E:\
.\sw\finalize-sd.ps1 E:\
```

Each copy is flushed to the card as it is written, but still eject the card
with Safely Remove Hardware before pulling it out.

### Build from source

HDL builds were already supported: set `XILINX_ROOT` to the directory holding
`Vivado\` and `Vitis\`, then

```powershell
.\sw\compile-xsa.cmd 3CG
```

BOOT.BIN can be assembled on Windows too, with `xsct` and `bootgen`, but
`bl31.elf` has to be supplied:

```powershell
.\sw\use-prebuilt-uboot.ps1
.\sw\use-prebuilt-xsa.ps1 3CG
.\sw\compile-boot-bin.ps1 3CG E:\ -Bl31 C:\path\to\bl31.elf
```

### What still needs Linux

These build with `make` and `aarch64-linux-gnu-gcc`, so they need a Linux
cross toolchain. Use WSL or a Linux host and the `.sh` scripts:

- **ARM Trusted Firmware** (`bl31.elf`). This is why `compile-boot-bin.ps1`
  requires `-Bl31`: the Linux script's `download` mode clones and builds ATF.
  Most users never need it — every variant in `prebuilt/` ships a BOOT.BIN
  already.
- **U-Boot** (`compile-uboot.sh`) and the **device tree** (`compile-dtb.sh`).
  Both are kept prebuilt in `prebuilt/`.
- **The kernel.** Prebuilt and not built by any script on either platform.

Running the `.sh` scripts under WSL also works for the SD card itself, but only
with a USB card reader: an internal SDIO or PCIe reader cannot be attached to
WSL.

## Build notes

- Linux and U-Boot build scripts require fresh source directories; they stop rather than overwrite existing checkouts.
- Keep the HDL project path free of spaces.
- BOOT.BIN builds recreate `workspace/build_boot_bin` and `workspace/output_boot_bin`.
- The supplied boot script expects BOOT at `mmc 0:1` and root at `/dev/mmcblk0p2`.
- The kernel and FSBL remain prebuilt. Kernel patch history and the original validation image are not documented; hardware compatibility and matching kernel modules still need verification.

[Kuiper release notes](https://wiki.analog.com/resources/tools-software/linux-software/adi-kuiper_images/release_notes)
