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
RESULTS="$ROOT/tests/results"
LOG="$RESULTS/prototype-qemu-boot.log"
LOG_TMP="/tmp/ropas-qemu-boot.log"
TIMEOUT_SECS="${ROPAS_TEST_TIMEOUT:-120}"

mkdir -p "$RESULTS"
[ -f "$ISO" ] || { echo "ERROR: $ISO not found. Run scripts/build-prototype.sh first." >&2; exit 1; }

OVMF_CODE=""
for candidate in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd; do
    [ -f "$candidate" ] && { OVMF_CODE="$candidate"; break; }
done
[ -n "$OVMF_CODE" ] || { echo "ERROR: OVMF firmware not found (install package ovmf)." >&2; exit 1; }

VARS_ARG=()
if [ "$OVMF_CODE" != "/usr/share/ovmf/OVMF.fd" ]; then
    OVMF_VARS_SRC="${OVMF_CODE/OVMF_CODE/OVMF_VARS}"
    # Keep the pflash variable store on WSL-local storage: OVMF does not boot
    # correctly when the variable image is on the Windows-mounted folder.
    OVMF_VARS="/tmp/ropas-ovmf-vars.fd"
    cp "$OVMF_VARS_SRC" "$OVMF_VARS"
    VARS_ARG=(-drive "if=pflash,format=raw,file=$OVMF_VARS")
fi

if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=(-accel kvm -cpu host)
    ACCEL_NAME="kvm"
else
    ACCEL=(-accel tcg -cpu max)
    ACCEL_NAME="tcg (no KVM, slower)"
fi
echo "Booting $ISO in QEMU/OVMF with acceleration: $ACCEL_NAME"

rm -f "$LOG" "$LOG_TMP" "$BUILD/out/qemu.exit"
QEMU_RC=0
timeout "$TIMEOUT_SECS" qemu-system-x86_64 \
    -machine q35 \
    -m 1024 \
    -smp 2 \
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
    < /dev/null > "$BUILD/out/qemu-stdout.log" 2>&1 || QEMU_RC=$?
echo "$QEMU_RC" > "$BUILD/out/qemu.exit"
cp "$LOG_TMP" "$LOG" 2>/dev/null || : > "$LOG"
rm -f "$LOG_TMP"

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
check "Linux version 6.18.68" "Linux 6.18.68 kernel booted under UEFI" || FAILED=1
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
    cp "$ISO" "$BUILD/known-good/RopaOS.iso"
    cp "$LOG" "$RESULTS/prototype-qemu-boot-passing.log"
    exit 0
else
    echo
    echo "RESULT: PROTOTYPE BOOT TEST FAILED"
    exit 1
fi
