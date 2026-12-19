#!/usr/bin/env bash
# Launch the RopaOS prototype ISO in QEMU with UEFI firmware (OVMF), serial console.
# Runs inside WSL2. For image tests only; never touches physical disks.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
ISO="$BUILD/out/RopaOS.iso"

[ -f "$ISO" ] || { echo "ERROR: $ISO not found. Run scripts/build-prototype.sh first." >&2; exit 1; }

OVMF_CODE=""
for candidate in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd; do
    [ -f "$candidate" ] && { OVMF_CODE="$candidate"; break; }
done
[ -n "$OVMF_CODE" ] || { echo "ERROR: OVMF firmware not found (install package ovmf)." >&2; exit 1; }

OVMF_VARS_SRC="${OVMF_CODE/OVMF_CODE/OVMF_VARS}"
# Keep the pflash variable store on WSL-local storage: OVMF does not boot
# correctly when the variable image is on the Windows-mounted folder.
OVMF_VARS="/tmp/ropas-ovmf-vars.fd"
if [ "$OVMF_CODE" = "/usr/share/ovmf/OVMF.fd" ]; then
    VARS_ARG=()
else
    [ -f "$OVMF_VARS_SRC" ] || { echo "ERROR: OVMF vars template not found: $OVMF_VARS_SRC" >&2; exit 1; }
    cp "$OVMF_VARS_SRC" "$OVMF_VARS"
    VARS_ARG=(-drive "if=pflash,format=raw,file=$OVMF_VARS")
fi

if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=(-accel kvm -cpu host)
else
    ACCEL=(-accel tcg -cpu max)
fi

MEM="${ROPAS_QEMU_MEM:-1024}"
SMP="${ROPAS_QEMU_SMP:-2}"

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
