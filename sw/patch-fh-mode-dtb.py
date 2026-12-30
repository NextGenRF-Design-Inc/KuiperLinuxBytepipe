#!/usr/bin/env python3
"""Remove the dual-hop-only hop-signal-2 node from a single-hop fh-mode tree.

system_boost_fh0/1/2.dtb were produced from system_boost.dtb -- which is
adi,fh-mode = 3 (LO_RETUNE_REALTIME_PROCESS_DUAL_HOP) -- by changing fh-mode to
0, 1 and 2 and leaving the adi,fh-hop-signal-2 CHILD NODE in place. The driver
refuses that outright (adrv9002_of.c):

    if (hop && phy->fh.mode != ADI_ADRV9001_FHMODE_LO_RETUNE_REALTIME_PROCESS_DUAL_HOP) {
            dev_err(... "adi,fh-hop-signal-2 given but adi,fh-mode not in dual hop");
            ret = -EINVAL;

so the probe fails -22 and the radio never comes up at all: 2 IIO devices
instead of 9, no adrv9002-phy, and every PL core left in deferred probe. The PL
pairing is fine -- the cores are present at the right addresses -- it is purely
this one node. Measured on hardware 2026-12-30 by booting fh2.

A second hop signal only exists in dual hop, so for modes 0-2 the node must go.

    python3 -I sw/patch-fh-mode-dtb.py prebuilt/basic/system_boost_fh0.dtb ...
"""
import re
import subprocess
import sys
import os


def dtc(args, data=None):
    r = subprocess.run(["dtc"] + args, input=data, capture_output=True)
    if r.returncode != 0:
        sys.exit("dtc failed: " + r.stderr.decode()[-400:])
    return r.stdout


def patch(path):
    dts = dtc(["-I", "dtb", "-O", "dts", path]).decode()

    m = re.search(r"adi,fh-mode = <(0x[0-9a-f]+)>", dts)
    if not m:
        return path, "no adi,fh-mode property"
    mode = int(m.group(1), 16)
    if mode == 3:
        return path, "mode 3 (dual hop) -- hop-signal-2 is legal here, left alone"

    # the node, with its own indentation, up to its closing brace
    node = re.search(r"\n([ \t]*)adi,fh-hop-signal-2 \{.*?\n\1\};", dts, re.S)
    if not node:
        return path, "mode %d and no hop-signal-2 node -- already clean" % mode

    newdts = dts[: node.start()] + dts[node.end():]
    blob = dtc(["-I", "dts", "-O", "dtb"], data=newdts.encode())
    with open(path, "wb") as f:
        f.write(blob)

    back = dtc(["-I", "dtb", "-O", "dts", path]).decode()
    a = [l for l in dts.splitlines() if l not in back.splitlines()]
    b = [l for l in back.splitlines() if l not in dts.splitlines()]
    return path, "mode %d: removed %d lines, added %d" % (mode, len(a), len(b))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for p in sys.argv[1:]:
        path, msg = patch(p)
        print("  %-30s %s" % (os.path.basename(path), msg))
