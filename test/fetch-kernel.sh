#!/bin/bash
# gets a fedora aarch64 kernel (an efi zboot image) for the qemu test, into
# test/cache/. whatever version the fedora 45 repos have is fine.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$here/test/cache"
podman run --rm --arch amd64 -v "$here/test/cache":/c:z -w /c quartz-uboot-build \
    dnf -q download --forcearch aarch64 kernel-core
cd "$here/test/cache"
bsdtar -xf kernel-core-*.rpm './lib/modules/*/vmlinuz'
find . -name vmlinuz
