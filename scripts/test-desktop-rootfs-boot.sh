#!/usr/bin/env bash
# Automated QEMU/OVMF boot test for the RopaOS Stage 3.2 Milestone A live ISO.
# Boots the SquashFS root with tmpfs overlay into systemd, waits for the
# in-image self-test markers, powers off through the ACPI power button
# (systemd-logind), and checks the serial log.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
ISO="$BUILD/out/RopaOS-Desktop-A.iso"
RESULTS="$ROOT/tests/results"
LOG="$RESULTS/desktop-rootfs-qemu.log"
LOG_TMP="/tmp/ropas-rootfs-qemu.log"
QEMU_OUT="$BUILD/out/qemu-rootfs-stdout.log"
TIMEOUT_SECS="${ROPAOS_TEST_TIMEOUT:-180}"
ATTEMPTS="${ROPAOS_TEST_ATTEMPTS:-3}"
MEM="${ROPAOS_QEMU_MEM:-2048}"
SMP="${ROPAOS_QEMU_SMP:-2}"
DISK="$BUILD/desktop-rootfs-test-disk.img"
MON_SOCK="/tmp/ropas-rootfs-monitor.sock"

. "$SCRIPT_DIR/qemu-env.sh"

mkdir -p "$RESULTS"
[ -f "$ISO" ] || { echo "ERROR: $ISO not found. Run scripts/build-rootfs.sh first." >&2; exit 1; }

ropas_qemu_ovmf_setup || exit 1
ropas_qemu_accel
for tool in qemu-system-x86_64 qemu-img python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: required tool not found: $tool" >&2; exit 1; }
done

if [ ! -f "$DISK" ]; then
    qemu-img create -f raw "$DISK" 64M >/dev/null
fi
DISK_SHA_BEFORE="$(sha256sum "$DISK" | cut -d' ' -f1)"

send_powerdown() {
    python3 - "$MON_SOCK" <<'PY' || true
import socket, sys, time
sock_path = sys.argv[1]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(5)
s.connect(sock_path)
time.sleep(0.3)
try:
    s.recv(4096)
except Exception:
    pass
s.sendall(b"system_powerdown\n")
time.sleep(0.5)
s.close()
PY
}

rm -f "$LOG"
attempt=1
QEMU_RC=0
while :; do
    ATTEMPT_LOG="$BUILD/out/qemu-rootfs-attempt-$attempt.log"
    ATTEMPT_STDOUT="$BUILD/out/qemu-rootfs-stdout-attempt-$attempt.log"
    rm -f "$LOG_TMP" "$MON_SOCK" "$ATTEMPT_STDOUT"
    : > "$LOG_TMP"
    qemu-system-x86_64 \
        -machine q35 \
        -m "$MEM" \
        -smp "$SMP" \
        "${ACCEL[@]}" \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        "${VARS_ARG[@]}" \
        -cdrom "$ISO" \
        -boot d \
        -device virtio-gpu-pci \
        -device qemu-xhci,id=xhci \
        -device usb-kbd,bus=xhci.0 \
        -device usb-mouse,bus=xhci.0 \
        -drive "file=$DISK,format=raw,if=none,id=nvm0" \
        -device nvme,drive=nvm0,serial=ropas-nvme0 \
        -netdev user,id=net0 \
        -device virtio-net-pci,netdev=net0 \
        -netdev user,id=net1 \
        -device e1000,netdev=net1 \
        -display none \
        -monitor "unix:$MON_SOCK,server=on,wait=off" \
        -serial "file:$LOG_TMP" \
        -no-reboot \
        < /dev/null > "$ATTEMPT_STDOUT" 2>&1 &
    QPID=$!

    elapsed=0
    powered=0
    while kill -0 "$QPID" 2>/dev/null; do
        if [ "$powered" = "0" ] && grep -aq "ROPAOS_SELFTEST_DONE" "$LOG_TMP" 2>/dev/null; then
            send_powerdown
            powered=1
            powered_at="$elapsed"
        fi
        if [ "$powered" = "1" ] && [ $((elapsed - powered_at)) -ge 45 ]; then
            echo "Guest did not power off within 45 s after power button; stopping QEMU."
            kill "$QPID" 2>/dev/null || true
            break
        fi
        if [ "$elapsed" -ge "$TIMEOUT_SECS" ]; then
            kill "$QPID" 2>/dev/null || true
            break
        fi
        sleep 1
        elapsed=$((elapsed + 1))
    done
    QEMU_RC=0
    wait "$QPID" || QEMU_RC=$?
    cp "$LOG_TMP" "$ATTEMPT_LOG" 2>/dev/null || true
    cp "$LOG_TMP" "$LOG" 2>/dev/null || : > "$LOG"
    QEMU_OUT="$ATTEMPT_STDOUT"
    rm -f "$MON_SOCK"

    # Retry only when the firmware never reached the kernel and timed out.
    if [ "$QEMU_RC" = "124" ] && ! grep -aq "Linux version" "$LOG" && [ "$attempt" -lt "$ATTEMPTS" ]; then
        echo "OVMF did not reach the kernel (firmware startup stall). Retry $((attempt + 1))/$ATTEMPTS..."
        attempt=$((attempt + 1))
        continue
    fi
    if ! grep -aq "Linux version" "$LOG" && [ "$elapsed" -ge "$TIMEOUT_SECS" ] && [ "$attempt" -lt "$ATTEMPTS" ]; then
        echo "No kernel boot within timeout. Retry $((attempt + 1))/$ATTEMPTS..."
        attempt=$((attempt + 1))
        continue
    fi
    break
done

echo "QEMU exit code: $QEMU_RC"
echo "Serial log: $LOG ($(wc -l < "$LOG" 2>/dev/null || echo 0) lines, $elapsed s)"

echo
echo "=== Marker checks ==="
check() {
    if grep -aq "$1" "$LOG"; then echo "PASS  $2"; return 0; fi
    echo "FAIL  $2 (marker: $1)"; return 1
}
FAILED=0
check "Linux version 6.18.68" "Linux 6.18.68 kernel booted" || FAILED=1
check "ROPAOS_INIT_START mode=rootfs" "rootfs-mode initramfs started" || FAILED=1
check "ROPAOS_ROOT_IMAGE_OK medium=/dev/sr0" "root image found on ISO medium" || FAILED=1
check "ROPAOS_ROOT_LOWER_OK" "SquashFS lower layer mounted read-only" || FAILED=1
check "ROPAOS_ROOT_OVERLAY_OK" "tmpfs overlay root mounted" || FAILED=1
check "ROPAOS_ROOT_VALIDATE_OK" "new root validated (systemd + os-release)" || FAILED=1
check "ROPAOS_ROOT_MOVE_OK mounts=/dev,/proc,/sys" "mounts moved into new root" || FAILED=1
check "ROPAOS_ROOT_HANDOFF systemd=/usr/lib/systemd/systemd" "handoff executed systemd" || FAILED=1
check "ROPAOS_ROOT_PID1_OK pid1=systemd" "systemd is PID 1" || FAILED=1
check "ROPAOS_ROOT_PID1_UID0_OK" "PID 1 runs as UID 0" || FAILED=1
check "ROPAOS_ROOT_MOUNT_OK fstype=overlay" "root is an overlay filesystem" || FAILED=1
check "ROPAOS_ROOT_LOWER_OK lowerdir=present" "overlay lowerdir present" || FAILED=1
check "ROPAOS_ROOT_OVERLAY_WRITE_OK path=/var/lib" "overlay upper accepts writes" || FAILED=1
check "ROPAOS_ROOT_OS_RELEASE_OK id=ropos" "RopaOS os-release readable" || FAILED=1
check "ROPAOS_PERM_OK path=/tmp mode=1777" "/tmp mode 1777" || FAILED=1
check "ROPAOS_PERM_OK path=/dev/shm mode=1777" "/dev/shm mode 1777" || FAILED=1
check "ROPAOS_PERM_OK path=/run mode=755" "/run mode 755" || FAILED=1
check "ROPAOS_PERM_OK path=/root mode=700" "/root mode 700" || FAILED=1
check "ROPAOS_PERM_OK path=/etc/shadow mode=640" "/etc/shadow mode 640" || FAILED=1
check "ROPAOS_TMPFS_OK path=/tmp" "/tmp is tmpfs" || FAILED=1
check "ROPAOS_TMPFS_OK path=/dev/shm" "/dev/shm is tmpfs" || FAILED=1
check "ROPAOS_TMPFS_OK path=/run" "/run is tmpfs" || FAILED=1
check "ROPAOS_MACHINE_ID_OK" "machine-id generated in overlay" || FAILED=1
check "ROPAOS_ROOT_LOCKED_OK account=root" "root account locked" || FAILED=1
check "ROPAOS_ACCOUNT_FILES_OK" "passwd, group, shadow readable" || FAILED=1
check "ROPAOS_NONROOT_TMP_OK uid=65534" "unprivileged account can write /tmp and /dev/shm" || FAILED=1
check "ROPAOS_PID1_REAP_OK zombies=0" "PID 1 reaps orphaned children (no zombies)" || FAILED=1
check "ROPAOS_SYSTEMD_RUNNING_OK" "systemd system mode running" || FAILED=1
check "ROPAOS_LOGIND_OK scope=system bus=org.freedesktop.login1" "logind active on system bus" || FAILED=1
check "ROPAOS_SERVICE_OK unit=systemd-journald.service" "journald active" || FAILED=1
check "ROPAOS_SERVICE_OK unit=systemd-udevd.service" "udevd active" || FAILED=1
check "ROPAOS_SERVICE_OK unit=dbus.service" "D-Bus system bus active" || FAILED=1
check "ROPAOS_SERVICE_OK unit=systemd-networkd.service" "networkd active" || FAILED=1
check "ROPAOS_SERVICE_OK unit=systemd-resolved.service" "resolved active" || FAILED=1
check "ROPAOS_DBUS_OK bus=system" "D-Bus query works" || FAILED=1
check "ROPAOS_MODULES_DIR_OK release=6.18.68" "module tree for running kernel" || FAILED=1
check "ROPAOS_MODULE_VERMAGIC_OK module=amdgpu" "amdgpu module vermagic matches kernel" || FAILED=1
check "ROPAOS_MODULE_LOAD_OK module=uhid" "modprobe loads a module from rootfs" || FAILED=1
check "ROPAOS_FIRMWARE_OK family=amdgpu target=navi23" "Navi 23 firmware present" || FAILED=1
check "ROPAOS_UDEV_SETTLE_OK" "udev coldplug settled" || FAILED=1
check "ROPAOS_UDEV_MODALIAS_OK driver=e1000" "udev autoloaded e1000 module from rootfs" || FAILED=1
check "ROPAOS_DEV_DRM_OK node=/dev/dri/card0" "DRM device node created" || FAILED=1
check "ROPAOS_DEV_INPUT_OK" "input device nodes exist" || FAILED=1
check "ROPAOS_GRAPHICS_LIBS_OK libraries=13" "graphics runtime libraries present (presence only)" || FAILED=1
check "ROPAOS_FONTS_OK family=Inter" "Inter font files present" || FAILED=1
check "ROPAOS_NET_DHCP_OK" "DHCP lease obtained by systemd-networkd" || FAILED=1
check "ROPAOS_NET_RENEW_OK" "systemd-networkd renewed the DHCP lease" || FAILED=1
check "ROPAOS_NET_UPSTREAM_DNS_OK server=10.0.2.3" "DNS server came from DHCP option 6" || FAILED=1
check "ROPAOS_NET_DNS_OK name=example.com" "DNS resolution works via systemd-resolved" || FAILED=1
check "ROPAOS_NET_GATEWAY_OK gateway=10.0.2.2" "gateway reachable by ping" || FAILED=1
check "ROPAOS_NET_CONNECT_OK url=http://example.com/" "outbound HTTP connectivity works" || FAILED=1
check "ROPAOS_NET_RESULT=OK" "network self-test result OK" || FAILED=1
check "ROPAOS_SELFTEST_DONE result=OK" "in-image self-test passed" || FAILED=1
check "ropos login:" "serial getty shows login prompt (no autologin)" || FAILED=1
check "reboot: Power down" "clean ACPI power-off through logind" || FAILED=1

# Negative markers must not appear.
for badmark in "ROPAOS_ROOT_FAIL" "ROPAOS_INIT_MOUNT_FAIL" "ROPAOS_SELFTEST_DONE result=FAIL" "Kernel panic"; do
    if grep -aq "$badmark" "$LOG"; then
        echo "FAIL  forbidden marker present: $badmark"
        FAILED=1
    else
        echo "PASS  forbidden marker absent: $badmark"
    fi
done

if [ "$QEMU_RC" = "0" ]; then
    echo "PASS  QEMU exit code 0"
else
    echo "FAIL  QEMU exit code $QEMU_RC"
    FAILED=1
fi

DISK_SHA_AFTER="$(sha256sum "$DISK" | cut -d' ' -f1)"
if [ "$DISK_SHA_BEFORE" = "$DISK_SHA_AFTER" ]; then
    echo "PASS  attached disk image unchanged by live boot"
else
    echo "FAIL  attached disk image changed during live boot"
    FAILED=1
fi

echo
echo "=== Boot evidence (selected serial lines) ==="
grep -aE "ROPAOS_INIT_|ROPAOS_ROOT_|ROPAOS_SELFTEST_|ROPAOS_NET_" "$LOG" | head -n 60 || true
echo "-- DRM --"
grep -aiE "virtio.?gpu|simpledrm|\[drm\]" "$LOG" | head -n 6 || true
echo "-- service failures --"
grep -aE "Failed to start|dependency failed|emergency" "$LOG" | head -n 10 || true

if [ "$FAILED" = "0" ]; then
    echo
    echo "RESULT: DESKTOP ROOTFS BOOT TEST PASSED"
    exit 0
else
    if [ -s "$QEMU_OUT" ]; then echo; echo "QEMU output:"; tail -n 20 "$QEMU_OUT"; fi
    echo
    echo "RESULT: DESKTOP ROOTFS BOOT TEST FAILED"
    exit 1
fi
