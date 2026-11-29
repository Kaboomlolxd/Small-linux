#!/usr/bin/env python3
"""Stage a test-only WPA2 access point initramfs for mac80211_hwsim."""

import argparse
import hashlib
from pathlib import Path
import subprocess
import tarfile
import tempfile
import urllib.request


MIRROR = "https://dl-cdn.alpinelinux.org/alpine/v3.22/main/x86/"
PACKAGES = {
    "hostapd-2.11-r4.apk": (
        "a1035b7458ed67842034f180855dec51125fd77d3f83376452b0755c7a85993e",
        ("usr/sbin/hostapd",),
    ),
    "musl-1.2.5-r13.apk": (
        "3e13bc32b4a00673c3f44e139a8eb24bf4abf0ebd57a97dc060216906daf9d73",
        ("lib/ld-musl-i386.so.1",),
    ),
    "libcrypto3-3.5.9-r2.apk": (
        "68301c5cbd649f5b8bc8600e64ac1b0ed634908553857d20eceda69bbd1249c4",
        ("usr/lib/libcrypto.so.3",),
    ),
    "libssl3-3.5.9-r2.apk": (
        "83722def5a18c69254ad17748d6f6b562094c1169a646bcb5dee5c3d80d1ae3e",
        ("usr/lib/libssl.so.3",),
    ),
    "libnl3-3.11.0-r0.apk": (
        "8fc58715748673279279e5984cdab07aae55cbf26b0aabd1e9ac742ecbe65c74",
        ("usr/lib/libnl-3.so.200", "usr/lib/libnl-genl-3.so.200"),
    ),
}
SSID = "tiny-footprint-fixture"
PASSPHRASE = "tiny-footprint-test-only"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--cache", type=Path,
                        default=Path.home() / ".cache/small-linux-minibase/ap-test")
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        for package, (digest, paths) in PACKAGES.items():
            local = args.cache / package
            if not local.exists():
                with urllib.request.urlopen(MIRROR + package, timeout=30) as response:
                    content = response.read()
                if hashlib.sha256(content).hexdigest() != digest:
                    raise ValueError(f"{package}: checksum mismatch")
                local.write_bytes(content)
            if hashlib.sha256(local.read_bytes()).hexdigest() != digest:
                raise ValueError(f"{local}: checksum mismatch")
            with tarfile.open(local, "r:gz", ignore_zeros=True) as archive:
                members = {member.name.removeprefix("./"): member for member in archive}
                for path in paths:
                    destination = root / path
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    member = members[path]
                    if member.issym():
                        member = members[str(Path(path).parent / member.linkname)]
                    with archive.extractfile(member) as contents:
                        destination.write_bytes(contents.read())
                    destination.chmod(member.mode & 0o755)
        (root / "lib/libc.musl-x86.so.1").symlink_to("ld-musl-i386.so.1")
        test = root / "test"
        test.mkdir()
        (test / "hostapd.conf").write_text(
            "interface=wlan1\ndriver=nl80211\nhw_mode=g\nchannel=1\n"
            f"ssid={SSID}\nwpa=2\nwpa_key_mgmt=WPA-PSK\n"
            f"rsn_pairwise=CCMP\nwpa_passphrase={PASSPHRASE}\n"
        )
        files = sorted(p.relative_to(root).as_posix() for p in root.rglob("*"))
        with args.output.open("wb") as output:
            subprocess.run(["cpio", "--quiet", "-o", "-H", "newc", "--owner=0:0"],
                           cwd=root, input="".join(f"{p}\n" for p in files).encode(),
                           stdout=output, check=True)


if __name__ == "__main__":
    main()
