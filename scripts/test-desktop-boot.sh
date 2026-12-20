#!/usr/bin/env bash
# Automated QEMU/OVMF boot test for the RopaOS desktop kernel ISO.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
ISO="$BUILD/out/RopaOS-Desktop-Test.iso"
RESULTS="$ROOT/tests/results"
LOG="$RESULTS/desktop-kernel-qemu.log"
LOG_TMP="/tmp/ropas-desktop-qemu.log"
QEMU_OUT="$BUILD/out/qemu-desktop-stdout.log"
TIMEOUT_SECS="${ROPAOS_TEST_TIMEOUT:-180}"
ATTEMPTS="${ROPAOS_TEST_ATTEMPTS:-3}"
MEM="${ROPAOS_QEMU_MEM:-1024}"
SMP="${ROPAOS_QEMU_SMP:-2}"
DISK="$BUILD/desktop-test-disk.img"

. "$SCRIPT_DIR/qemu-env.sh"

mkdir -p "$RESULTS"
[ -f "$ISO" ] || { echo "ERROR: $ISO not found. Run scripts/build-desktop-test.sh first." >&2; exit 1; }

ropas_qemu_ovmf_setup || exit 1
ropas_qemu_accel
for tool in qemu-system-x86_64 qemu-img timeout; do
    command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: required tool not found: $tool" >&2; exit 1; }
done

if [ ! -f "$DISK" ]; then
    qemu-img create -f raw "$DISK" 64M >/dev/null
fi

ATTEMPT_TIMEOUT="$TIMEOUT_SECS"
if [ "$ACCEL_NAME" = "kvm" ] && [ "$ATTEMPT_TIMEOUT" -gt 45 ]; then
    ATTEMPT_TIMEOUT=45
fi

rm -f "$LOG"
attempt=1
while :; do
    ATTEMPT_LOG="$BUILD/out/qemu-desktop-attempt-$attempt.log"
    ATTEMPT_STDOUT="$BUILD/out/qemu-desktop-stdout-attempt-$attempt.log"
    rm -f "$LOG_TMP" "$ATTEMPT_STDOUT"
    QEMU_RC=0
    timeout "$ATTEMPT_TIMEOUT" qemu-system-x86_64 \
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
        -display none \
        -serial "file:$LOG_TMP" \
        -monitor none \
        -no-reboot \
        < /dev/null > "$ATTEMPT_STDOUT" 2>&1 || QEMU_RC=$?
    cp "$LOG_TMP" "$ATTEMPT_LOG" 2>/dev/null || true
    cp "$LOG_TMP" "$LOG" 2>/dev/null || : > "$LOG"
    rm -f "$LOG_TMP"
    QEMU_OUT="$ATTEMPT_STDOUT"
    if [ "$QEMU_RC" = "124" ] && ! grep -aq "Linux version" "$LOG" && [ "$attempt" -lt "$ATTEMPTS" ]; then
        echo "OVMF did not reach the kernel (firmware startup stall). Retry $((attempt + 1))/$ATTEMPTS..."
        attempt=$((attempt + 1))
        continue
    fi
    break
done
echo "$QEMU_RC" > "$BUILD/out/qemu-desktop.exit"
echo "QEMU exit code: $QEMU_RC"
echo "Serial log: $LOG ($(wc -l < "$LOG" 2>/dev/null || echo 0) lines)"

echo
echo "=== Marker checks ==="
check() {
    if grep -aq "$1" "$LOG"; then echo "PASS  $2"; return 0; fi
    echo "FAIL  $2 (marker: $1)"; return 1
}
# Kernel messages can interleave inside a user-space line on the serial console.
# Accept either part of the banner line so the boot marker check is stable.
check_any() {
    local desc="$1" m
    shift
    for m in "$@"; do
        if grep -aq "$m" "$LOG"; then echo "PASS  $desc"; return 0; fi
    done
    echo "FAIL  $desc (markers: $*)"; return 1
}
FAILED=0
check_any "RopaOS banner" "RopaOS 0.1.0-d" "GAMING WITHOUT LIMITS" || FAILED=1
check "Linux version 6.18.68" "Linux 6.18.68 kernel booted" || FAILED=1
check "ROPAOS_BOOT_OK" "ropa-init self-checks" || FAILED=1
check "ROPAOS_SHELL_TEST_OK" "shell smoke test" || FAILED=1
check "ID=ropos" "release file readable" || FAILED=1
check "ROPAOS_SHELL_READY" "console shell started" || FAILED=1
check "reboot: Power down" "clean power-off" || FAILED=1
if [ "$QEMU_RC" = "0" ]; then echo "PASS  QEMU exit code 0"; else echo "FAIL  QEMU exit code $QEMU_RC"; FAILED=1; fi

echo
echo "=== Desktop subsystem checks (kernel log) ==="
echo "-- DRM / framebuffer --"
grep -aiE "virtio.?gpu|drm.*initialized|simpledrm|fb0|frame buffer|Console:" "$LOG" | head -10 || echo "(no DRM/fb marker found)"
echo "-- input --"
grep -aiE "input:|usb.*keyboard|usb.*mouse|hid-generic|hid:" "$LOG" | head -10 || echo "(no input marker found)"
echo "-- storage --"
grep -aiE "nvme|virtio_blk|vd[a-z]|sd[a-z]" "$LOG" | head -10 || echo "(no storage marker found)"
echo "-- network --"
grep -aiE "1af4:1000|virtio_net|eth0|ens[0-9]|enp[0-9]" "$LOG" | head -10 || echo "(no network marker found)"
echo "-- pci --"
grep -aiE "PCI:|pci [0-9a-f]" "$LOG" | head -5 || echo "(no PCI marker found)"

echo
echo "=== Network layer checks (serial markers) ==="
check "ROPAOS_NET_DRIVER_BOUND" "driver bound to network interface" || FAILED=1
check "ROPAOS_NET_IFACE_OK" "network interface created" || FAILED=1
check "ROPAOS_NET_DHCP_OK" "DHCP lease obtained" || FAILED=1
check "ROPAOS_NET_ROUTE_OK" "default route installed" || FAILED=1
check "ROPAOS_NET_DNS_OK" "DNS resolution works" || FAILED=1
check "ROPAOS_NET_GATEWAY_OK" "gateway reachable by ping" || FAILED=1
check "ROPAOS_NET_CONNECT_OK" "outbound HTTP connectivity works" || FAILED=1
grep -a "ROPAOS_NET_" "$LOG" | head -20 || echo "(no network markers found)"

if [ "$FAILED" = "0" ]; then
    echo; echo "RESULT: DESKTOP KERNEL BOOT TEST PASSED (basic)"; exit 0
else
    if [ -s "$QEMU_OUT" ]; then echo; echo "QEMU output:"; tail -n 20 "$QEMU_OUT"; fi
    echo; echo "RESULT: DESKTOP KERNEL BOOT TEST FAILED"; exit 1
fi