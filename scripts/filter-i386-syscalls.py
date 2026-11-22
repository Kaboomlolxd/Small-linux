#!/usr/bin/env python3
"""Replace unneeded i386 syscall handlers while keeping the UAPI table intact."""
import argparse
from pathlib import Path
import sys


def filter_table(source: Path, allow_file: Path) -> tuple[str, int]:
    allowed = {int(line) for line in allow_file.read_text().splitlines()
               if line.strip() and not line.lstrip().startswith("#")}
    seen: set[int] = set()
    output: list[str] = []
    removed = 0
    for line in source.read_text().splitlines(keepends=True):
        fields = line.split()
        if len(fields) < 3 or not fields[0].isdecimal() or fields[1] != "i386":
            output.append(line)
            continue
        number = int(fields[0])
        seen.add(number)
        if number in allowed:
            output.append(line)
            continue
        # Keep the syscall name and number for generated UAPI macros, but point
        # every generated entry at the kernel's standard ENOSYS implementation.
        fields = fields[:3] + ["sys_ni_syscall"] * max(1, len(fields) - 3)
        output.append("\t".join(fields) + "\n")
        removed += 1
    missing = allowed - seen
    if missing:
        raise ValueError(f"allowlist contains absent i386 syscall numbers: {sorted(missing)}")
    return "".join(output), removed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("table", type=Path)
    parser.add_argument("allowlist", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    text, count = filter_table(args.table, args.allowlist)
    args.output.write_text(text)
    print(f"Filtered {count} i386 syscall handlers; retained all syscall numbers and names")
    return 0


if __name__ == "__main__":
    sys.exit(main())
