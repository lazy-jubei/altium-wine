#!/usr/bin/env python3
"""Let Wine start a program directly when it can't load at its preferred address.

X2.EXE wants to load at 0x1400000000. On Apple silicon it's loaded elsewhere, and
load_main_exe() returns STATUS_IMAGE_NOT_AT_BASE, which is a success. build_initial_params()
in Wine 11.16 (dlls/ntdll/unix/env.c) takes any status but zero for a failure and starts the
program through start.exe. Altium then runs in a second process, from Wine's own loader: the
Dock shows it as "wine", and macOS doesn't know which app it belongs to.

The check after get_alternate_wineloader() becomes "is it an error" (js) instead of "is it not
zero" (jne). Errors still go through start.exe.

Usage: ntdll-relocated-start.py <in ntdll.so> <out ntdll.so>    (sign the result afterwards)
"""
import hashlib
import sys

STOCK_SHA256 = "375a19eba51dc5998e00f96843b6ca85c414ffa2ed1a9fc906963a7051f52cfe"
OFFSET = 0x748D
OLD = bytes.fromhex("4585f60f8568fdffff81e300200000")   # test r14d,r14d; jne start_exe; and ebx,0x2000
NEW = bytes.fromhex("4585f60f8868fdffff81e300200000")   # test r14d,r14d; js  start_exe; and ebx,0x2000


def main(src, dst):
    with open(src, "rb") as f:
        data = bytearray(f.read())
    if hashlib.sha256(data).hexdigest() != STOCK_SHA256 or data[OFFSET:OFFSET + len(OLD)] != OLD:
        sys.exit(f"{src} isn't the ntdll.so of the wine-staging 11.16 bundle")
    data[OFFSET:OFFSET + len(NEW)] = NEW
    with open(dst, "wb") as f:
        f.write(data)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
