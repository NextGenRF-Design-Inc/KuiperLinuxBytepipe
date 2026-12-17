#!/usr/bin/env bash
set -euo pipefail
if [[ ${1:-} == --help ]]; then
    cat <<'USAGE'
Usage: bash sw/use-prebuilt-boot-bin.sh [--variant basic|dpd|dpd_pl_fh|legacy] 3CG|3EG [BOOT_PATH]

  --variant  which prebuilt bitstream to install. Default: basic.
             `legacy` is the previous ADI HDL generation (TX1 at 0x84a0a000).
             `basic` and `dpd_pl_fh` have both parts. `dpd` is 3CG only --
             for DPD on a 3EG board use `--variant basic 3EG` with
             `prebuilt/dpd/system_dpd.dtb` and the Image_dpd kernel, since
             basic and dpd are the same bitstream.

The variant decides the PL address map, and the device tree you install must
match it -- see prebuilt/README.md.
USAGE
    exit 0
fi
source "$(dirname -- "${BASH_SOURCE[0]}")/workflow-common.sh"

VARIANT=basic
if [[ ${1:-} == --variant ]]; then
    [[ $# -ge 2 ]] || fail 'Expected a variant after --variant.'
    VARIANT=$2; shift 2
fi
case $VARIANT in
    basic|dpd|dpd_pl_fh|legacy) ;;
    *) fail "Unknown variant '$VARIANT'. Expected basic, dpd, dpd_pl_fh or legacy." ;;
esac

[[ $# -ge 1 && $# -le 2 ]] || fail 'Expected model and optional BOOT_PATH.'
model_required "$1"

# Refuse an impossible variant/model pair BEFORE checking the destination: a
# combination that does not exist is a usage error, and reporting "not a mounted
# partition" for it names the wrong problem.
if [[ $VARIANT == dpd && $MODEL != 3CG ]]; then
    fail "Variant 'dpd' has no $MODEL image. basic and dpd are the same bitstream, so use --variant basic $MODEL with prebuilt/dpd/system_dpd.dtb and Image_dpd."
fi

boot_required "${2:-}"

case $VARIANT in
    basic)     SRC="prebuilt/basic/BOOT_$MODEL.BIN" ;;
    legacy)    SRC="prebuilt/basic/legacy-0x84a0a000/BOOT_$MODEL.BIN" ;;
    dpd)       SRC="prebuilt/dpd/BOOT_3CG_dpd.BIN" ;;
    dpd_pl_fh) SRC="prebuilt/dpd_pl_fh/BOOT_${MODEL}_dpd_pl_fh.BIN" ;;
esac
copy_file "$MY_APP_DIR/$SRC" "$BOOT_PATH/BOOT.BIN"
