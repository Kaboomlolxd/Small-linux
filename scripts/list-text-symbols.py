#!/usr/bin/env python3
"""Print linked text symbols and sizes from GNU nm's -S output."""
import sys


rows = []
for line in sys.stdin:
    fields = line.rstrip().split(maxsplit=3)
    if len(fields) != 4:
        continue
    address, size, kind, name = fields
    if kind not in {"t", "T"}:
        continue
    try:
        size_bytes = int(size, 16)
    except ValueError:
        continue
    if size_bytes:
        rows.append((size_bytes, name))

print("bytes\tsymbol")
for size, name in sorted(rows, key=lambda row: (-row[0], row[1])):
    print(f"{size}\t{name}")
