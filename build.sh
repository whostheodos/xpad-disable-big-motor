#!/usr/bin/env bash
set -euo pipefail

# Build and install a patched xpad driver that disables the big (strong)
# rumble motor. Fixes QIXIONG/ShanWan controllers whose big-motor wire is
# damaged: running both motors together crashes the controller and can
# kill the entire USB controller.

KVER="${1:-$(uname -r)}"
KMAJ="${KVER%%-*}"
SRC="linux-${KMAJ}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> Kernel: $KVER (source tree: $SRC)"

# 1. kernel-devel must be installed for the build tree
BUILD="/lib/modules/${KVER}/build"
if [ ! -f "$BUILD/.config" ]; then
    echo "ERROR: kernel-devel not installed. Run:"
    echo "  sudo dnf install -y kernel-devel-${KVER}"
    exit 1
fi

cd "$WORK"

# 2. Get the kernel source for this exact version (Fedora SRPM from Koji)
SRPM="kernel-${KMAJ}-${KVER#*-}.src.rpm"
KOJI_URL="https://kojipkgs.fedoraproject.org/packages/kernel/${KMAJ}/${KVER#*-}/src/${SRPM}"
echo "==> Downloading $SRPM ..."
curl -sL --max-time 300 -o kernel.src.rpm "$KOJI_URL"
echo "==> Extracting xpad.c ..."
rpm2cpio kernel.src.rpm | cpio -idm --quiet
tar -xf "${SRC}.tar.xz" "${SRC}/drivers/input/joystick/xpad.c"

# 3. Apply the patch
PATCHDIR="$(cd "$(dirname "$0")" && pwd)"
echo "==> Applying patch ..."
if ! patch -p1 --batch -s -d "$SRC" < "$PATCHDIR/xpad-disable-big-motor.patch"; then
    echo "==> Context mismatch for this kernel, injecting directly ..."
    XFILE="$SRC/drivers/input/joystick/xpad.c"
    grep -q "strong = effect->u.rumble.strong_magnitude;" "$XFILE" \
        || { echo "ERROR: cannot locate rumble code in $XFILE"; exit 1; }
    awk '{
        print;
        if ($0 ~ /weak = effect->u.rumble.weak_magnitude;/) {
            print "\t/* Patch: big (strong) motor wire is damaged - force it off to";
            print "\t * prevent the controller crashing when both motors run together. */";
            print "\tstrong = 0;";
        }
    }' "$XFILE" > "$XFILE.tmp" && mv "$XFILE.tmp" "$XFILE"
    echo "==> Injected directly"
fi

# 4. Build the module
echo "==> Building xpad.ko ..."
mkdir mod
cp "$SRC/drivers/input/joystick/xpad.c" mod/
echo "obj-m += xpad.o" > mod/Kbuild
make -C "$BUILD" M="$WORK/mod" modules >/dev/null

# 5. Install (needs root)
echo "==> Installing (sudo) ..."
sudo cp "$BUILD/../kernel/drivers/input/joystick/xpad.ko.gz" \
        "$BUILD/../kernel/drivers/input/joystick/xpad.ko.gz.bak" 2>/dev/null || true
sudo gzip -c mod/xpad.ko > "$BUILD/../kernel/drivers/input/joystick/xpad.ko.gz"
sudo rm -f "$BUILD/../kernel/drivers/input/joystick/xpad.ko.xz"
sudo depmod -a
sudo rmmod xpad 2>/dev/null || true
sudo modprobe xpad

echo "==> Done. Unplug and replug the controller (Xbox mode)."
echo "    Revert with: sudo mv ${BUILD}/../kernel/drivers/input/joystick/xpad.ko.gz.bak ${BUILD}/../kernel/drivers/input/joystick/xpad.ko.gz && sudo depmod -a && sudo rmmod xpad && sudo modprobe xpad"