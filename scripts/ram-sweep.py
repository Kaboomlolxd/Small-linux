#!/usr/bin/env python3
"""Test every whole-MiB setting in a range with a fresh emulated machine each time."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("image", type=Path)
parser.add_argument("--max", type=int, default=32)
parser.add_argument("--jobs", type=int, default=2)
parser.add_argument("--timeout", type=float, default=15)
parser.add_argument("--cpu", default="pentium3", help="QEMU CPU model (default: pentium3)")
args = parser.parse_args()
if args.max < 1 or args.jobs < 1 or args.timeout <= 0:
    parser.error("limits must be positive")

def test(mib):
    p = subprocess.run([sys.executable, str(Path(__file__).with_name("smoke.py")),
                        str(args.image), "--ram", str(mib), "--timeout", str(args.timeout),
                        "--cpu", args.cpu],
                       capture_output=True, text=True, errors="replace")
    if p.returncode == 0:
        return mib, "pass"
    if "FAIL (" not in p.stderr:
        raise RuntimeError(p.stderr)
    return mib, "fail: " + p.stderr.split("FAIL (")[-1].split("): ", 1)[-1].strip()

print("MiB\tresult", flush=True)
with ThreadPoolExecutor(max_workers=args.jobs) as pool:
    for mib, result in pool.map(test, range(1, args.max + 1)):
        print(f"{mib}\t{result}", flush=True)
