#!/usr/bin/env bash
set -euo pipefail

profile=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(realpath -m -- "${1:?usage: build-userspace.sh ROOT [workbench|cmd|pipeline|core] [compact|baseline]}")
mode=${2:-workbench}
variant=${3:-compact}
extras=${MINIBASE_EXTRAS:-0}
[[ $extras == 0 || $extras == 1 ]] || { echo 'MINIBASE_EXTRAS must be 0 or 1' >&2; exit 1; }
case "$mode" in
    workbench|cmd|pipeline|core) ;;
    *) echo "Userspace must be workbench, cmd, pipeline, or core." >&2; exit 1 ;;
esac
case "$variant" in
    compact|baseline) ;;
    *) echo "Userspace build must be compact or baseline." >&2; exit 1 ;;
esac
cache=${MINIBASE_CACHE:-"$HOME/.cache/small-linux-minibase"}
jobs=${JOBS:-$(nproc)}
minibase_revision=51a6179239354ea99a6a6e2095c26cf46f5a52e8

mkdir -p -- "$cache"
cache=$(realpath -- "$cache")
exec 8>"$cache/userspace.lock"
flock 8

# Use a dedicated checkout to avoid changing any other Minibase trees.
source=$cache/minibase-$minibase_revision
if [[ $variant == compact ]]; then
    source+=-compact
fi
if [[ ! -d $source/.git ]]; then
    git init -q "$source"
fi
if ! git -C "$source" cat-file -e "$minibase_revision^{commit}" 2>/dev/null; then
    git -C "$source" fetch --depth=1 https://github.com/arsv/minibase.git "$minibase_revision"
fi
git -C "$source" checkout --detach "$minibase_revision"
if [[ -n $(git -C "$source" status --porcelain --untracked-files=no) ]]; then
    echo "The pinned Minibase checkout has local changes." >&2
    exit 1
fi
if [[ $mode == core ]]; then
    core_patch="$profile/minibase-core-i386.patch"
    patch_id=$(sha256sum < "$core_patch")
    core_source="$cache/minibase-core-$minibase_revision-${patch_id%% *}"
    if [[ ! -d $core_source ]]; then
        stage=$(mktemp -d "$cache/core-stage.XXXXXXXX")
        trap 'rm -rf -- "$stage"' EXIT
        git -C "$source" archive "$minibase_revision" | tar -xf - -C "$stage"
        (cd -- "$stage" && git apply "$core_patch")
        mv -- "$stage" "$core_source"
        trap - EXIT
    fi
    source=$core_source
fi

flags='-Os -m32 -march=i486'
if [[ $variant == compact ]]; then
    flags='-Oz -m32 -march=i486 -ffunction-sections -fdata-sections -Wl,--gc-sections,--build-id=none,-z,noseparate-code'
fi
mkdir -p -- "$root/bin"
(
    cd -- "$source"
    ./configure arch=i386 "cflags=$flags"
    make -j"$jobs" libs
    if [[ $mode == pipeline ]]; then
        ./mini-cc -DTINYBOX_MINIBASE -c "$profile/../minimal-userspace/tinybox.c" -o "$root/tinybox.o"
        ./mini-cc -o "$root/bin/tinybox" "$root/tinybox.o"
        strip -s "$root/bin/tinybox"
        exit
    fi
    make -j"$jobs" -C temp/cmd cmd
    if [[ $mode == core ]]; then
        make -j"$jobs" -C src/svchub svchub svcctl
        make -j"$jobs" -C src/wsupp wsupp wifi
        make -j"$jobs" -C src/dhconf dhconf
        make -j"$jobs" -C src/netcfg ifcfg ip4info
        ./mini-cc -DMINIBASE_CORE -c "$profile/init.c" -o "$root/init.o"
        ./mini-cc -o "$root/init" "$root/init.o"
        strip -s "$root/init"
        for binary in temp/cmd/cmd src/svchub/{svchub,svcctl} src/wsupp/{wsupp,wifi} \
            src/dhconf/dhconf src/netcfg/{ifcfg,ip4info}; do
            strip -s -o "$root/bin/${binary##*/}" "$binary"
        done
        exit
    fi
    make -j"$jobs" -C src/debug hexdump
    init_flags=()
    if [[ $mode == workbench ]]; then
        make -j"$jobs" -C src/utils copy list pslist
        strip -s -o "$root/bin/copy" src/utils/copy
        strip -s -o "$root/bin/list" src/utils/list
        strip -s -o "$root/bin/pslist" src/utils/pslist
    else
        init_flags=(-DMINIBASE_NO_PROC)
    fi
    ./mini-cc "${init_flags[@]}" -c "$profile/init.c" -o "$root/init.o"
    ./mini-cc -o "$root/init" "$root/init.o"
    strip -s "$root/init"
    strip -s -o "$root/bin/cmd" temp/cmd/cmd
    strip -s -o "$root/bin/hexdump" src/debug/hexdump
    if ((extras)); then
        ./mini-cc -c "$profile/cat.c" -o "$root/cat.o"
        ./mini-cc -o "$root/bin/cat" "$root/cat.o"
        strip -s "$root/bin/cat"
        if [[ $mode == workbench ]]; then
            make -j"$jobs" -C src/utils delete
            strip -s -o "$root/bin/delete" src/utils/delete
        fi
    fi
)

cp -- "$source/COPYING" "$root/Minibase-COPYING"
if [[ $mode == core ]]; then
    cat > "$root/rootfs.list" <<EOF
dir /bin 755 0 0
dir /dev 755 0 0
dir /proc 555 0 0
dir /sys 555 0 0
dir /base 755 0 0
dir /base/run 755 0 0
dir /base/var 700 0 0
dir /base/etc 755 0 0
dir /base/etc/boot 755 0 0
dir /base/etc/init 755 0 0
dir /base/etc/net 755 0 0
nod /dev/console 600 0 0 c 5 1
nod /dev/null 666 0 0 c 1 3
nod /dev/tty 666 0 0 c 5 0
nod /dev/ttyS0 600 0 0 c 4 64
nod /dev/random 644 0 0 c 1 8
nod /dev/urandom 644 0 0 c 1 9
file /init $root/init 755 0 0
slink /base/etc/boot/startup /init 777 0 0
slink /base/etc/boot/shutdown /init 777 0 0
slink /base/etc/boot/failure /init 777 0 0
slink /base/etc/boot/shell /init 777 0 0
slink /base/etc/init/wifi /bin/wsupp 777 0 0
slink /base/etc/net/wifi-link /bin/dhconf 777 0 0
EOF
    for binary in cmd svchub svcctl wsupp wifi dhconf ifcfg ip4info; do
        printf 'file /bin/%s %s/bin/%s 755 0 0\n' "$binary" "$root" "$binary" >> "$root/rootfs.list"
    done
    exit
fi
if [[ $mode == pipeline ]]; then
    sed "s| root/bin/tinybox | $root/bin/tinybox |" \
        "$profile/../minimal-userspace/rootfs.list" > "$root/rootfs.list"
    exit
fi

printf 'Small Linux with Minibase\n' > "$root/motd"
proc_dir=
if [[ $mode == workbench ]]; then
    proc_dir='dir /proc 555 0 0'
fi
cat > "$root/rootfs.list" <<EOF
dir /bin 755 0 0
dir /dev 755 0 0
dir /etc 755 0 0
$proc_dir
dir /tmp 1777 0 0
nod /dev/console 600 0 0 c 5 1
nod /dev/null 666 0 0 c 1 3
nod /dev/ttyS0 600 0 0 c 4 64
file /init $root/init 755 0 0
file /etc/motd $root/motd 644 0 0
file /bin/cmd $root/bin/cmd 755 0 0
EOF
if [[ $mode == workbench ]]; then
    cat >> "$root/rootfs.list" <<EOF
file /bin/copy $root/bin/copy 755 0 0
file /bin/list $root/bin/list 755 0 0
file /bin/pslist $root/bin/pslist 755 0 0
EOF
fi
printf 'file /bin/hexdump %s/bin/hexdump 755 0 0\n' "$root" >> "$root/rootfs.list"
if ((extras)); then
    printf 'file /bin/cat %s/bin/cat 755 0 0\n' "$root" >> "$root/rootfs.list"
    if [[ $mode == workbench ]]; then
        printf 'file /bin/delete %s/bin/delete 755 0 0\n' "$root" >> "$root/rootfs.list"
    fi
fi
