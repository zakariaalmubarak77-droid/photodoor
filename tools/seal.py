#!/usr/bin/env python3
"""Scramble values for Sources/Seal.swift so they are not readable in the app file.

Short value  -> byte array:   python3 tools/seal.py <salt> "<value>"
Long value   -> base64 blob:  python3 tools/seal.py --b64 <salt> "<value>"
Check a byte array:           python3 tools/seal.py --open  <salt> 0x12,0x34,...
Check a base64 blob:          python3 tools/seal.py --openb64 <salt> "<base64>"

The key below MUST match `Seal.k` in Sources/Seal.swift.
"""
import base64
import sys

KEY = [0xD7, 0x0B, 0xA0, 0xE1, 0x4E, 0x21, 0x6E, 0x71, 0xF3, 0x9D, 0xD0, 0xEA, 0x6E, 0x1C, 0xF5, 0xE3]


def mix(data, salt):
    return bytes(b ^ KEY[(i + salt) % len(KEY)] ^ ((i * 167 + salt * 13) & 0xFF) for i, b in enumerate(data))


def main():
    a = sys.argv
    if len(a) == 4 and a[1] == "--open":
        salt = int(a[2]); data = [int(x, 16) for x in a[3].replace(" ", "").split(",") if x]
        sys.stdout.write(mix(data, salt).decode("utf-8")); return
    if len(a) == 4 and a[1] == "--openb64":
        salt = int(a[2]); data = base64.b64decode(a[3])
        sys.stdout.write(mix(data, salt).decode("utf-8")); return
    if len(a) == 4 and a[1] == "--b64":
        salt = int(a[2])
        print(base64.b64encode(mix(a[3].encode("utf-8"), salt)).decode("ascii")); return
    if len(a) == 3:
        salt = int(a[1])
        print("[" + ", ".join("0x%02X" % b for b in mix(a[2].encode("utf-8"), salt)) + "]"); return
    print(__doc__); sys.exit(1)


if __name__ == "__main__":
    main()
