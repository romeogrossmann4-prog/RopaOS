#!/usr/bin/env bash
# Shared QEMU/OVMF helpers for the RopaOS prototype scripts.
# Source this file; it does not run anything when executed directly.

# Sets OVMF_CODE and VARS_ARG. Returns non-zero with an error message on failure.
ropas_qemu_ovmf_setup() {
    local candidate vars_src

    OVMF_CODE=""
    for candidate in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd; do
        if [ -f "$candidate" ]; then
            OVMF_CODE="$candidate"
            break
        fi
    done
    [ -n "$OVMF_CODE" ] || { echo "ERROR: OVMF firmware not found (install package ovmf)." >&2; return 1; }

    VARS_ARG=()
    case "$OVMF_CODE" in
        */OVMF.fd)
            # Combined firmware image: no separate variable store.
            ;;
        *)
            vars_src="${OVMF_CODE/OVMF_CODE/OVMF_VARS}"
            [ -f "$vars_src" ] || { echo "ERROR: OVMF vars template not found: $vars_src" >&2; return 1; }
            # Keep the pflash variable store on WSL-local storage: OVMF does not
            # boot correctly when the variable image is on the Windows-mounted folder.
            cp "$vars_src" /tmp/ropas-ovmf-vars.fd
            VARS_ARG=(-drive "if=pflash,format=raw,file=/tmp/ropas-ovmf-vars.fd")
            ;;
    esac
}

# Sets ACCEL (array) and ACCEL_NAME for QEMU.
ropas_qemu_accel() {
    if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        ACCEL=(-accel kvm -cpu host)
        ACCEL_NAME="kvm"
    else
        ACCEL=(-accel tcg -cpu max)
        ACCEL_NAME="tcg (no KVM, slower)"
    fi
}
