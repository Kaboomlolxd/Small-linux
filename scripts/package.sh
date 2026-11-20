#!/usr/bin/env bash
# Package the tagged project snapshot; generated archives stay outside Git.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"
mkdir -p dist
name=tiny-serial-0.1.0
git -c tar.umask=0022 archive --format=tar --prefix="$name/" v0.1.0 |
    gzip -9n > "dist/$name.tar.gz"
(cd dist; sha256sum "$name.tar.gz" > SHA256SUMS)
echo "$repo/dist/$name.tar.gz"
