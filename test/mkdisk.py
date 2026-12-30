#!/usr/bin/python3
# builds a small disk image laid out like the laptop's ssd as far as the boot
# menu cares: gpt, a few android-style partitions with no filesystem, then an
# ext4 /boot with fedora-style boot loader entries.
# usage: mkdisk.py <out.img> <fedora vmlinuz> <id of the saved default>
import gzip, os, shutil, struct, subprocess, sys, tempfile

out, fedora_vmlinuz, saved = sys.argv[1:4]
mid = "0123456789abcdef0123456789abcdef"

def dummy_image():
    # an arm64 Image that does nothing: branch over the header, then spin.
    # what matters is where it's entered and what's in x0.
    h = struct.pack("<IIQQQQQQII", 0x14000010, 0, 0, 0x200000, 0xa, 0, 0, 0,
                    0x644d5241, 0)
    return h + struct.pack("<I", 0x14000000) + bytes(4096 - 68)

def zboot(payload_gz):
    # the header linux's zboot-header.S emits, as far as a loader reads it
    h = b"MZ\0\0zimg" + struct.pack("<II", 0x1000, len(payload_gz)) + bytes(8)
    h += b"gzip".ljust(32, b"\0")
    return h.ljust(0x1000, b"\0") + payload_gz

d = tempfile.mkdtemp()
boot = os.path.join(d, "boot")
os.makedirs(boot + "/loader/entries")
# fedora's /boot partition has a link to itself, so /boot/loader/entries is there too
os.symlink(".", boot + "/boot")
os.makedirs(boot + "/grub2")
os.makedirs(boot + "/uboot-test")

img = dummy_image()
kernels = {
    "7.3.11-300.gb16.fc45.aarch64": open(fedora_vmlinuz, "rb").read(),
    "7.2.11-300.fc45.aarch64": zboot(gzip.compress(img)),
    "7.3.9-300.quartz8.fc45.aarch64": gzip.compress(img),
    "7.4.0-0.quartz15next.fc45.aarch64": img,
    "0-rescue-" + mid: zboot(gzip.compress(img)),
}
# a tiny valid cpio, so the initrd path is exercised
cpio = subprocess.run(["cpio", "-o", "-H", "newc", "--quiet"], input=b"",
                      capture_output=True).stdout
root = "root=UUID=11111111-2222-3333-4444-555555555555 ro rootflags=subvol=root"
for ver, data in kernels.items():
    open(f"{boot}/vmlinuz-{ver}", "wb").write(data)
    open(f"{boot}/initramfs-{ver}.img", "wb").write(cpio)
    name = ver if ver.startswith("0-rescue") else f"{mid}-{ver}"
    title = f"Fedora Linux ({ver}) 45 (Workstation Edition)"
    options = f"{root} console=ttyAMA0 earlycon $tuned_params"
    initrd = f"/initramfs-{ver}.img $tuned_initrd"
    if "quartz15next" in ver:
        # the old fedora style: everything in grub's kernelopts variable
        options = "$kernelopts $tuned_params"
    if ver.startswith("0-rescue"):
        title = f"Fedora Linux (0-rescue-{mid}) 45 (Workstation Edition)"
    open(f"{boot}/loader/entries/{name}.conf", "w").write(
        f"title {title}\nversion {ver}\nlinux /vmlinuz-{ver}\n"
        f"initrd {initrd}\noptions {options}\n"
        "grub_users $grub_users\ngrub_arg --unrestricted\ngrub_class fedora\n")

open(boot + "/uboot-test/u-boot.bin", "wb").write(b"not a kernel")
for n in "ab":
    open(f"{boot}/loader/entries/uboot-test-{n}.conf", "w").write(
        f"title u-boot test {n}\nversion 99.0\nlinux /uboot-test/u-boot.bin\n")
open(f"{boot}/loader/entries/{mid}-gone.conf", "w").write(
    "title kernel file missing\nversion 99.1\nlinux /vmlinuz-gone\n")

env = (f"# GRUB Environment Block\nsaved_entry={saved}\n"
       f"kernelopts={root} console=ttyAMA0 from_grubenv=1\nboot_success=0\n")
open(boot + "/grub2/grubenv", "w").write(env.ljust(1024, "#"))

ext4 = os.path.join(d, "boot.ext4")
subprocess.run(["mke2fs", "-q", "-t", "ext4", "-L", "boot", "-d", boot, ext4,
                "56M"], check=True)

mib = 2048
parts = [("vbmeta_a", 1, None), ("init_boot_a", 1, None),
         ("vendor_boot_a", 1, None), ("boot_a", 2, None), ("dtbo_a", 1, None),
         ("misc", 1, None), ("fedora-boot", 56, ext4), ("fedora-root", 4, None)]
with open(out, "wb") as f:
    f.truncate(72 * 1024 * 1024)
script = "label: gpt\n"
at = mib
for name, size, _ in parts:
    script += f'start={at}, size={size * mib}, name="{name}"\n'
    at += size * mib
subprocess.run(["sfdisk", "-q", out], input=script.encode(), check=True)
at = mib
with open(out, "r+b") as f:
    for name, size, src in parts:
        if src:
            f.seek(at * 512)
            f.write(open(src, "rb").read())
        at += size * mib
shutil.rmtree(d)
print(out, os.path.getsize(out) // 512, "sectors")
