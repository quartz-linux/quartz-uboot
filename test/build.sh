#!/bin/bash
# builds the qemu test binary: the same patches, minimal config. run ../build.sh
# once first, it fetches the source and makes the build container.
# usage: test/build.sh <disk address, hex> <disk size in 512 byte blocks, hex> [extra environment line]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
commit=$(sed -n 's/^commit=//p' "$here/build.sh")
clean() { git -C "$here/src" checkout -q -f "$commit" && git -C "$here/src" clean -fdq; }
trap clean EXIT
clean
for p in "$here"/patches/*.patch; do
    git -C "$here/src" apply "$p"
done
mkdir -p "$here/test/cache"
{ cat "$here/test/qemu.env"; echo "disk_addr=$1"; echo "disk_blocks=$2"; echo "${3:-}"; } > "$here/test/cache/qemu.env"
sed 's|/work/test/qemu.env|/work/test/cache/qemu.env|' "$here/test/qemu.config" > "$here/test/cache/qemu.config"
podman run --rm --arch amd64 -v "$here":/work:z -w /work/src quartz-uboot-build bash -euo pipefail -c "
    m='make -s O=/work/test/cache/build CROSS_COMPILE=aarch64-linux-gnu-'
    mkdir -p /work/test/cache/build
    scripts/kconfig/merge_config.sh -m -O /work/test/cache/build configs/qcom_defconfig \
        /work/quartz-common.config /work/test/cache/qemu.config > /dev/null
    \$m olddefconfig
    \$m -j\$(nproc) u-boot-nodtb.bin 2>&1 | { grep -v -e 'Warning (' -e 'also defined at' || true; }
"
{ cat "$here/test/cache/build/u-boot-nodtb.bin"; head -c 4096 /dev/zero; } > "$here/test/cache/u-boot-$1.bin"
ls -l "$here/test/cache/u-boot-$1.bin"
