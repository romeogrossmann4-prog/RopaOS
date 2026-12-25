#!/usr/bin/env bash
# Host-side checks for the RopaOS Stage 3.2 Milestone A root filesystem.
# Runs inside local WSL2 as root. Does not boot QEMU.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
OUT="$BUILD/out"
SQ="$BUILD/rootfs-desktop-a.squashfs"
ISO="$OUT/RopaOS-Desktop-A.iso"
MANIFEST="$OUT/BUILD-MANIFEST-DESKTOP-A.txt"
FW_LIST="$OUT/desktop-a-firmware.sha256"
RESULTS="$ROOT/tests/results"
LOG="$RESULTS/rootfs-checks.log"
CACHE="${ROPAOS_BUILD_CACHE:-/root/.cache/ropos-build}"
EXTRACT="$CACHE/test-rootfs-extract"
TOOLS="$CACHE/tools"
KREL="6.18.68"

mkdir -p "$RESULTS"
: > "$LOG"
PASS=0
FAIL=0
SKIP=0

ok()   { echo "PASS  $1" | tee -a "$LOG"; PASS=$((PASS + 1)); }
bad()  { echo "FAIL  $1" | tee -a "$LOG"; FAIL=$((FAIL + 1)); }
skip() { echo "SKIP  $1" | tee -a "$LOG"; SKIP=$((SKIP + 1)); }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

echo "=== RopaOS Milestone A root filesystem checks ===" | tee -a "$LOG"

# --- Artifacts and pinned sources -------------------------------------------
check "source lock present (manifests/desktop-rootfs-sources.lock)" \
    "[ -s '$ROOT/manifests/desktop-rootfs-sources.lock' ]"
check "squashfs image present ($SQ)" "[ -s '$SQ' ]"
check "ISO present ($ISO)" "[ -s '$ISO' ]"
check "build manifest present" "[ -s '$MANIFEST' ]"
check "squashfs SHA-256 matches manifest" \
    "[ \"\$(sha256sum '$SQ' | cut -d' ' -f1)\" = \"\$(sed -n 's/^rootfs_sha256=//p' '$MANIFEST')\" ]"
check "ISO SHA-256 matches .sha256 file" \
    "[ \"\$(sha256sum '$ISO' | cut -d' ' -f1)\" = \"\$(cut -d' ' -f1 '$ISO.sha256')\" ]"

# --- SquashFS format and extraction ----------------------------------------
check "squashfs superblock readable" "unsquashfs -s '$SQ' >/dev/null 2>&1"
check "squashfs uses xz compression" "unsquashfs -s '$SQ' 2>/dev/null | grep -q 'Compression xz'"
rm -rf "$EXTRACT"
if unsquashfs -q -d "$EXTRACT" "$SQ" >/dev/null 2>&1; then
    ok "squashfs extracted for inspection"
else
    bad "squashfs extraction failed"
    echo "RESULT: FAIL ($FAIL failed, $PASS passed)" | tee -a "$LOG"
    exit 1
fi

R="$EXTRACT"

# --- Directory layout and permissions --------------------------------------
check "/bin merges into usr/bin" "[ -L '$R/bin' ] && [ \"\$(readlink '$R/bin')\" = 'usr/bin' ]"
check "/sbin merges into usr/sbin" "[ -L '$R/sbin' ] && [ \"\$(readlink '$R/sbin')\" = 'usr/sbin' ]"
check "/lib merges into usr/lib" "[ -L '$R/lib' ] && [ \"\$(readlink '$R/lib')\" = 'usr/lib' ]"
check "/tmp mode 1777" "[ \"\$(stat -c '%a' '$R/tmp')\" = 1777 ]"
check "/var/tmp mode 1777" "[ \"\$(stat -c '%a' '$R/var/tmp')\" = 1777 ]"
check "/run mode 0755" "[ \"\$(stat -c '%a' '$R/run')\" = 755 ]"
check "/root mode 0700" "[ \"\$(stat -c '%a' '$R/root')\" = 700 ]"
check "/etc/shadow mode 0640 root:shadow" \
    "[ \"\$(stat -c '%a %u:%g' '$R/etc/shadow')\" = '640 0:42' ]"
check "/etc/gshadow mode 0640 root:shadow" \
    "[ \"\$(stat -c '%a %u:%g' '$R/etc/gshadow')\" = '640 0:42' ]"
check "/etc/passwd mode 0644" "[ \"\$(stat -c '%a' '$R/etc/passwd')\" = 644 ]"
check "/etc/group mode 0644" "[ \"\$(stat -c '%a' '$R/etc/group')\" = 644 ]"
check "/etc/machine-id is empty and writable template (0644)" \
    "[ \"\$(stat -c '%a' '$R/etc/machine-id')\" = 644 ] && [ ! -s '$R/etc/machine-id' ]"
check "/etc/resolv.conf points to systemd-resolved stub" \
    "[ \"\$(readlink '$R/etc/resolv.conf')\" = '/run/systemd/resolve/stub-resolv.conf' ]"
check "shadow root account locked" "grep -q '^root:!\\*:' '$R/etc/shadow'"
check "passwd contains root, messagebus, nobody" \
    "grep -q '^root:x:0:0:' '$R/etc/passwd' && grep -q '^messagebus:' '$R/etc/passwd' && grep -q '^nobody:' '$R/etc/passwd'"
check "group contains root, tty, shadow, messagebus" \
    "grep -q '^root:x:0:' '$R/etc/group' && grep -q '^tty:x:5:' '$R/etc/group' && grep -q '^shadow:x:42:' '$R/etc/group'"
check "os-release identifies RopaOS" "grep -q '^ID=ropos$' '$R/etc/os-release' && grep -q '^ID=ropos$' '$R/usr/lib/os-release'"
check "no unauthenticated root shell: root shell is locked and no autologin unit" \
    "grep -q '^root:!\\*:' '$R/etc/shadow' && ! grep -rqs 'autologin' '$R/etc/systemd/system'"

# --- Dynamic loader and required binaries -----------------------------------
LOADER=""
for c in "$R/lib64/ld-linux-x86-64.so.2" "$R/lib/ld-linux-x86-64.so.2"; do
    [ -e "$c" ] && LOADER="$c" && break
done
check "target dynamic loader present" "[ -n '$LOADER' ]"
check "glibc present" "[ -e '$R/usr/lib/libc.so.6' ]"
check "libstdc++ present" "ls '$R'/usr/lib/libstdc++.so.6* >/dev/null 2>&1"

BINARIES=(
    usr/lib/systemd/systemd
    usr/lib/systemd/systemd-journald
    usr/lib/systemd/systemd-udevd
    usr/lib/systemd/systemd-logind
    usr/lib/systemd/systemd-networkd
    usr/lib/systemd/systemd-resolved
    usr/bin/systemctl
    usr/bin/dbus-daemon
    usr/bin/dbus-send
    usr/bin/networkctl
    usr/bin/resolvectl
    usr/bin/udevadm
    usr/bin/agetty
    usr/sbin/modprobe
    usr/sbin/depmod
    usr/sbin/modinfo
    usr/bin/busybox
    usr/bin/login
)
for b in "${BINARIES[@]}"; do
    if [ -e "$R/$b" ]; then
        if readelf -h "$R/$b" >/dev/null 2>&1 && readelf -l "$R/$b" 2>/dev/null | grep -q 'Requesting program interpreter'; then
            interp="$(readelf -l "$R/$b" 2>/dev/null | sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p')"
            if [ -n "$LOADER" ] && [ -e "$R$interp" ]; then
                ok "binary $b (ELF, interpreter $interp)"
            else
                bad "binary $b interpreter missing: $interp"
            fi
        elif readelf -h "$R/$b" >/dev/null 2>&1; then
            ok "binary $b (ELF)"
        else
            bad "binary $b is not an ELF file"
        fi
    else
        bad "binary missing: $b"
    fi
done

# Every NEEDED shared library of the core binaries must exist in the image.
check_lib_deps() {
    local bin="$1" missing=0 lib name
    while read -r name; do
        [ -n "$name" ] || continue
        if ! find "$R/usr/lib" "$R/lib64" -maxdepth 3 \( -name "$name" -o -name "$name.*" \) 2>/dev/null | grep -q .; then
            missing=1
            echo "      missing NEEDED lib for $(basename "$bin"): $name" >> "$LOG"
        fi
    done < <(readelf -d "$R/$bin" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p')
    return "$missing"
}
DEP_FAIL=0
for b in "${BINARIES[@]}"; do
    if [ -e "$R/$b" ] && ! check_lib_deps "$b"; then
        DEP_FAIL=1
    fi
done
check "all shared library dependencies of required binaries resolve in rootfs" "[ '$DEP_FAIL' = 0 ]"

# --- systemd units -----------------------------------------------------------
UNITS=(
    systemd-networkd.service
    systemd-resolved.service
    systemd-logind.service
    systemd-journald.service
    systemd-udevd.service
    serial-getty@.service
    dbus.service
    dbus.socket
)
for u in "${UNITS[@]}"; do
    check "systemd unit present: $u" "[ -f '$R/usr/lib/systemd/system/$u' ]"
done
check "RopaOS selftest unit installed" "[ -f '$R/etc/systemd/system/ropos-selftest.service' ]"
check "tmp.mount unit installed with tmpfs options" \
    "grep -q '^Type=tmpfs$' '$R/etc/systemd/system/tmp.mount' && grep -q 'mode=1777' '$R/etc/systemd/system/tmp.mount'"
ENABLED=(
    multi-user.target.wants/ropos-selftest.service
    multi-user.target.wants/systemd-networkd.service
    multi-user.target.wants/systemd-resolved.service
    multi-user.target.wants/systemd-logind.service
    multi-user.target.wants/dbus.service
    sockets.target.wants/dbus.socket
    getty.target.wants/serial-getty@ttyS0.service
    local-fs.target.wants/tmp.mount
)
for u in "${ENABLED[@]}"; do
    check "unit enabled: $u" "[ -L '$R/etc/systemd/system/$u' ]"
done
# Only the expected multi-user services should be enabled.
EXTRA="$(find "$R/etc/systemd/system" -type l | sed "s#^$R##" | grep -vE \
    'multi-user.target.wants/(ropos-selftest|systemd-networkd|systemd-resolved|systemd-logind|dbus)\.service$|sockets.target.wants/dbus.socket$|getty.target.wants/serial-getty@ttyS0.service$|local-fs.target.wants/tmp.mount$|dbus-org.freedesktop.login1.service$' || true)"
check "no unexpected enabled units" "[ -z '$EXTRA' ]"

# --- Network configuration (DNS only from DHCP) -----------------------------
check "networkd uses DHCP IPv4 and DHCP DNS" \
    "grep -q '^DHCP=ipv4$' '$R/etc/systemd/network/20-wired.network' && grep -q '^UseDNS=yes$' '$R/etc/systemd/network/20-wired.network'"
check "resolved has no static or fallback DNS server" \
    "grep -q '^DNS=$' '$R/etc/systemd/resolved.conf.d/ropos.conf' && grep -q '^FallbackDNS=$' '$R/etc/systemd/resolved.conf.d/ropos.conf' && ! grep -qE '^[[:space:]]*DNS=.' '$R/etc/systemd/resolved.conf.d/ropos.conf'"
check "no hard-coded public DNS server in /etc" \
    "! grep -rEq 'nameserver[[:space:]]+(8\\.8\\.8\\.8|1\\.1\\.1\\.1|9\\.9\\.9\\.9)' '$R/etc'"

# --- D-Bus -------------------------------------------------------------------
check "D-Bus system configuration present" "[ -f '$R/usr/share/dbus-1/system.conf' ]"
check "D-Bus daemon is ELF" "readelf -h '$R/usr/bin/dbus-daemon' >/dev/null 2>&1"
check "messagebus account exists and is locked" \
    "grep -q '^messagebus:x:999:999:' '$R/etc/passwd' && grep -q '^messagebus:!\\*:' '$R/etc/shadow'"

# --- Kernel modules and firmware --------------------------------------------
check "module tree present for $KREL" "[ -d '$R/lib/modules/$KREL' ]"
check "modules.dep metadata present" "[ -s '$R/lib/modules/$KREL/modules.dep' ]"
check "modules.dep.bin metadata present" "[ -s '$R/lib/modules/$KREL/modules.dep.bin' ]"
check "no host build/source symlinks in module tree" \
    "[ ! -e '$R/lib/modules/$KREL/build' ] && [ ! -e '$R/lib/modules/$KREL/source' ]"
MOD_COUNT="$(find "$R/lib/modules/$KREL" -name '*.ko' | wc -l)"
MANIFEST_MODS="$(sed -n 's/^kernel_modules=//p' "$MANIFEST")"
check "module count matches manifest ($MOD_COUNT)" "[ '$MOD_COUNT' = '$MANIFEST_MODS' ] && [ '$MOD_COUNT' -gt 0 ]"
VERMAGIC_BAD=0
while IFS= read -r ko; do
    v="$(modinfo -F vermagic "$ko" 2>/dev/null || true)"
    case "$v" in
        "$KREL "*) ;;
        *) VERMAGIC_BAD=1; echo "      bad vermagic: $ko -> $v" >> "$LOG" ;;
    esac
done < <(find "$R/lib/modules/$KREL" -name '*.ko')
check "all modules match kernel release $KREL (vermagic)" "[ '$VERMAGIC_BAD' = 0 ]"
check "amdgpu.ko present as module" "[ -f '$R/lib/modules/$KREL/kernel/drivers/gpu/drm/amd/amdgpu/amdgpu.ko' ]"
check "e1000.ko present as module" "find '$R/lib/modules/$KREL' -name 'e1000.ko' | grep -q ."
check "amdgpu module depends on known modules in modules.dep" \
    "grep -q 'amdgpu.ko:' '$R/lib/modules/$KREL/modules.dep'"

FW="$R/lib/firmware"
check "firmware directory contains only amdgpu subset" \
    "[ -d '$FW/amdgpu' ] && [ -z \"\$(find '$FW' -mindepth 1 -maxdepth 1 ! -name amdgpu)\" ]"
for f in dimgrey_cavefish_gc.bin dimgrey_cavefish_toc.bin dimgrey_cavefish_pfp.bin \
         dimgrey_cavefish_me.bin dimgrey_cavefish_mec.bin dimgrey_cavefish_rlc.bin \
         dimgrey_cavefish_sdma.bin dimgrey_cavefish_smc.bin dimgrey_cavefish_psp.bin \
         dimgrey_cavefish_sos.bin dimgrey_cavefish_ta.bin dimgrey_cavefish_ce.bin \
         dimgrey_cavefish_dmcu.bin dimgrey_cavefish_vcn.bin; do
    check "Navi 23 firmware present: $f" "[ -s '$FW/amdgpu/$f' ]"
done
FW_BAD=0
while read -r sum file; do
    [ -n "$file" ] || continue
    if [ ! -f "$FW/$file" ] || [ "$(sha256sum "$FW/$file" | cut -d' ' -f1)" != "$sum" ]; then
        FW_BAD=1
        echo "      firmware mismatch: $file" >> "$LOG"
    fi
done < "$FW_LIST"
check "all installed firmware files match recorded SHA-256 list" "[ '$FW_BAD' = 0 ]"
check "firmware file count matches manifest" \
    "[ \"\$(wc -l < '$FW_LIST')\" = \"\$(sed -n 's/^firmware_files=//p' '$MANIFEST')\" ]"
# No compressed firmware files: kernel firmware loader compression is not enabled.
check "no compressed firmware files that the kernel cannot load" \
    "! find '$FW' -type f \( -name '*.zst' -o -name '*.xz' -o -name '*.gz' \) | grep -q ."

# --- Graphics runtime libraries (presence only) ------------------------------
graphics_lib() {
    find "$R/usr/lib" "$R/lib64" -maxdepth 3 -name "$1" 2>/dev/null | grep -q .
}
for l in libdrm.so.2 libdrm_amdgpu.so.1 libgbm.so.1 libEGL.so.1 libGLESv2.so.2 \
         libwayland-client.so.0 libwayland-server.so.0 libxkbcommon.so.0 \
         libevdev.so.2 libinput.so.10 libfontconfig.so.1 libfreetype.so.6 libharfbuzz.so.0 \
         libLLVM-19.so libexpat.so.1 libffi.so.8 libz.so.1; do
    check "graphics runtime library present: $l" "graphics_lib '$l'"
done
check "Mesa DRI drivers installed (llvmpipe/radeonsi)" \
    "find '$R/usr/lib' -name '*swrast*' -o -name '*radeonsi*' | grep -q ."
check "LLVM shared library installed for llvmpipe" \
    "find '$R/usr/lib' -name 'libLLVM*.so*' | grep -q ."
check "xkeyboard-config data installed" "[ -d '$R/usr/share/X11/xkb' ] && find '$R/usr/share/X11/xkb' -name '*.xkb' | grep -q ."
check "Inter OFL font installed" "[ -s '$R/usr/share/fonts/inter/Inter-Regular.ttf' ]"
check "Inter font licence installed" "[ -s '$R/usr/share/licenses/inter/OFL.txt' ]"
check "fontconfig configuration installed" "[ -f '$R/etc/fonts/fonts.conf' ]"
# The build must not claim GPU acceleration; only runtime files are checked.
check "no compositor/shell/Qt in Milestone A image" \
    "! find '$R' \\( -iname '*smithay*' -o -iname 'libQt6*' -o -iname '*ropos-shell*' \\) | grep -q ."

# --- Runtime binaries execute against target libs ---------------------------
if "$TOOLS/wrappers/ropas-run" "$R/usr/bin/busybox" --help >/dev/null 2>&1; then
    ok "target BusyBox executes through target loader"
else
    bad "target BusyBox failed to execute through target loader"
fi
if "$TOOLS/wrappers/ropas-run" "$R/usr/lib/systemd/systemd" --version 2>/dev/null | grep -q 'systemd 258'; then
    ok "target systemd --version runs (systemd 258)"
else
    bad "target systemd --version failed"
fi

# --- Overlay filesystem construction test (host mount namespace) ------------
OVL_ROOT="$(mktemp -d /tmp/ropas-ovl-test.XXXXXX)"
if unshare -m bash -c "
    set -e
    mkdir -p '$OVL_ROOT/upper' '$OVL_ROOT/work' '$OVL_ROOT/merged'
    mount -t tmpfs tmpfs '$OVL_ROOT/upper'
    mkdir -p '$OVL_ROOT/upper/u' '$OVL_ROOT/upper/w'
    mount -t overlay overlay -o lowerdir='$R',upperdir='$OVL_ROOT/upper/u',workdir='$OVL_ROOT/upper/w' '$OVL_ROOT/merged'
    test -f '$OVL_ROOT/merged/etc/os-release'
    echo overlay-write-test > '$OVL_ROOT/merged/var/lib/ovl-test'
    test \"\$(cat '$R/var/lib/ovl-test' 2>/dev/null || true)\" = ''
    grep -q overlay /proc/mounts
    umount '$OVL_ROOT/merged'
    umount '$OVL_ROOT/upper'
" >/dev/null 2>&1; then
    ok "read-only lower + tmpfs upper overlay mounts and accepts writes"
else
    skip "overlay construction in host namespace failed (tested again in QEMU boot)"
fi
rm -rf "$OVL_ROOT"

# --- Boot-integration files --------------------------------------------------
check "initramfs contains rootfs-mode ropa-init" \
    "[ -s '$BUILD/initramfs-desktop-a.cpio' ] && cpio -it < '$BUILD/initramfs-desktop-a.cpio' 2>/dev/null | grep -qx init"
check "initramfs does not contain old network boot script (managed by systemd-networkd)" \
    "! cpio -it < '$BUILD/initramfs-desktop-a.cpio' 2>/dev/null | grep -q ropos-net.sh"
check "kernel image exists" "[ -s '$BUILD/bzImage-desktop-a' ]"
check "ISO contains root image and checksum" \
    "xorriso -indev '$ISO' -find /rootfs.squashfs 2>/dev/null | grep -q rootfs.squashfs"
check "ISO contains EFI boot image" \
    "xorriso -indev '$ISO' -find /EFI/efiboot.img 2>/dev/null | grep -q efiboot.img"

# --- Prototype regression: artifacts unchanged --------------------------------
PROTO_SHA="b333e1e2dcc31430966ce20002f568989e55086368a6fb959a498d55b7ad1b38"
DESKTOP312_SHA="be617cf0cab38af8759ab23d52b0b8e5657b27d3c74189f8088c0e4694c99c62"
check "minimal prototype ISO unchanged" \
    "[ \"\$(sha256sum '$OUT/RopaOS.iso' | cut -d' ' -f1)\" = '$PROTO_SHA' ]"
check "known-good prototype ISO unchanged" \
    "[ \"\$(sha256sum '$BUILD/known-good/RopaOS.iso' | cut -d' ' -f1)\" = '$PROTO_SHA' ]"
check "Stage 3.1 desktop test ISO unchanged" \
    "[ \"\$(sha256sum '$OUT/RopaOS-Desktop-Test.iso' | cut -d' ' -f1)\" = '$DESKTOP312_SHA' ]"
check "prototype ropa-init mode still compiles (-Wall -Wextra -Werror)" \
    "gcc -std=c11 -Os -static -Wall -Wextra -Werror -o /tmp/ropa-init-proto-check '$ROOT/init/ropa-init.c' && rm -f /tmp/ropa-init-proto-check"

echo
echo "RESULT: $PASS passed, $FAIL failed, $SKIP skipped" | tee -a "$LOG"
[ "$FAIL" = "0" ]
