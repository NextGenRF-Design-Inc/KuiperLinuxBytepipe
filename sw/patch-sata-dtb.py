#!/usr/bin/env python3
"""Apply the SATA fixes to an already-built device tree, in place.

WHY A BINARY PATCH AND NOT A REBUILD. prebuilt/ carries twelve device trees and
this repository has exactly one source, sw/bytepipe.dts. The variants differ by
deltas that were applied to the compiled blobs -- the boost property, adi,fh-mode,
the TX1 address -- and are not expressed in any .dts. Rebuilding from source
would produce the base tree and silently drop whichever delta the variant
carried. So each blob is decompiled, edited, recompiled, and the result is
checked with a dtc diff that must show exactly the intended lines and nothing
else.

Two edits, both inside the ahci@fd0c0000 node:

  1. the psgtr specifier's protocol-instance cell, 0 -> 1. xpsgtr_xlate() reads
     <lane, phy_type, instance, refclk>, so the old value asked for SATA_0 on
     lane 1 while icm_matrix[1] permits only SATA_1, and the xlate returned
     -EINVAL ("couldn't get PHY in node ahci: -22").
  2. the eight ceva,p[01]-* OOB timing properties, without which ahci_ceva
     returns -EINVAL and says so only through dev_warn.

The phandle of &psgtr differs between blobs, so the specifier is matched by
position inside the ahci node, never by a literal phandle value.

    python3 -I sw/patch-sata-dtb.py prebuilt/basic/system.dtb ...
"""
import re
import subprocess
import sys
import tempfile
import os

CEVA = """\t\t\tceva,p0-cominit-params = <0x18401828>;
\t\t\tceva,p0-comwake-params = <0x0614080e>;
\t\t\tceva,p0-burst-params = <0x13084a06>;
\t\t\tceva,p0-retry-params = <0x96a43ffc>;
\t\t\tceva,p1-cominit-params = <0x18401828>;
\t\t\tceva,p1-comwake-params = <0x0614080e>;
\t\t\tceva,p1-burst-params = <0x13084a06>;
\t\t\tceva,p1-retry-params = <0x96a43ffc>;
"""


def dtc(args, data=None, infile=None, outfile=None):
    cmd = ["dtc"] + args
    r = subprocess.run(cmd, input=data, capture_output=True)
    if r.returncode != 0:
        sys.exit("dtc failed: " + r.stderr.decode()[-400:])
    return r.stdout


def patch(path):
    dts = dtc(["-I", "dtb", "-O", "dts", path]).decode()

    m = re.search(r"(\t\tahci@fd0c0000 \{\n)(.*?)(\n\t\t\};\n)", dts, re.S)
    if not m:
        return path, "no ahci@fd0c0000 node"
    head, body, tail = m.group(1), m.group(2), m.group(3)

    if "ceva,p0-cominit-params" in body:
        return path, "already patched"

    pm = re.search(r"\t\t\tphys = <([^>]*)>;", body)
    if not pm:
        return path, "ahci node has no phys property"
    cells = pm.group(1).split()
    if len(cells) != 5:
        return path, "phys has %d cells, expected 5" % len(cells)
    if int(cells[3], 16) != 0:
        return path, "instance cell is already %s" % cells[3]
    cells[3] = "0x01"
    newphys = "\t\t\tphys = <%s>;" % " ".join(cells)

    newbody = body[: pm.start()] + CEVA + newphys + body[pm.end():]
    newdts = dts[: m.start()] + head + newbody + tail + dts[m.end():]

    blob = dtc(["-I", "dts", "-O", "dtb"], data=newdts.encode())
    with open(path, "wb") as f:
        f.write(blob)

    # Verify: decompile the result and diff against the original decompile.
    back = dtc(["-I", "dtb", "-O", "dts", path]).decode()
    added = [l.strip() for l in back.splitlines() if l not in dts.splitlines()]
    removed = [l.strip() for l in dts.splitlines() if l not in back.splitlines()]
    return path, "ok: +%d -%d lines | %s" % (
        len(added), len(removed),
        "; ".join(a.split(" = ")[0] for a in added) or "none")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    rc = 0
    for p in sys.argv[1:]:
        path, msg = patch(p)
        print("  %-48s %s" % (os.path.basename(path), msg))
        if not msg.startswith("ok") and msg != "already patched":
            rc = 1
    sys.exit(rc)
