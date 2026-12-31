#!/usr/bin/env bash
set -euo pipefail
if [[ ${1:-} == --help || $# -eq 0 ]]; then
    cat <<'HELP'
Usage: bash sw/use-prebuilt-dpd.sh kernel|full|boost|fh0|fh1|fh2 [BOOT_PATH]

Install the DPD variant boot files from prebuilt/ onto a mounted BOOT
partition. See prebuilt/README_dpd.md for what these files are.

  kernel   Image_dpd only, on top of whatever bitstream is already installed.
           Gives the writable tx%u_external_path_delay_ps, tx%u_dpd_config and
           tx%u_dpd_capture that the stock kernel does not expose.

  full     Image_dpd + BOOT_3CG_dpd.BIN + system_dpd.dtb together. The boot
           image and device tree are a MATCHED PAIR -- they describe a
           different PL address map (TX DDS at 0x84a04000, not 0x84a0a000) and
           must never be mixed with their stock counterparts.

  boost    system_boost.dtb only: the STOCK device tree with
           `adi,dac-full-scale-boost` added to tx@1, and the stock address map
           kept, so it pairs with the stock basic/BOOT_3CG.BIN. Use it to turn the DAC
           full-scale boost on. It cannot be done at runtime -- the register
           (0x2E20/0x2E21) is reset to boost-off by every profile load, and the
           init calibrations have to carry the boosted full-scale anyway.

  fh0      system_boost_fh0.dtb -- the boost tree with adi,fh-mode = 0
  fh1      system_boost_fh1.dtb -- ... = 1
  fh2      system_boost_fh2.dtb -- ... = 2
           The stock tree asks for mode 3 (retune dual hop), which needs an HDL
           change because a second hop signal needs a second pin. Modes 0-2 are
           device-tree-only. These keep the DAC boost, so the DPD result is not
           disturbed while the hop mode is being tested. NOTE: none of them can
           route a PL signal, and an unrouted hop pin is the actual blocker --
           expect these to move the failure rather than remove it.

Whatever it replaces is kept beside it as <name>.stock, so either mode can be
undone with a copy. Re-running is safe: an existing .stock is never clobbered.
HELP
    exit 0
fi
source "$(dirname -- "${BASH_SOURCE[0]}")/workflow-common.sh"
[[ $# -ge 1 && $# -le 2 ]] || fail 'Expected mode and optional BOOT_PATH.'
case $1 in kernel|full|boost|fh0|fh1|fh2) MODE=$1 ;; *) fail 'Mode must be kernel, full, boost, fh0, fh1 or fh2.' ;; esac
boot_required "${2:-}"

# Fail before copying anything, rather than half-installing a matched pair.
case $MODE in
    boost) DTB=system_boost.dtb ;;
    fh0)   DTB=system_boost_fh0.dtb ;;
    fh1)   DTB=system_boost_fh1.dtb ;;
    fh2)   DTB=system_boost_fh2.dtb ;;
    *)     DTB= ;;
esac
if [[ -n $DTB ]]; then
    file_required "$MY_APP_DIR/prebuilt/basic/$DTB"
    keep() {
        [[ -f $1 ]] || return 0
        if [[ -f $1.stock ]]; then printf 'Keeping existing %s.stock (not overwritten)\n' "$1"
        else cp -f -- "$1" "$1.stock"; printf 'Backed up %s -> %s.stock\n' "$1" "$1"; fi
    }
    keep "$BOOT_PATH/system.dtb"
    copy_file "$MY_APP_DIR/prebuilt/basic/$DTB" "$BOOT_PATH/system.dtb"
    sync
    printf '\nInstalled (%s): system.dtb = %s <- %s\n' "$MODE" \
        "$(md5sum "$BOOT_PATH/system.dtb" | cut -d' ' -f1)" "$DTB"
    cat <<'BOOSTNOTE'

This takes effect on the NEXT BOOT, and only a power cycle is safe on this
board -- do not soft-reboot it. Afterwards confirm the boost is actually on:

  cat /sys/kernel/debug/iio/iio:device1/tx1_dac_boost_en      # expect 1, was 0

Expect about +2.46 dB of channel power at fixed drive, so re-check the analyser
reference level before comparing any ACPR figure against an earlier run.
BOOSTNOTE
    exit 0
fi

file_required "$MY_APP_DIR/prebuilt/Image_dpd"
if [[ $MODE == full ]]; then
    file_required "$MY_APP_DIR/prebuilt/dpd/BOOT_3CG_dpd.BIN"
    file_required "$MY_APP_DIR/prebuilt/dpd/system_dpd.dtb"
fi

keep() {   # keep() <installed-file> -- preserve the original once, never twice
    [[ -f $1 ]] || return 0
    if [[ -f $1.stock ]]; then
        printf 'Keeping existing %s.stock (not overwritten)\n' "$1"
    else
        cp -f -- "$1" "$1.stock"
        printf 'Backed up %s -> %s.stock\n' "$1" "$1"
    fi
}

keep "$BOOT_PATH/Image"
copy_file "$MY_APP_DIR/prebuilt/Image_dpd" "$BOOT_PATH/Image"
if [[ $MODE == full ]]; then
    keep "$BOOT_PATH/BOOT.BIN"
    keep "$BOOT_PATH/system.dtb"
    copy_file "$MY_APP_DIR/prebuilt/dpd/BOOT_3CG_dpd.BIN" "$BOOT_PATH/BOOT.BIN"
    copy_file "$MY_APP_DIR/prebuilt/dpd/system_dpd.dtb"   "$BOOT_PATH/system.dtb"
fi
install_boot_scr
sync

printf '\nInstalled (%s mode):\n' "$MODE"
for f in Image BOOT.BIN system.dtb boot.scr; do
    [[ -f $BOOT_PATH/$f ]] && printf '  %-12s %s\n' "$f" "$(md5sum "$BOOT_PATH/$f" | cut -d' ' -f1)"
done
cat <<'WARN'

The radio comes up TRANSMITTING on this board: after the next boot both
transmitters are rf_enabled at 10 dB with the DDS tones on. Power the PA down
before rebooting, or park the radio as the first thing you do afterwards:

  P=/sys/bus/iio/devices/iio:device1
  for c in 0 1; do echo -40 > $P/out_voltage${c}_hardwaregain; echo primed > $P/out_voltage${c}_ensm_mode; done
WARN
