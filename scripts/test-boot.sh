#!/usr/bin/env bash
# Automated QEMU/OVMF boot test for the RopaOS prototype ISO (runs inside WSL2 as root).
#
# Boots RopaOS.iso with UEFI firmware (OVMF) and a serial log file. ropa-init runs
# its self-checks and a shell smoke test during boot. Standard input is /dev/null,
# so the interactive shell gets EOF, exits, and ropa-init powers the machine off
# through ACPI. The script then verifies markers in the serial log.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
ISO="$BUILD/out/RopaOS.iso"
MANIFEST="$BUILD/out/BUILD-MANIFEST.txt"
RESULTS="$ROOT/tests/results"
LOG="$RESULTS/prototype-qemu-boot.log"
LOG_TMP="/tmp/ropas-qemu-boot.log"
QEMU_OUT="$BUILD/out/qemu-stdout.log"
TIMEOUT_SECS="${ROPAOS_TEST_TIMEOUT:-120}"
ATTEMPTS="${ROPAOS_TEST_ATTEMPTS:-3}"
MEM="${ROPAOS_QEMU_MEM:-1024}"
SMP="${ROPAOS_QEMU_SMP:-2}"

. "$SCRIPT_DIR/qemu-env.sh"

mkdir -p "$RESULTS"
[ -f "$ISO" ] || { echo "ERROR: $ISO not found. Run scripts/build-prototype.sh first." >&2; exit 1; }

# Read the expected kernel version from the build manifest instead of repeating it.
KERNEL_VERSION="$(sed -n 's/^kernel_version=//p' "$MANIFEST" 2>/dev/null | head -1 || true)"
[ -n "$KERNEL_VERSION" ] || { echo "ERROR: $MANIFEST missing or has no kernel_version. Run scripts/build-prototype.sh first." >&2; exit 1; }

ropas_qemu_ovmf_setup || exit 1
ropas_qemu_accel
for tool in qemu-system-x86_64 timeout; do
    command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: required tool not found: $tool" >&2; exit 1; }
done
echo "Booting $ISO in QEMU/OVMF with acceleration: $ACCEL_NAME"

# OVMF under WSL2/KVM sometimes stalls during firmware startup before the
# kernel starts (serial log stops after the terminal init sequences). This is
# a firmware/host flake, not a guest failure, so the test retries that case.
# Under KVM a healthy boot takes a few seconds; cap each attempt so a stalled
# firmware waits less than the full TCG timeout.
ATTEMPT_TIMEOUT="$TIMEOUT_SECS"
if [ "$ACCEL_NAME" = "kvm" ] && [ "$ATTEMPT_TIMEOUT" -gt 30 ]; then
    ATTEMPT_TIMEOUT=30
fi

rm -f "$LOG" "$BUILD/out/qemu.exit"
attempt=1
while :; do
    ATTEMPT_LOG="$BUILD/out/qemu-boot-attempt-$attempt.log"
    ATTEMPT_STDOUT="$BUILD/out/qemu-stdout-attempt-$attempt.log"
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
        -display none \
        -serial "file:$LOG_TMP" \
        -monitor none \
        -no-reboot \
        -net none \
        < /dev/null > "$ATTEMPT_STDOUT" 2>&1 || QEMU_RC=$?
    # Preserve the serial and QEMU output for this attempt before any retry.
    cp "$LOG_TMP" "$ATTEMPT_LOG" 2>/dev/null || true
    cp "$LOG_TMP" "$LOG" 2>/dev/null || : > "$LOG"
    rm -f "$LOG_TMP"
    QEMU_OUT="$ATTEMPT_STDOUT"
    # Retry only when the firmware never reached the kernel and timed out.
    if [ "$QEMU_RC" = "124" ] && ! grep -aq "Linux version" "$LOG" && [ "$attempt" -lt "$ATTEMPTS" ]; then
        echo "OVMF did not reach the kernel (firmware startup stall). Retry $((attempt + 1))/$ATTEMPTS..."
        attempt=$((attempt + 1))
        continue
    fi
    break
done
echo "$QEMU_RC" > "$BUILD/out/qemu.exit"

echo "QEMU exit code: $QEMU_RC"
echo "Serial log: $LOG ($(wc -l < "$LOG" 2>/dev/null || echo 0) lines)"

check() {
    if grep -aq "$1" "$LOG"; then
        echo "PASS  $2"
        return 0
    fi
    echo "FAIL  $2 (marker: $1)"
    return 1
}

FAILED=0
check "RopaOS 0.1.0-dev" "RopaOS banner printed" || FAILED=1
check "Linux version ${KERNEL_VERSION}" "Linux ${KERNEL_VERSION} kernel booted under UEFI" || FAILED=1
check "ROPAOS_BOOT_OK" "ropa-init self-checks passed" || FAILED=1
check "ROPAOS_SHELL_TEST_OK" "BusyBox shell executed a command" || FAILED=1
check "ID=ropos" "RopaOS release file readable from shell" || FAILED=1
check "ROPAOS_SHELL_READY" "interactive console shell started" || FAILED=1
check "reboot: Power down" "clean ACPI power-off" || FAILED=1
if [ "$QEMU_RC" = "0" ]; then
    echo "PASS  QEMU exited by itself (guest power-off)"
else
    echo "FAIL  QEMU exit code was $QEMU_RC (expected 0)"
    FAILED=1
fi

if [ "$FAILED" = "0" ]; then
    echo
    echo "RESULT: PROTOTYPE BOOT TEST PASSED"
    mkdir -p "$BUILD/known-good"
    # Never overwrite an identical known-good minimal ISO.
    if [ ! -f "$BUILD/known-good/RopaOS.iso" ] || ! cmp -s "$ISO" "$BUILD/known-good/RopaOS.iso"; then
        cp "$ISO" "$BUILD/known-good/RopaOS.iso"
    fi
    cp "$LOG" "$RESULTS/prototype-qemu-boot-passing.log"
    exit 0
else
    if [ -s "$QEMU_OUT" ]; then
        echo
        echo "QEMU output:"
        tail -n 20 "$QEMU_OUT"
    fi
    echo
    echo "RESULT: PROTOTYPE BOOT TEST FAILED"
    exit 1
fi
