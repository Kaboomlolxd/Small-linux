#!/usr/bin/env python3
"""Let the fixed 486 profile omit x86 dynamic signal-frame support."""
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text()
old = "\tselect DYNAMIC_SIGFRAME\n"
new = "\tselect DYNAMIC_SIGFRAME\t\tif !X86_TINY_TEXT\n"
if source.count(old) != 1:
    raise SystemExit("expected one x86 DYNAMIC_SIGFRAME select")
path.write_text(source.replace(old, new))
