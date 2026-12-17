#!/usr/bin/env bash
set -euo pipefail
if [[ ${1:-} == --help ]]; then
    cat <<'USAGE'
Usage: bash sw/use-prebuilt-boot-bin.sh [--variant basic|dpd|dpd_pl_fh] 3CG|3EG [BOOT_PATH]

  --variant  which prebuilt bitstream to install. Default: basic.

The variant decides the PL address map, and the device tree you install must
match it -- see prebuilt/README.md. Only `basic` has a 3EG image.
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
    basic|dpd|dpd_pl_fh) ;;
    *) fail "Unknown variant '$VARIANT'. Expected basic, dpd or dpd_pl_fh." ;;
esac

[[ $# -ge 1 && $# -le 2 ]] || fail 'Expected model and optional BOOT_PATH.'
model_required "$1"
boot_required "${2:-}"

case $VARIANT in
    basic)     SRC="prebuilt/basic/BOOT_$MODEL.BIN" ;;
    dpd)       SRC="prebuilt/dpd/BOOT_3CG_dpd.BIN" ;;
    dpd_pl_fh) SRC="prebuilt/dpd_pl_fh/BOOT_3CG_dpd_pl_fh.BIN" ;;
esac
if [[ $VARIANT != basic && $MODEL != 3CG ]]; then
    fail "Variant '$VARIANT' has no $MODEL image; only basic does."
fi
copy_file "$MY_APP_DIR/$SRC" "$BOOT_PATH/BOOT.BIN"
