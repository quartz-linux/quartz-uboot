#!/bin/bash
# runs the test binary on qemu's virt machine laid out like the laptop: the
# devicetree captured there (its /memory and reserved regions as they are) is
# put at 0xda800000, where depthcharge puts it and inside a no-map region, and
# a few instructions stand in for the firmware's jump: x0 = devicetree, el2,
# mmu off. u-boot itself goes to 0xa0000000. there's no console device in that
# devicetree: output is read back from a stand-in for coreboot's memory
# console. after <seconds> the cpu state, the console and optionally 1 MiB of
# memory (the devicetree handed to the kernel, once x0 is known) are saved to
# test/cache/. the panel's framebuffer is saved too, as test/cache/quartz-fb.png
# at half size.
# usage: test/run-quartz.sh <disk image> <seconds> [address to save 1 MiB from]
here=$(cd "$(dirname "$0")/.." && pwd)
c=$here/test/cache
top=$(dirname "$here")
python3 -I - "$c" <<'PY'
import struct, sys
c = sys.argv[1]
# a coreboot table with one record: the console, at the address the laptop has it
rec = struct.pack("<IIQ", 0x17, 16, 0x8669e000)
open(c + "/cbtable.bin", "wb").write(b"LBIO" + struct.pack("<IIIII", 24, 0, len(rec), 0, 1) + rec)
open(c + "/cbcons.bin", "wb").write(struct.pack("<II", 0x20000 - 8, 0))
# ldr x0, fdt; ldr x4, entry; mov x1..x3, xzr; br x4
open(c + "/jump.bin", "wb").write(struct.pack("<6I2Q", 0x580000c0, 0x580000e4, 0xaa1f03e1, 0xaa1f03e2,
                                              0xaa1f03e3, 0xd61f0080, 0xda800000, 0xa0000000))
PY
(sleep "$2"; echo "info registers"; sleep 1
 echo "pmemsave 0x8669e000 0x20000 \"$c/quartz.cons\""; sleep 2
 echo "pmemsave 0xe4800000 20736000 \"$c/quartz.fb\""; sleep 3
 [ -n "$3" ] && { echo "pmemsave 0x$3 0x100000 \"$c/quartz.fdt\""; sleep 2; }
 echo quit) |
timeout $(($2 + 30)) qemu-system-aarch64 -M virt,virtualization=on,gic-version=3 -cpu cortex-a76 -m 47G \
    -device loader,file="$top/../logs/running-fdt-mainline.dtb",addr=0xda800000,force-raw=on \
    -device loader,file="$c/u-boot-900000000.bin",addr=0xa0000000,force-raw=on \
    -device loader,file="$c/jump.bin",addr=0x9ff00000,force-raw=on \
    -device loader,addr=0x9ff00000,cpu-num=0 \
    -device loader,file="$c/cbtable.bin",addr=0x86182000,force-raw=on \
    -device loader,file="$c/cbcons.bin",addr=0x8669e000,force-raw=on \
    -device loader,file="$1",addr=0x900000000,force-raw=on \
    -display none -serial null -monitor stdio > "$c/quartz.mon" 2>&1
grep -a -o -E "PC=[0-9a-f]+ +X00=[0-9a-f]+" "$c/quartz.mon" | head -1
python3 -I - "$c" <<'PY'
import struct, sys
c = sys.argv[1]
d = open(c + "/quartz.cons", "rb").read()
size, cur = struct.unpack_from("<II", d)
sys.stdout.write(d[8:8 + (cur & 0xfffffff)].decode("latin1"))
PY
python3 -I - "$c" <<'PY'
import struct, sys, zlib
c = sys.argv[1]
w, h = 2880, 1800
d = open(c + "/quartz.fb", "rb").read()
rows = []
for y in range(0, h, 2):
    row = d[y * w * 4:(y + 1) * w * 4]
    # x8r8g8b8 little endian is b g r x in memory. every second pixel.
    rows.append(b"\0" + bytes(row[x * 8 + 2 - i] for x in range(w // 2) for i in range(3)))
def chunk(t, b):
    return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w // 2, h // 2, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(b"".join(rows))) + chunk(b"IEND", b"")
open(c + "/quartz-fb.png", "wb").write(png)
PY
