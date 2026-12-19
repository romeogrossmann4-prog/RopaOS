#!/usr/bin/env bash
# Automated QEMU/OVMF boot test for the RopaOS prototype ISO (runs inside WSL2 as root).
# Boots RopaOS.iso, waits for the console shell, runs commands, powers off,
# saves the serial log and verifies markers. Exit 0 only if all markers exist.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
ISO="$BUILD/out/RopaOS.iso"
RESULTS="$ROOT/tests/results"
LOG="$RESULTS/prototype-qemu-boot.log"
EXIT_FILE="$BUILD/out/qemu.exit"
FIFO="$BUILD/out/qemu-stdin.fifo"
TIMEOUT_SECS="${ROPAS_TEST_TIMEOUT:-180}"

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
    OVMF_VARS="$BUILD/out/OVMF_VARS.fd"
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

rm -f "$FIFO" "$LOG" "$EXIT_FILE"
mkfifo "$FIFO"

(
    timeout "$TIMEOUT_SECS" qemu-system-x86_64 \
        -machine q35 \
        -m 1024 \
        -smp 2 \
        "${ACCEL[@]}" \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        "${VARS_ARG[@]}" \
        -cdrom "$ISO" \
        -boot d \
        -nographic \
        -no-reboot \
        -net none \
        < "$FIFO" > "$LOG" 2>&1
    echo $? > "$EXIT_FILE"
) &
QSUB=$!
exec 3>"$FIFO"

# Wait until the init prints the shell-ready marker (or QEMU stops).
READY=0
for _ in $(seq 1 $((TIMEOUT_SECS * 2))); do
    if grep -q "ROPAOS_SHELL_READY" "$LOG" 2>/dev/null; then
        READY=1
        break
    fi
    if [ -f "$EXIT_FILE" ]; then
        break
    fi
    if ! kill -0 "$QSUB" 2>/dev/null; then
        break
    fi
    sleep 0.5
done

if [ "$READY" = "1" ]; then
    sleep 1
    printf 'echo ROPAOS_SHELL_OK\n' >&3
    printf 'uname -r\n' >&3
    printf 'cat /etc/ropos-release\n' >&3
    printf 'ls /\n' >&3
    sleep 2
    printf 'poweroff -f\n' >&3
    sleep 2
    printf 'kill -USR2 1\n' >&3
else
    echo "WARNING: shell-ready marker not seen; see $LOG"
fi

# Close our write end so QEMU sees EOF if it is still running.
exec 3>&-

# Wait for the QEMU wrapper to finish, bounded.
for _ in $(seq 1 40); do
    [ -f "$EXIT_FILE" ] && break
    sleep 0.5
done
if [ ! -f "$EXIT_FILE" ]; then
    echo "QEMU did not exit in time; stopping it."
    kill "$QSUB" 2>/dev/null || true
    pkill -f "qemu-system-x86_64.*$(basename "$ISO")" 2>/dev/null || true
fi
wait "$QSUB" 2>/dev/null || true
rm -f "$FIFO"

echo "QEMU exit code: $(cat "$EXIT_FILE" 2>/dev/null || echo unknown)"
echo "Serial log: $LOG ($(wc -l < "$LOG" 2>/dev/null || echo 0) lines)"

check() {
    if grep -q "$1" "$LOG"; then
        echo "PASS  $2"
        return 0
    fi
    echo "FAIL  $2 (marker: $1)"
    return 1
}

FAILED=0
check "RopaOS 0.1.0-dev" "RopaOS banner printed" || FAILED=1
check "Linux version 6.18.68" "Linux 6.18.68 kernel booted" || FAILED=1
check "ROPAOS_BOOT_OK" "ropa-init self-checks passed" || FAILED=1
check "ROPAOS_SHELL_READY" "console shell started" || FAILED=1
check "ROPAOS_SHELL_OK" "command executed in shell" || FAILED=1
check "ID=ropos" "RopaOS release file readable" || FAILED=1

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
