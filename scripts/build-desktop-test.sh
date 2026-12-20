#!/usr/bin/env bash
# RopaOS Stage 3.1 desktop kernel test build (runs inside local WSL2 Linux as root).
#
# Builds a separate desktop kernel from kernel/configs/ropos_desktop.config and
# produces build/out/RopaOS-Desktop-Test.iso. The minimal prototype ISO
# (build/out/RopaOS.iso) is never touched.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
KERNEL_VERSION="6.18.68"
KERNEL_URL="https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-${KERNEL_VERSION}.tar.xz"
KERNEL_SHA256="9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b"

BUILD="$ROOT/build"
DL="$BUILD/dl"
CACHE="${ROPAOS_BUILD_CACHE:-/root/.cache/ropos-build}"
KSRC="$CACHE/linux-${KERNEL_VERSION}"
KOUT="$CACHE/out-desktop"
STAGE="$BUILD/initramfs-desktop"
INITRAMFS_CPIO="$BUILD/initramfs-desktop.cpio"
ISO_ROOT="$BUILD/iso-root-desktop"
ESP_IMG="$BUILD/esp-desktop.img"
OUT="$BUILD/out"
TARBALL="$DL/linux-${KERNEL_VERSION}.tar.xz"
NPROC="$(nproc)"

log()  { printf '\n==> %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || fail "required tool not found: $1"; }

for tool in gcc make flex bison bc cpio xz tar curl install find sha256sum xorriso mkfs.vfat mmd mcopy; do
    need "$tool"
done
BUSYBOX_BIN="$(command -v busybox || true)"
[ -n "$BUSYBOX_BIN" ] || fail "busybox not found (install busybox-static)"
[ "$(id -u)" = "0" ] || fail "run this build as root"

mkdir -p "$DL" "$OUT" "$BUILD/kernel" "$CACHE"

log "Step 1/7: verify Linux kernel source (${KERNEL_VERSION})"
if [ ! -f "$TARBALL" ]; then
    curl -fL --retry 3 -o "$TARBALL.part" "$KERNEL_URL" || fail "kernel download failed"
    mv "$TARBALL.part" "$TARBALL"
fi
ACTUAL_SHA256="$(sha256sum "$TARBALL" | cut -d' ' -f1)"
[ "$ACTUAL_SHA256" = "$KERNEL_SHA256" ] || fail "kernel tarball SHA-256 mismatch: got $ACTUAL_SHA256"
echo "    SHA-256 OK: $ACTUAL_SHA256"

CACHE_TARBALL="$CACHE/linux-${KERNEL_VERSION}.tar.xz"
if [ ! -f "$KSRC/Makefile" ]; then
    echo "    Extracting kernel source to build cache $CACHE"
    rm -rf "$KSRC"
    [ -f "$CACHE_TARBALL" ] || cp "$TARBALL" "$CACHE_TARBALL"
    tar -C "$CACHE" -xf "$CACHE_TARBALL"
fi

log "Step 2/7: build ropa-init (static C)"
INIT_OUT="$BUILD/ropa-init-desktop"
gcc -std=c11 -Os -static -Wall -Wextra -Werror \
    -o "$INIT_OUT" "$ROOT/init/ropa-init.c"
ls -lh "$INIT_OUT"

log "Step 3/7: assemble initramfs"
rm -rf "$STAGE" "$INITRAMFS_CPIO"
mkdir -p "$STAGE"/{dev,proc,sys,tmp,run,mnt,root,etc,bin,sbin,usr/bin,usr/sbin,usr/share/udhcpc,dev/pts,dev/shm}
install -m 0755 "$INIT_OUT" "$STAGE/init"
install -m 0755 "$BUSYBOX_BIN" "$STAGE/bin/busybox"
# Network utilities come from the same pinned BusyBox binary: udhcpc is the
# DHCP client, ip/ifconfig/route apply and inspect configuration, and
# nslookup/ping/wget validate DNS and connectivity.
for applet in sh ash ls cat echo printf uname dmesg mount umount df free ps kill sleep hostname poweroff reboot mkdir rmdir cp mv rm ln grep head \
               udhcpc ip ifconfig route nslookup ping wget awk basename readlink cut sed tail tr; do
    ln -sf busybox "$STAGE/bin/$applet"
done
ln -sf bin/busybox "$STAGE/sbin/init"
install -m 0755 "$ROOT/init/ropos-net.sh" "$STAGE/usr/sbin/ropos-net.sh"
install -m 0755 "$ROOT/init/udhcpc.script" "$STAGE/usr/share/udhcpc/default.script"
cat > "$STAGE/etc/ropos-release" <<EOF
NAME="RopaOS"
VERSION="0.1.0-dev"
BUILD="desktop-test"
CODENAME="Stage 3.1"
ID=ropos
EOF
cat > "$STAGE/etc/hostname" <<EOF
ropos
EOF
(
    cd "$STAGE"
    {
        printf '.\n'
        find . -mindepth 1 -printf '%P\n' | LC_ALL=C sort
    } | cpio -o -H newc --owner=0:0 --quiet > "$INITRAMFS_CPIO"
)
ls -lh "$INITRAMFS_CPIO"

log "Step 4/7: configure desktop kernel (x86_64_defconfig + ropos_desktop.config)"
rm -rf "$KOUT"; mkdir -p "$KOUT"
make -C "$KSRC" O="$KOUT" ARCH=x86_64 x86_64_defconfig >/dev/null
(
    cd "$KOUT"
    "$KSRC/scripts/kconfig/merge_config.sh" -m .config "$ROOT/kernel/configs/ropos_desktop.config" >/dev/null
)
"$KSRC/scripts/config" --file "$KOUT/.config" --set-str INITRAMFS_SOURCE "$INITRAMFS_CPIO"
make -C "$KSRC" O="$KOUT" ARCH=x86_64 olddefconfig >/dev/null

missing=0
for sym in CONFIG_64BIT CONFIG_SMP CONFIG_PCI CONFIG_ACPI CONFIG_EFI CONFIG_EFI_STUB \
           CONFIG_NET CONFIG_UNIX CONFIG_INET CONFIG_IPV6 CONFIG_DRM CONFIG_DRM_SIMPLEDRM \
           CONFIG_DRM_VIRTIO_GPU CONFIG_FB CONFIG_FRAMEBUFFER_CONSOLE CONFIG_VT \
           CONFIG_USB CONFIG_USB_XHCI_HCD CONFIG_USB_HID CONFIG_INPUT_EVDEV \
           CONFIG_NVME_CORE CONFIG_BLK_DEV_NVME CONFIG_SATA_AHCI \
           CONFIG_BTRFS_FS CONFIG_OVERLAY_FS CONFIG_SQUASHFS CONFIG_TMPFS CONFIG_DEVTMPFS \
           CONFIG_SECURITY CONFIG_SECURITY_APPARMOR CONFIG_SECCOMP; do
    if ! grep -q "^${sym}=y" "$KOUT/.config"; then
        echo "    ERROR: required kernel option missing or not built-in: $sym"
        missing=1
    fi
done
for sym in CONFIG_DRM_AMDGPU CONFIG_DRM_RADEON CONFIG_DRM_I915 CONFIG_DRM_NOUVEAU \
           CONFIG_E1000 CONFIG_BT CONFIG_CFG80211 CONFIG_SND_HDA_INTEL CONFIG_FUSE_FS; do
    if ! grep -q "^${sym}=m" "$KOUT/.config"; then
        echo "    ERROR: required module option missing: $sym"
        missing=1
    fi
done
grep -q '^CONFIG_INITRAMFS_SOURCE="' "$KOUT/.config" || { echo "    ERROR: CONFIG_INITRAMFS_SOURCE missing"; missing=1; }
[ "$missing" = "0" ] || fail "kernel configuration incomplete"

log "Step 5/7: build kernel (bzImage + modules)"
KERNEL_LOG="$BUILD/kernel/desktop-build.log"
echo "    Building bzImage with -j$NPROC (log: build/kernel/desktop-build.log)"
if ! make -C "$KSRC" O="$KOUT" ARCH=x86_64 -j"$NPROC" bzImage > "$KERNEL_LOG" 2>&1; then
    tail -n 40 "$KERNEL_LOG"; fail "kernel build failed"
fi
if ! make -C "$KSRC" O="$KOUT" ARCH=x86_64 -j"$NPROC" modules >> "$KERNEL_LOG" 2>&1; then
    tail -n 40 "$KERNEL_LOG"; fail "module build failed"
fi
BZIMAGE_CACHE="$KOUT/arch/x86_64/boot/bzImage"
[ -f "$BZIMAGE_CACHE" ] || fail "bzImage not found"
BZIMAGE="$BUILD/bzImage-desktop"
cp "$BZIMAGE_CACHE" "$BZIMAGE"
ls -lh "$BZIMAGE"
echo "    amdgpu module:"; find "$KOUT" -name 'amdgpu.ko' | head -1

log "Step 6/7: create UEFI ESP image"
rm -f "$ESP_IMG"
dd if=/dev/zero of="$ESP_IMG" bs=1M count=24 status=none
mkfs.vfat -F 16 -n ROPADESK "$ESP_IMG" >/dev/null
mmd -i "$ESP_IMG" ::/EFI ::/EFI/BOOT
mcopy -i "$ESP_IMG" "$BZIMAGE" ::/EFI/BOOT/BOOTX64.EFI

log "Step 7/7: create desktop test ISO"
rm -rf "$ISO_ROOT"; mkdir -p "$ISO_ROOT/EFI"
cp "$ESP_IMG" "$ISO_ROOT/EFI/efiboot.img"
cat > "$ISO_ROOT/ROPAOS.txt" <<EOF
RopaOS Stage 3.1 desktop kernel test
Kernel: Linux ${KERNEL_VERSION} (RopaOS desktop config)
Boot: UEFI (El Torito ESP, Linux EFI stub)
EOF
ISO_OUT="$OUT/RopaOS-Desktop-Test.iso"
rm -f "$ISO_OUT"
xorriso -as mkisofs \
    -R -J -V "ROPADESK_010" \
    -eltorito-platform efi \
    -eltorito-boot EFI/efiboot.img \
    -no-emul-boot \
    -isohybrid-gpt-basdat \
    -o "$ISO_OUT" "$ISO_ROOT" > "$BUILD/iso-desktop.log" 2>&1 || {
        tail -n 20 "$BUILD/iso-desktop.log"; fail "ISO creation failed"
    }

(
    cd "$OUT"
    sha256sum "$(basename "$ISO_OUT")" > "$(basename "$ISO_OUT").sha256"
)
{
    echo "RopaOS desktop test build manifest"
    echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "version=0.1.0-dev"
    echo "artifact=RopaOS-Desktop-Test.iso"
    echo "iso_sha256=$(cut -d' ' -f1 "$ISO_OUT.sha256")"
    echo "kernel_version=${KERNEL_VERSION}"
    echo "kernel_image_sha256=$(sha256sum "$BZIMAGE" | cut -d' ' -f1)"
    echo "busybox_version=$("$BUSYBOX_BIN" 2>&1 | head -1)"
    echo "busybox_sha256=$(sha256sum "$BUSYBOX_BIN" | cut -d' ' -f1)"
    echo "dhcp_client=busybox-udhcpc"
    echo "config=kernel/configs/ropos_desktop.config"
    echo "gcc=$(gcc --version | head -1)"
    echo "host_uname=$(uname -srm)"
    echo "nproc=${NPROC}"
} > "$OUT/BUILD-MANIFEST-DESKTOP.txt"

log "Build complete"
ls -lh "$ISO_OUT" "$ISO_OUT.sha256" "$OUT/BUILD-MANIFEST-DESKTOP.txt"
echo "Kernel modules present:"; find "$KOUT" -name '*.ko' | wc -l