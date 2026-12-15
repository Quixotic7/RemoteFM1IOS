#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 RemoteFM1 contributors
# A built-in core's skin, from its .rfm1 (docs/RFM1-FORMAT.md section 8): the custom sections rfm1.skin,
# rfm1.skin.background and rfm1.skin.background.landscape written to RFMKit/Sources/RFMKit/Resources/Skins/<id>/
# under those names. The app shows them while the built-in core plays (SkinStore.firmwareSkin), as it shows an
# imported file's own. Only firmwares whose skin may ship in the app: today FIZZ and ChoralRoot, both the owner's.
#
#   scripts/builtin_skins.py <core id> <file.rfm1>      e.g. fizz fizz-0.13.0.rfm1 (from RemoteFM1FW's releases)
import os
import sys

NAMES = ("rfm1.skin", "rfm1.skin.background", "rfm1.skin.background.landscape")


def sections(b):
    if b[:4] != b"\0asm":
        sys.exit("not a WebAssembly file")
    at, out = 8, {}

    def u32():
        nonlocal at
        v = s = 0
        while True:
            c = b[at]
            at += 1
            v |= (c & 0x7F) << s
            s += 7
            if not c & 0x80:
                return v

    while at < len(b):
        kind = b[at]
        at += 1
        n = u32()
        end = at + n
        if kind == 0:
            ln = u32()
            name = b[at:at + ln].decode("utf-8", "replace")
            at += ln
            if name in NAMES:
                out[name] = b[at:end]
        at = end
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__ or "usage: builtin_skins.py <core id> <file.rfm1>")
    core, path = sys.argv[1], sys.argv[2]
    s = sections(open(path, "rb").read())
    if "rfm1.skin" not in s:
        sys.exit(f"{path} has no skin")
    root = os.path.join(os.path.dirname(__file__), "..", "RFMKit", "Sources", "RFMKit", "Resources", "Skins", core)
    os.makedirs(root, exist_ok=True)
    for n in os.listdir(root):
        os.remove(os.path.join(root, n))
    for n, d in s.items():
        with open(os.path.join(root, n), "wb") as f:
            f.write(d)
        print(f"{core}/{n}: {len(d)} bytes")


main()
