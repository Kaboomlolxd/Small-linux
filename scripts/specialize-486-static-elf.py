#!/usr/bin/env python3
"""Restrict the fixed 486 ELF loader to static ET_EXEC programs."""
from pathlib import Path
import sys

path = Path(sys.argv[1])
static_exec_only = len(sys.argv) > 2 and sys.argv[2] == "--et-exec-only"
source = path.read_text()
interp_old = """\t\tif (elf_ppnt->p_type != PT_INTERP)
\t\t\tcontinue;

\t\t/*
"""
new = """\t\tif (elf_ppnt->p_type != PT_INTERP)
\t\t\tcontinue;

\t\tif (IS_ENABLED(CONFIG_X86_TINY_TEXT)) {
\t\t\tretval = -ENOEXEC;
\t\t\tgoto out_free_ph;
\t\t}

\t\t/*
"""
if source.count(interp_old) != 1:
    raise SystemExit("expected one ELF PT_INTERP scan site")
source = source.replace(interp_old, new)
if static_exec_only:
    type_old = """\tif (elf_ex->e_type != ET_EXEC && elf_ex->e_type != ET_DYN)
\t\tgoto out;
"""
    type_new = """\tif (IS_ENABLED(CONFIG_X86_TINY_TEXT)) {
\t\tif (elf_ex->e_type != ET_EXEC)
\t\t\tgoto out;
\t} else if (elf_ex->e_type != ET_EXEC && elf_ex->e_type != ET_DYN) {
\t\tgoto out;
\t}
"""
    if source.count(type_old) != 1:
        raise SystemExit("expected one ELF type check")
    source = source.replace(type_old, type_new)
path.write_text(source)
