#!/usr/bin/env bash
# Launch the RopaOS prototype ISO in QEMU with UEFI firmware (OVMF), serial console.
# Runs inside WSL2. For image tests only; never touches physical disks.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
ISO="$BUILD/out/RopaOS.iso"

. "$SCRIPT_DIR/qemu-env.sh"

[ -f "$ISO" ] || { echo "ERROR: $ISO not found. Run scripts/build-prototype.sh first." >&2; exit 1; }

ropas_qemu_ovmf_setup || exit 1
ropas_qemu_accel

MEM="${ROPAOS_QEMU_MEM:-1024}"
SMP="${ROPAOS_QEMU_SMP:-2}"

echo "Booting $ISO with OVMF ($OVMF_CODE), memory ${MEM}M, ${SMP} vCPU."
echo "Serial console: type 'poweroff -f' to stop, or Ctrl-A X to quit QEMU."

exec qemu-system-x86_64 \
    -machine q35 \
    -m "$MEM" \
    -smp "$SMP" \
    "${ACCEL[@]}" \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    "${VARS_ARG[@]}" \
    -cdrom "$ISO" \
    -boot d \
    -nographic \
    -no-reboot \
    -net none
