#!/usr/bin/env bash
set -euo pipefail
if [[ ${1:-} == --help ]]; then
    cat <<'USAGE'
Usage: bash sw/use-prebuilt-xsa.sh [--variant basic|dpd_pl_fh|legacy] 3CG|3EG

  --variant  which prebuilt XSA to use. Default: basic.
             There is no XSA kept for the dpd variant, and dpd_pl_fh is 3CG only.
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
    basic|dpd_pl_fh|legacy) ;;
    dpd) fail 'No XSA is kept for the dpd variant; only its BOOT.BIN and device tree.' ;;
    *)   fail "Unknown variant '$VARIANT'. Expected basic, dpd_pl_fh or legacy." ;;
esac

[[ $# == 1 ]] || fail 'Expected model.'
model_required "$1"
if [[ $VARIANT == dpd_pl_fh && $MODEL != 3CG ]]; then
    fail "Variant dpd_pl_fh has no $MODEL XSA; only 3CG."
fi
if [[ $VARIANT == basic && $MODEL == 3EG ]]; then
    fail 'There is no 3EG XSA on the current HDL yet. Use --variant legacy.'
fi
[[ $VARIANT == legacy ]] && VARIANT=basic/legacy-0x84a0a000
workspace
copy_file "$MY_APP_DIR/prebuilt/$VARIANT/$MODEL/system_top.xsa" "$WORKSPACE/system_top.xsa"
