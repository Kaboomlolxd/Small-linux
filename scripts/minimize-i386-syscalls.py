#!/usr/bin/env python3
"""Greedily remove i386 syscall handlers only when the QEMU demo still passes."""
import argparse
import os
import runpy
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

filter_table = runpy.run_path(str(Path(__file__).with_name("filter-i386-syscalls.py")))["filter_table"]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_table", type=Path, help="unmodified syscall_32.tbl from pinned source")
    parser.add_argument("build", type=Path, help="prepared Linux source/object build directory")
    parser.add_argument("allowlist", type=Path, help="starting syscall numbers, one per line")
    parser.add_argument("output", type=Path, help="directory for final image and minimized allowlist")
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--ram", type=int, default=4)
    parser.add_argument("--cpu", default="486")
    parser.add_argument("--only", help="comma-separated syscall numbers to attempt removing")
    args = parser.parse_args()
    if args.jobs < 1 or args.ram < 1:
        parser.error("jobs and RAM must be positive")

    build = args.build.resolve()
    source = args.source_table.read_text()
    allowed = {int(v) for v in args.allowlist.read_text().splitlines() if v.strip()}
    objcopy = build.parents[1] / "tool/bin/i686-linux-objcopy"
    # Kbuild paths are passed via the standard environment used by build-stream-cut.sh.
    cross = build.parents[1] / "tool/bin/i686-linux-"
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    src = build.parent / "src"
    table = src / "arch/x86/entry/syscalls/syscall_32.tbl"
    kernel = build / "arch/x86/boot/bzImage"
    smoke = args.repo.resolve() / "scripts/smoke.py"
    env = dict(os.environ)
    env.update(ARCH="i386", CROSS_COMPILE=str(cross), LOCALVERSION="",
               SOURCE_DATE_EPOCH="1704067200", KBUILD_BUILD_USER="tiny",
               KBUILD_BUILD_HOST="serial", KBUILD_BUILD_VERSION="1",
               KBUILD_BUILD_TIMESTAMP="Mon Jan  1 00:00:00 UTC 2024",
               LC_ALL="C", TZ="UTC", PATH="/usr/local/bin:/usr/bin:/bin")
    with tempfile.TemporaryDirectory(prefix="tiny-syscall-min.") as tmp:
        tmpdir = Path(tmp)
        encoder = tmpdir / "encoder"
        encoder.write_text("#!/bin/sh\nset -eu\n[ \"$*\" = \"--check=crc32 --x86 --lzma2=,dict=32MiB\" ]\n"
                           "exec xz -c -T1 --check=crc32 --x86 --lzma2=preset=9e,dict=2MiB,lc=4,pb=0\n")
        encoder.chmod(0o755)

        def build_and_test(numbers: set[int], label: str) -> bool:
            keep = tmpdir / "keep.txt"
            keep.write_text("".join(f"{v}\n" for v in sorted(numbers)))
            filtered, count = filter_table(args.source_table, keep)
            table.write_text(filtered)
            log = tmpdir / f"{label}.build.log"
            with log.open("wb") as output:
                result = subprocess.run(
                    ["make", "-C", str(src), f"O={build}", f"KCFLAGS=-Oz",
                     f"XZ={encoder}", f"-j{args.jobs}", "bzImage"],
                    stdout=output, stderr=subprocess.STDOUT, env=env)
            if result.returncode:
                print(f"{label}\tbuild-fail\t{log}", flush=True)
                return False
            candidate = tmpdir / "image"
            candidate.mkdir(exist_ok=True)
            shutil.copy2(kernel, candidate / "bzImage")
            check = subprocess.run([sys.executable, str(smoke), str(candidate),
                                    "--ram", str(args.ram), "--cpu", args.cpu],
                                   capture_output=True, text=True, env=env)
            image_size = kernel.stat().st_size
            if check.returncode:
                print(f"{label}\tFAIL\t{image_size}\t{check.stderr.strip().splitlines()[-1:]}", flush=True)
                return False
            print(f"{label}\tPASS\t{image_size}\t{len(numbers)} syscalls\t{check.stdout.strip()}", flush=True)
            return True

        if not build_and_test(allowed, "start"):
            raise RuntimeError("starting allowlist did not pass; no cuts attempted")
        candidates = sorted(allowed if args.only is None else
                            allowed & {int(v) for v in args.only.split(",") if v})
        for number in candidates:
            candidate = allowed - {number}
            if build_and_test(candidate, f"drop-{number}"):
                allowed = candidate
        keep = out / "syscall-keep.txt"
        keep.write_text("".join(f"{v}\n" for v in sorted(allowed)))
        final_table, _ = filter_table(args.source_table, keep)
        table.write_text(final_table)
        result = subprocess.run(["make", "-C", str(src), f"O={build}",
                                 "KCFLAGS=-Oz", f"XZ={encoder}",
                                 f"-j{args.jobs}", "bzImage"], env=env)
        if result.returncode:
            raise RuntimeError("final minimized kernel failed to rebuild")
        shutil.copy2(kernel, out / "bzImage")
        shutil.copy2(build / "arch/x86/boot/compressed/vmlinux.bin.xz", out / "member.xz")
        member = out / "member.xz"
        stream = out / "kernel.elf.xz"
        stream.write_bytes(member.read_bytes()[:-4])
        member.unlink()
        ordinary = tmpdir / "kernel.elf"
        subprocess.run([str(objcopy), "-R", ".comment", "-S",
                        str(build / "vmlinux"), str(ordinary)], check=True)
        shutil.copy2(build / "arch/x86/boot/compressed/vmlinux.bin", out / "kernel.elf")
        size_json = subprocess.check_output([sys.executable, str(args.repo.resolve() / "scripts/measure-stream.py"),
                                             str(build), str(ordinary)], env=env, text=True)
        (out / "sizes.json").write_text(size_json)
        (out / "SHA256SUMS").write_text(subprocess.check_output(
            ["sha256sum", "bzImage", "kernel.elf", "kernel.elf.xz", "syscall-keep.txt"],
            cwd=out, env=env, text=True))
        print(f"FINAL\t{len(allowed)} syscall handlers retained\t{out}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"error: {error}", file=sys.stderr)
        sys.exit(1)
