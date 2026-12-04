#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# fb_cart.c (the wide-screen test cart, remotefm1format docs/CAPABILITIES.md "Wide screens") built twice, committed:
# fb_cart.rfm1 with a "screens" list, fb_cart_noscreens.rfm1 without one (the host then takes the record's largest).
# A test fixture only.   RFMKit/Tests/RFMKitTests/Fixtures/build_fb.sh   (emcc on PATH)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
emcc -O2 "$HERE/fb_cart.c" -o "$HERE/fb_cart.wasm" --no-entry -sSTANDALONE_WASM -sINITIAL_MEMORY=2MB \
     -sALLOW_MEMORY_GROWTH=0 -sSTACK_SIZE=65536 -sERROR_ON_UNDEFINED_SYMBOLS=0
python3 -I - "$HERE/fb_cart.wasm" "$HERE" <<'PY'
import json, sys
wasm, here = sys.argv[1:]
def leb(v):
    o = bytearray()
    while True:
        c = v & 0x7F; v >>= 7
        o.append(c | (0x80 if v else 0))
        if not v: return bytes(o)
def pack(out, extra):
    m = {"rfm1": 1, "abi": 6, "id": "fbtest", "name": "Wide Screen Test", "version": "1.0", "license": "GPL-3.0-only",
         "source_url": "https://github.com/Quixotic7/RemoteFM1IOS@0000000000000000000000000000000000000000",
         "authors": ["RemoteFM1 tests"], "wants": ["fb1"]}
    m.update(extra)
    nm, js = b"rfm1", json.dumps(m, separators=(",", ":")).encode()
    body = leb(len(nm)) + nm + js
    open(out, "wb").write(open(wasm, "rb").read() + b"\0" + leb(len(body)) + body)
pack(here + "/fb_cart.rfm1", {"screens": [[480, 272], [400, 240], [320, 240], [480, 320], [240, 240]]})
pack(here + "/fb_cart_noscreens.rfm1", {})
PY
rm -f "$HERE/fb_cart.wasm"
echo "build_fb: $HERE/fb_cart.rfm1, fb_cart_noscreens.rfm1"
