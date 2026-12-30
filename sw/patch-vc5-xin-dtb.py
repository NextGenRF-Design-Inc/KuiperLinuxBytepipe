#!/usr/bin/env python3
"""Drop the bogus 24 MHz vc5-xin so the VersaClock uses its internal crystal.

Eleven of the twelve prebuilt device trees declare the 5P49V5935's reference as
an EXTERNAL 24 MHz fixed-clock:

    vc5-xin {
            compatible = "fixed-clock";
            clock-frequency = <0x16e3600>;   /* 24000000 */
    };
    ...
    clock-generator@6a {
            compatible = "idt,5p49v5935";
            clocks = <&vc5_xin>;
            clock-names = "xin";

The part's reference is its **integrated 25 MHz crystal**, which Renesas'
datasheet confirms and which is what Adam decided to use. With no "xin" the vc5
driver registers `internal-xtal` at its hardcoded 25 MHz, which is correct; with
this node the driver computes every output divider from 24 MHz, i.e. 4.17% off.

`sw/bytepipe.dts` -- the source in this repo -- has never had an xin, and
`dpd/system_dpd.dtb` does not either, so this brings the other blobs into line
with both rather than inventing anything.

**What this does NOT claim.** On an XCZU3EG, 2026-12-30, DisplayPort's psgtr
lane 3 failed to lock on one boot of a tree carrying this xin -- and then bound
on another tree that also carries it. So the xin is NOT established as the cause
of anything; it is simply wrong, and a wrong reference frequency is not a thing
to leave in a shipped device tree. Do not cite this patch as a DP fix.

    python3 -I sw/patch-vc5-xin-dtb.py prebuilt/basic/system.dtb ...
"""
import re
import subprocess
import sys


def dtc(args, data=None):
    r = subprocess.run(["dtc"] + args, input=data, capture_output=True)
    if r.returncode != 0:
        sys.exit("dtc failed: " + r.stderr.decode()[-400:])
    return r.stdout


def patch(path):
    dts = dtc(["-I", "dtb", "-O", "dts", path]).decode()
    if 'clock-names = "xin"' not in dts:
        return path, "no xin -- already on the internal crystal, left alone"

    # 1. the clock-generator node, by its compatible, so the i2c parent's own
    #    clocks property is never in scope
    m = re.search(r"(\n(\t+)clock-generator@6a \{\n)(.*?\n\2\};\n)", dts, re.S)
    if not m:
        return path, "no clock-generator@6a node"
    head, node = m.group(1), m.group(3)
    if "idt,5p49v5935" not in node:
        return path, "clock-generator@6a is not a 5P49V5935"

    xin_phandle = re.search(r"clocks = <(0x[0-9a-f]+)>;", node)
    if not xin_phandle:
        return path, 'xin named but no clocks property in the generator node'
    ph = xin_phandle.group(1)

    new_node = re.sub(r"[ \t]*clocks = <%s>;\n" % ph, "", node)
    new_node = re.sub(r'[ \t]*clock-names = "xin";\n', "", new_node)
    dts = dts[:m.start()] + head + new_node + dts[m.end():]

    # 2. the now-orphaned fixed-clock node that phandle pointed at
    before = dts
    dts = re.sub(
        r"\n(\t+)vc5-xin \{\n(?:.*?\n)??\1\};\n",
        "\n", dts, count=1, flags=re.S)
    if dts == before:
        return path, "removed xin from the generator, but found no vc5-xin node"

    if "0x16e3600" in dts:
        return path, "REFUSED: a 24 MHz constant is still present after patching"

    dtc(["-I", "dts", "-O", "dtb", "-o", path], dts.encode())
    return path, "xin removed -- now on the internal 25 MHz crystal"


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for p in sys.argv[1:]:
        print("%-48s %s" % patch(p))
