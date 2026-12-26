#!/usr/bin/env python3
"""Scramble a value for Sources/Seal.swift so it is not readable in the app file.

Usage:  python3 tools/seal.py <salt> "<value>"
Prints the Swift byte array to paste into Seal.swift next to the same salt.
The key below MUST match `Seal.k` in Sources/Seal.swift.
Check a pasted array with:  python3 tools/seal.py --open <salt> 0x12,0x34,...
"""
import sys

KEY = [0xD7, 0x0B, 0xA0, 0xE1, 0x4E, 0x21, 0x6E, 0x71, 0xF3, 0x9D, 0xD0, 0xEA, 0x6E, 0x1C, 0xF5, 0xE3]


def mix(data, salt):
    out = []
    for i, b in enumerate(data):
        m = (i * 167 + salt * 13) & 0xFF
        out.append(b ^ KEY[(i + salt) % len(KEY)] ^ m)
    return out


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "--open":
        salt = int(sys.argv[2])
        data = [int(x, 16) for x in sys.argv[3].replace(" ", "").split(",") if x]
        print(bytes(mix(data, salt)).decode("utf-8"))
        return
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)
    salt = int(sys.argv[1])
    enc = mix(list(sys.argv[2].encode("utf-8")), salt)
    print("[" + ", ".join("0x%02X" % b for b in enc) + "]")


if __name__ == "__main__":
    main()
