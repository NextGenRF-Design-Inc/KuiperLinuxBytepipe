#!/usr/bin/env bash
set -euo pipefail
if [[ ${1:-} == --help ]]; then
    cat <<'USAGE'
Usage: bash sw/use-prebuilt-dtb.sh [--variant basic|dpd|dpd_pl_fh|legacy] [--file NAME] [BOOT_PATH]

  --variant  which bitstream this tree is for. Default: basic.
  --file     a specific tree inside that variant's folder, e.g.
             --file system_boost.dtb for DPD on the basic bitstream.

The tree MUST match the installed bitstream's address map, or cf_axi_dds binds
an address the fabric does not implement. See prebuilt/README.md.
USAGE
    exit 0
fi
source "$(dirname -- "${BASH_SOURCE[0]}")/workflow-common.sh"

VARIANT=basic
FILE=
while [[ ${1:-} == --* ]]; do
    case $1 in
        --variant) [[ $# -ge 2 ]] || fail 'Expected a variant after --variant.'; VARIANT=$2; shift 2 ;;
        --file)    [[ $# -ge 2 ]] || fail 'Expected a filename after --file.';   FILE=$2;    shift 2 ;;
        *) fail "Unknown option '$1'." ;;
    esac
done
case $VARIANT in
    basic|dpd|dpd_pl_fh|legacy) ;;
    *) fail "Unknown variant '$VARIANT'. Expected basic, dpd, dpd_pl_fh or legacy." ;;
esac
[[ $VARIANT == legacy ]] && VARIANT=basic/legacy-0x84a0a000
if [[ -z $FILE ]]; then
    case $VARIANT in
        dpd)       FILE=system_dpd.dtb ;;
        dpd_pl_fh) FILE=system_dpd_pl_fh.dtb ;;
        *)         FILE=system.dtb ;;
    esac
fi

[[ $# -le 1 ]] || fail 'Expected optional BOOT_PATH.'
boot_required "${1:-}"
copy_file "$MY_APP_DIR/prebuilt/$VARIANT/$FILE" "$BOOT_PATH/system.dtb"
install_boot_scr
