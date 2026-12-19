# RopaOS Stage 3 kernel configuration plan (draft)

This document is a planning note for the move from the Stage 2 tiny prototype kernel to the Stage 3 graphical foundation kernel. It is **not** an active configuration. The active prototype config remains `kernel/configs/ropos_proto.config`.

## 1. Validated Stage 2 effective configuration

Checked in `/root/.cache/ropos-build/out/.config` after `tinyconfig`, merge, and `olddefconfig`:

| Symbol | Value | Note |
|---|---|---|
| `CONFIG_SHMEM` | `y` | Required dependency of TMPFS. Added explicitly because tinyconfig disables it. |
| `CONFIG_TMPFS` | `y` | Used for `/run`, `/tmp`, `/dev/shm`. |
| `CONFIG_DEVTMPFS` | `y` | Early `/dev` population. |
| `CONFIG_DEVTMPFS_MOUNT` | `y` | Kernel mounts devtmpfs at boot. |
| `CONFIG_EFI` | `y` | UEFI runtime support. |
| `CONFIG_EFI_STUB` | `y` | Kernel boots as `BOOTX64.EFI`. |
| `CONFIG_BLK_DEV_INITRD` | `y` | Built-in initramfs. |
| `CONFIG_BINFMT_ELF` | `y` | ELF userland. |
| `CONFIG_PROC_FS` | `y` | `/proc`. |
| `CONFIG_SYSFS` | `y` | `/sys`. |
| `CONFIG_UNIX` | not set | Depends on `CONFIG_NET`; networking is intentionally disabled in Stage 2. Enable with networking in Stage 3/4. |
| `CONFIG_64BIT`, `CONFIG_SMP` | `y` | x86-64 SMP. |
| `CONFIG_PCI`, `CONFIG_ACPI` | `y` | Device discovery. |
| `CONFIG_TTY`, `CONFIG_SERIAL_8250_CONSOLE` | `y` | Console. |

Networking (`CONFIG_NET`, `CONFIG_INET`, `CONFIG_UNIX`, `CONFIG_E1000`, `CONFIG_VIRTIO_NET`, ...) stays disabled until Stage 3/4 because a partial networking stack failed to link in the tinyconfig base.

## 2. Stage 3 additions (planned)

These symbols are candidates for the next config fragment. Each must be tested in QEMU before it is marked supported.

### Graphics and display

- `CONFIG_DRM=y`
- `CONFIG_DRM_SIMPLEDRM=y` (or `CONFIG_SYSFB_SIMPLEFB` + `CONFIG_DRM_SIMPLEDRM`) for early framebuffer
- `CONFIG_FB=y`, `CONFIG_FRAMEBUFFER_CONSOLE=y` for text console on VGA/EFI
- `CONFIG_VT=y`, `CONFIG_VT_CONSOLE=y`
- `CONFIG_DRM_AMDGPU` and `CONFIG_DRM_RADEON` (first hardware target: RX 6600 / RDNA2)
- `CONFIG_DRM_I915` and `CONFIG_DRM_XE` (Intel)
- `CONFIG_DRM_NOUVEAU` (NVIDIA open driver)
- `CONFIG_BACKLIGHT_CLASS_DEVICE=y`

### Input

- `CONFIG_INPUT=y`
- `CONFIG_INPUT_EVDEV=y`
- `CONFIG_INPUT_KEYBOARD=y`
- `CONFIG_KEYBOARD_ATKBD=y`
- `CONFIG_INPUT_MOUSE=y`
- `CONFIG_MOUSE_PS2=y`
- `CONFIG_HID=y`, `CONFIG_HID_GENERIC=y`
- `CONFIG_USB_HID=y`

### USB

- `CONFIG_USB=y`
- `CONFIG_USB_XHCI_HCD=y`, `CONFIG_USB_EHCI_HCD=y`, `CONFIG_USB_OHCI_HCD=y`
- `CONFIG_USB_STORAGE=y`
- `CONFIG_USB_UAS=y`

### Storage and block

- `CONFIG_NVME_CORE=y`, `CONFIG_BLK_DEV_NVME=y` (already in prototype)
- `CONFIG_ATA=y`, `CONFIG_SATA_AHCI=y` (already in prototype)
- `CONFIG_BLK_DEV_SD=y` (already in prototype)
- `CONFIG_BTRFS_FS=y` for the planned root filesystem (Stage 4+)
- `CONFIG_SQUASHFS=y` for Live image root (Stage 4+)

### Networking

- `CONFIG_NET=y`
- `CONFIG_INET=y`
- `CONFIG_UNIX=y`
- `CONFIG_PACKET=y`
- `CONFIG_VIRTIO_NET=y`
- `CONFIG_E1000=y` / `CONFIG_E1000E=y`
- `CONFIG_IPV6=y`
- `CONFIG_NETFILTER=y`, `CONFIG_NF_TABLES=y` for nftables

### Firmware and CPU features

- `CONFIG_FW_LOADER=y`
- `CONFIG_EXTRA_FIRMWARE` for early microcode/firmware blobs
- `CONFIG_AMD_MEM_ENCRYPT` if needed for the target
- `CONFIG_MICROCODE=y`, `CONFIG_MICROCODE_AMD=y`

### Audio (Stage 4, listed for planning)

- `CONFIG_SOUND=y`
- `CONFIG_SND=y`
- `CONFIG_SND_HDA_INTEL=y`
- `CONFIG_SND_USB_AUDIO=y`

### Virtualization and testing

- `CONFIG_VIRTIO=y`, `CONFIG_VIRTIO_PCI=y`, `CONFIG_VIRTIO_BLK=y` (already in prototype)
- `CONFIG_KVM` only for Ropa Virtual guests, not for the host kernel unless needed

### Security hardening

- `CONFIG_SECURITY=y`
- `CONFIG_SECURITY_APPARMOR=y` (or SELinux, to be decided)
- `CONFIG_SECCOMP=y`
- `CONFIG_SECCOMP_FILTER=y`
- `CONFIG_LSM="..."` with the chosen stack

## 3. Rules for enabling symbols

- Enable one group at a time.
- Build and boot in QEMU after each group.
- Record the resulting kernel size and boot time.
- Do not enable networking, audio or GPU support in the prototype config without a QEMU test.
- Keep `CONFIG_UNIX` and all networking symbols disabled until the networking group builds and links cleanly.

## 4. Out of scope for Stage 3

- Secure Boot signing and key enrollment
- LUKS2 root encryption
- A/B image updates
- Full desktop compositor support beyond simple DRM/framebuffer