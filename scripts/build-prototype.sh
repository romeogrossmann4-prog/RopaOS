#!/usr/bin/env bash
# RopaOS Stage 2 prototype build (runs inside local WSL2 Linux as root).
#
# Steps:
#   1. verify the Linux kernel source tarball (SHA-256)
#   2. build ropa-init (static C PID 1)
#   3. assemble the initramfs with BusyBox (static)
#   4. configure and build the RopaOS prototype kernel (built-in initramfs)
#   5. create a UEFI ESP image with the kernel as /EFI/BOOT/BOOTX64.EFI
#   6. create the bootable UEFI ISO (El Torito EFI) + SHA-256
#
# All outputs stay in <project>/build. No network access except the pinned
# kernel.org download when build/dl/linux-6.18.68.tar.xz is missing.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
KERNEL_VERSION="6.18.68"
KERNEL_URL="https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-${KERNEL_VERSION}.tar.xz"
KERNEL_SHA256="9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b"

BUILD="$ROOT/build"
DL="$BUILD/dl"
# Heavy kernel source/build cache lives on the WSL ext4 filesystem for speed.
# Deliverables and logs are copied into the project folder ($ROOT/build).
CACHE="${ROPAOS_BUILD_CACHE:-/root/.cache/ropos-build}"
KSRC="$CACHE/linux-${KERNEL_VERSION}"
KOUT="$CACHE/out"
STAGE="$BUILD/initramfs"
INITRAMFS_CPIO="$BUILD/initramfs.cpio"
ISO_ROOT="$BUILD/iso-root"
ESP_IMG="$BUILD/esp.img"
OUT="$BUILD/out"
TARBALL="$DL/linux-${KERNEL_VERSION}.tar.xz"
NPROC="$(nproc)"

log()  { printf '\n==> %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

need() {
    command -v "$1" >/dev/null 2>&1 || fail "required tool not found: $1"
}

for tool in gcc make flex bison bc cpio xz tar curl install find sha256sum xorriso mkfs.vfat mmd mcopy; do
    need "$tool"
done

BUSYBOX_BIN="$(command -v busybox || true)"
[ -n "$BUSYBOX_BIN" ] || fail "busybox not found (install busybox-static)"
[ "$(id -u)" = "0" ] || fail "run this build as root (WSL: wsl -d Ubuntu -u root) so initramfs files are owned by root"

mkdir -p "$DL" "$OUT" "$BUILD/kernel" "$CACHE"

log "Step 1/6: verify Linux kernel source (${KERNEL_VERSION})"
if [ ! -f "$TARBALL" ]; then
    curl -fL --retry 3 -o "$TARBALL.part" "$KERNEL_URL" || fail "kernel download failed"
    mv "$TARBALL.part" "$TARBALL"
fi
ACTUAL_SHA256="$(sha256sum "$TARBALL" | cut -d' ' -f1)"
if [ "$ACTUAL_SHA256" != "$KERNEL_SHA256" ]; then
    fail "kernel tarball SHA-256 mismatch: got $ACTUAL_SHA256"
fi
echo "    SHA-256 OK: $ACTUAL_SHA256"

CACHE_TARBALL="$CACHE/linux-${KERNEL_VERSION}.tar.xz"
if [ ! -f "$KSRC/Makefile" ]; then
    echo "    Extracting kernel source to build cache $CACHE"
    # Remove a partial tree from an interrupted earlier extraction.
    rm -rf "$KSRC"
    [ -f "$CACHE_TARBALL" ] || cp "$TARBALL" "$CACHE_TARBALL"
    tar -C "$CACHE" -xf "$CACHE_TARBALL"
fi

log "Step 2/6: build ropa-init (static C)"
INIT_OUT="$BUILD/ropa-init"
gcc -std=c11 -Os -static -Wall -Wextra -Werror \
    -o "$INIT_OUT" "$ROOT/init/ropa-init.c"
ls -lh "$INIT_OUT"

log "Step 3/6: assemble initramfs (ropa-init + BusyBox ${BUSYBOX_BIN})"
rm -rf "$STAGE" "$INITRAMFS_CPIO"
mkdir -p "$STAGE"/{dev,proc,sys,tmp,run,mnt,root,etc,bin,sbin,usr/bin,usr/sbin,dev/pts,dev/shm}

install -m 0755 "$INIT_OUT" "$STAGE/init"
install -m 0755 "$BUSYBOX_BIN" "$STAGE/bin/busybox"
for applet in sh ash ls cat echo printf uname dmesg mount umount df free ps kill sleep hostname poweroff reboot mkdir rmdir cp mv rm ln grep head; do
    ln -sf busybox "$STAGE/bin/$applet"
done
ln -sf bin/busybox "$STAGE/sbin/init"

cat > "$STAGE/etc/ropos-release" <<EOF
NAME="RopaOS"
VERSION="0.1.0-dev"
BUILD="prototype"
CODENAME="First Boot"
ID=ropos
EOF
cat > "$STAGE/etc/hostname" <<EOF
ropos
EOF
cat > "$STAGE/etc/motd" <<EOF
RopaOS 0.1.0-dev prototype
GAMING WITHOUT LIMITS.
EOF

# Deterministic archive: root entry "." first, then all paths in C-locale order.
# Both the file list and cpio must run inside $STAGE.
(
    cd "$STAGE"
    {
        printf '.\n'
        find . -mindepth 1 -printf '%P\n' | LC_ALL=C sort
    } | cpio -o -H newc --owner=0:0 --quiet > "$INITRAMFS_CPIO"
)
ls -lh "$INITRAMFS_CPIO"

log "Step 4/6: configure and build the RopaOS prototype kernel"
mkdir -p "$KOUT"
if [ ! -f "$KOUT/.config.ropo-base" ]; then
    make -C "$KSRC" O="$KOUT" ARCH=x86_64 tinyconfig >/dev/null
    cp "$KOUT/.config" "$KOUT/.config.ropo-base"
fi
# Start from a clean copy of the tinyconfig base each time so the result is deterministic.
cp "$KOUT/.config.ropo-base" "$KOUT/.config"
# merge_config.sh creates its temporary files in the current directory,
# so run it inside $KOUT (local ext4 cache) instead of the caller's directory.
(
    cd "$KOUT"
    "$KSRC/scripts/kconfig/merge_config.sh" -m .config "$ROOT/kernel/configs/ropos_proto.config" >/dev/null
)
"$KSRC/scripts/config" --file "$KOUT/.config" --set-str INITRAMFS_SOURCE "$INITRAMFS_CPIO"
make -C "$KSRC" O="$KOUT" ARCH=x86_64 olddefconfig >/dev/null

# Verify that the critical options survived dependency resolution.
missing=0
for sym in CONFIG_64BIT CONFIG_SMP CONFIG_PRINTK CONFIG_PCI CONFIG_ACPI CONFIG_EFI CONFIG_EFI_STUB \
           CONFIG_RELOCATABLE CONFIG_CMDLINE_BOOL CONFIG_CMDLINE_OVERRIDE CONFIG_TTY \
           CONFIG_SERIAL_8250_CONSOLE CONFIG_BINFMT_ELF CONFIG_BINFMT_SCRIPT CONFIG_BLK_DEV_INITRD \
           CONFIG_PROC_FS CONFIG_SYSFS CONFIG_TMPFS CONFIG_DEVTMPFS CONFIG_FUTEX CONFIG_MULTIUSER; do
    if ! grep -q "^${sym}=y" "$KOUT/.config"; then
        echo "    ERROR: required kernel option missing: $sym"
        missing=1
    fi
done
grep -q '^CONFIG_INITRAMFS_SOURCE="' "$KOUT/.config" || {
    echo "    ERROR: CONFIG_INITRAMFS_SOURCE missing"
    missing=1
}
[ "$missing" = "0" ] || fail "kernel configuration incomplete"

KERNEL_LOG="$BUILD/kernel/build.log"
echo "    Building bzImage with -j$NPROC (log: build/kernel/build.log)"
if ! make -C "$KSRC" O="$KOUT" ARCH=x86_64 -j"$NPROC" bzImage > "$KERNEL_LOG" 2>&1; then
    tail -n 40 "$KERNEL_LOG"
    fail "kernel build failed (see build/kernel/build.log)"
fi
BZIMAGE_CACHE="$KOUT/arch/x86_64/boot/bzImage"
[ -f "$BZIMAGE_CACHE" ] || fail "bzImage not found at $BZIMAGE_CACHE"
BZIMAGE="$BUILD/bzImage"
cp "$BZIMAGE_CACHE" "$BZIMAGE"
ls -lh "$BZIMAGE"

log "Step 5/6: create UEFI ESP image (kernel EFI stub as BOOTX64.EFI)"
rm -f "$ESP_IMG"
# 24 MB FAT16 ESP:
#  - EDK2/OVMF rejects FAT32 images below the FAT32 cluster minimum (~33 MB)
#  - El Torito stores the boot image size in 16-bit 512-byte sectors (max 32 MB),
#    so a 64 MB image overflows the field to 0 and no longer boots.
# A 24 MB FAT16 image stays below both limits and OVMF reads it correctly.
dd if=/dev/zero of="$ESP_IMG" bs=1M count=24 status=none
mkfs.vfat -F 16 -n ROPAESP "$ESP_IMG" >/dev/null
mmd -i "$ESP_IMG" ::/EFI ::/EFI/BOOT
mcopy -i "$ESP_IMG" "$BZIMAGE" ::/EFI/BOOT/BOOTX64.EFI

log "Step 6/6: create bootable UEFI ISO"
rm -rf "$ISO_ROOT"
mkdir -p "$ISO_ROOT/EFI"
cp "$ESP_IMG" "$ISO_ROOT/EFI/efiboot.img"
cat > "$ISO_ROOT/ROPAOS.txt" <<EOF
RopaOS 0.1.0-dev prototype
GAMING WITHOUT LIMITS.
Kernel: Linux ${KERNEL_VERSION} (RopaOS prototype config)
Boot: UEFI (El Torito ESP, Linux EFI stub)
EOF

ISO_OUT="$OUT/RopaOS.iso"
rm -f "$ISO_OUT"
xorriso -as mkisofs \
    -R -J -V "ROPAOS_010" \
    -eltorito-platform efi \
    -eltorito-boot EFI/efiboot.img \
    -no-emul-boot \
    -isohybrid-gpt-basdat \
    -o "$ISO_OUT" "$ISO_ROOT" > "$BUILD/iso.log" 2>&1 || {
        tail -n 20 "$BUILD/iso.log"
        fail "ISO creation failed (see build/iso.log)"
    }

log "Writing checksum and build manifest"
(
    cd "$OUT"
    sha256sum "$(basename "$ISO_OUT")" > "$(basename "$ISO_OUT").sha256"
)
{
    echo "RopaOS prototype build manifest"
    echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "version=0.1.0-dev"
    echo "artifact=RopaOS.iso"
    echo "iso_sha256=$(cut -d' ' -f1 "$ISO_OUT.sha256")"
    echo "kernel_version=${KERNEL_VERSION}"
    echo "kernel_sha256=${KERNEL_SHA256}"
    echo "kernel_image_sha256=$(sha256sum "$BZIMAGE" | cut -d' ' -f1)"
    echo "ropa_init_sha256=$(sha256sum "$INIT_OUT" | cut -d' ' -f1)"
    echo "busybox_version=$("$BUSYBOX_BIN" 2>&1 | head -1)"
    echo "busybox_sha256=$(sha256sum "$BUSYBOX_BIN" | cut -d' ' -f1)"
    echo "gcc=$(gcc --version | head -1)"
    echo "ld=$(ld --version | head -1)"
    echo "make=$(make --version | head -1)"
    echo "xorriso=$(xorriso -version 2>&1 | head -1)"
    echo "host_uname=$(uname -srm)"
    echo "nproc=${NPROC}"
} > "$OUT/BUILD-MANIFEST.txt"

log "Build complete"
ls -lh "$ISO_OUT" "$ISO_OUT.sha256" "$OUT/BUILD-MANIFEST.txt"
echo
echo "Next: ./scripts/test-boot.sh   (automated QEMU UEFI boot test)"
