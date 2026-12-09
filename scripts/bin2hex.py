#!/usr/bin/env python3
"""Raw little-endian binary -> one 32-bit hex word per line for $readmemh.
Usage: bin2hex.py <in.bin> <out.hex> [words]  (pads with NOPs to <words>)"""
import sys
data = open(sys.argv[1], "rb").read()
data += b"\0" * (-len(data) % 4)
words = [int.from_bytes(data[i:i + 4], "little") for i in range(0, len(data), 4)]
if len(sys.argv) > 3:
    words += [0x00000013] * (int(sys.argv[3]) - len(words))
with open(sys.argv[2], "w") as f:
    f.write("".join(f"{w:08x}\n" for w in words))
