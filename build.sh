#!/bin/bash
# builds u-boot for quartz and packs it the way depthcharge wants a kernel:
# legacy lz4, android boot image, plus a usb disk image for trying it from a
# stick.
# usage: ./build.sh
# output: out/ (boot.img, init_boot.img, vendor_boot.img, dtbo.img) and
# out/quartz-uboot.img for a usb stick
#
# the quartz-boot package takes its boot images from out/.
#
# needs checkouts of quartz-loader and quartz-support next to this one, and the
# community hp-googlebook-linux tree for its image tool (QUARTZ_REF).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
top=$(dirname "$here")
ref=${QUARTZ_REF:-$top/../ref/hp-googlebook-linux}
commit=af98660d5964864feb70e7a7b5d963725e11c1fd
image=quartz-uboot-build
# the name and build time in the version banner. this binary was proven on
# the laptop under the name boot3, and both are pinned so the build stays byte
# for byte that one. a build that differs in any byte has to be tried from a
# stick before it goes onto the internal disk: give it a new name and a new
# date here when that happens.
name=boot3
epoch=1798647037

if [ ! -d "$here/src/.git" ]; then
    git init -q "$here/src"
    git -C "$here/src" remote add origin https://source.denx.de/u-boot/u-boot.git
fi
if [ "$(git -C "$here/src" rev-parse -q --verify HEAD || true)" != "$commit" ]; then
    git -C "$here/src" fetch -q --depth 1 origin "$commit"
    git -C "$here/src" checkout -q -f FETCH_HEAD
fi
# back to the pinned tree, including files a patch added. also on the way out.
clean() { git -C "$here/src" checkout -q -f "$commit" && git -C "$here/src" clean -fdq; }
trap clean EXIT

podman image exists "$image" ||
    podman build --arch amd64 -t "$image" -f "$here/Containerfile" "$here"

# the boot menu must add the same kernel arguments as the rescue loader
want=$(sed -n 's/^board_cmdline="\(.*\)"$/\1/p' "$top/quartz-loader/build.sh")
grep -qxF "blsmenu_append=$want" "$here/quartz.env" || {
    echo "quartz.env: blsmenu_append differs from quartz-loader/build.sh: $want" >&2
    exit 1
}

clean
for p in "$here"/patches/*.patch; do
    git -C "$here/src" apply "$p"
done

podman run --rm --arch amd64 -e SOURCE_DATE_EPOCH=$epoch -v "$here":/work:z -w /work/src "$image" bash -euo pipefail -c "
    m='make -s O=/work/build CROSS_COMPILE=aarch64-linux-gnu-'
    mkdir -p /work/build
    scripts/kconfig/merge_config.sh -m -O /work/build configs/qcom_defconfig \
        /work/quartz-common.config /work/quartz.config > /dev/null
    echo 'CONFIG_LOCALVERSION=\"-quartz-$name\"' >> /work/build/.config
    \$m olddefconfig
    # the board devicetrees aren't used, so don't show their warnings
    \$m -j\$(nproc) u-boot-nodtb.bin 2>&1 | { grep -v -e 'Warning (' -e 'also defined at' || true; }
"

# a menu on the video console is unreadable without ansi escape handling,
# and that option has gone missing before when another one was dropped
grep -qx 'CONFIG_VIDEO_ANSI=y' "$here/build/.config" || {
    echo "CONFIG_VIDEO_ANSI is not set, the menu would be unreadable" >&2
    exit 1
}

out=$here/out
mkdir -p "$out"
cp "$here/build/.config" "$out/u-boot.config"
# u-boot looks for a built-in devicetree right after its last byte. make
# sure it finds zeros there and not whatever was in memory, so it always
# takes the devicetree depthcharge passes.
{ cat "$here/build/u-boot-nodtb.bin"; head -c 4096 /dev/zero; } > "$out/u-boot.bin"
# the same compression the kernel build uses for the loader's Image.lz4
lz4 -l -9 -f -q "$out/u-boot.bin" "$out/u-boot.bin.lz4"
mk="python3 -I $ref/tools/mkimages.py"
$mk boot --kernel "$out/u-boot.bin.lz4" -o "$out/boot.img"
# depthcharge loads all five partitions. u-boot never looks at the
# ramdisks, so both get a near-empty one (a cpio with just /dev). it's a
# file here and not generated, because a cpio carries a timestamp and the
# images should come out the same every time.
$mk init_boot --ramdisk "$here/empty-ramdisk.cpio" -o "$out/init_boot.img"
$mk vendor_boot --cmdline "quartz-uboot-$name" --ramdisk "$here/empty-ramdisk.cpio" \
    -o "$out/vendor_boot.img"
cp "$ref/out/vbmeta.img" "$out/"
# the devicetree every kernel is started with comes from this image, so
# it's always made from the current kernel and never copied from elsewhere
sh "$top/quartz-support/tools/make-dtbo.sh" "$out/dtbo.img"
bash "$top/quartz-support/tools/make-usb-image.sh" "$out" "$out/quartz-uboot.img" > "$out/usb-image.log"
ls -l "$out/quartz-uboot.img"
