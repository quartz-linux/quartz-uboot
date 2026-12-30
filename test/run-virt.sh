#!/bin/bash
# runs the test binary on qemu's virt machine with its own devicetree and a
# serial console. keys for the menu come from stdin.
# usage: printf '<keys>' | test/run-virt.sh <disk image> <seconds>
here=$(cd "$(dirname "$0")/.." && pwd)
timeout "$2" qemu-system-aarch64 -M virt,virtualization=on,gic-version=3 -cpu cortex-a76 -m 4G \
    -kernel "$here/test/cache/u-boot-60000000.bin" \
    -device loader,file="$1",addr=0x60000000,force-raw=on \
    -display none -monitor none -serial stdio
