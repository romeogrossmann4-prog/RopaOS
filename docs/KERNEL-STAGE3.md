# RopaOS Stage 3 Kernel Configuration Plan

This document plans the move from the Stage 2 tiny prototype kernel to the Stage 3 graphical foundation kernel. It is a planning document. The active prototype config remains `kernel/configs/ropos_proto.config`. The new desktop config is `kernel/configs/ropos_desktop.config`.

## 1. Validated Stage 2 effective configuration

| Symbol | Value | Note |
|---|---|---|
| `CONFIG_SHMEM` | `y` | Required dependency of TMPFS. |
| `CONFIG_TMPFS` | `y` | Used for `/run`, `/tmp`, `/dev/shm`. |
| `CONFIG_DEVTMPFS` | `y` | Early `/dev` population. |
| `CONFIG_DEVTMPFS_MOUNT` | `y` | Kernel mounts devtmpfs at boot. |
| `CONFIG_EFI` | `y` | UEFI runtime support. |
| `CONFIG_EFI_STUB` | `y` | Kernel boots as `BOOTX64.EFI`. |
| `CONFIG_BLK_DEV_INITRD` | `y` | Built-in initramfs. |
| `CONFIG_BINFMT_ELF` | `y` | ELF userland. |
| `CONFIG_PROC_FS` | `y` | `/proc`. |
| `CONFIG_SYSFS` | `y` | `/sys`. |
| `CONFIG_UNIX` | not set | Depends on `CONFIG_NET`; networking is intentionally disabled in Stage 2. Enable with networking in Stage 3. |
| `CONFIG_64BIT`, `CONFIG_SMP` | `y` | x86-64 SMP. |
| `CONFIG_PCI`, `CONFIG_ACPI` | `y` | Device discovery. |
| `CONFIG_TTY`, `CONFIG_SERIAL_8250_CONSOLE` | `y` | Console. |

## 2. CONFIG_UNIX

`CONFIG_UNIX` enables Unix domain sockets. It depends on `CONFIG_NET`. In Stage 2, networking is disabled, so `CONFIG_UNIX` is disabled. In Stage 3, networking is enabled, so `CONFIG_UNIX` is enabled. Unix domain sockets are needed by D-Bus, Wayland, and many desktop services. There is no way to enable `CONFIG_UNIX` without `CONFIG_NET`.

## 3. Desktop kernel configuration

Base: `make x86_64_defconfig`, then merge `kernel/configs/ropos_desktop.config`, then `make olddefconfig`. This was validated on 2026-12-19: merge and olddefconfig both succeed with no override warnings.

### Built-in (y) — needed before root mount

- Architecture: `CONFIG_64BIT`, `CONFIG_SMP`, `CONFIG_NR_CPUS=64`
- Firmware: `CONFIG_FW_LOADER`, `CONFIG_MICROCODE` (def_bool y on x86)
- EFI: `CONFIG_EFI`, `CONFIG_EFI_STUB`, `CONFIG_EFIVAR_FS`
- PCI/ACPI: `CONFIG_PCI`, `CONFIG_PCI_MSI`, `CONFIG_ACPI` and sub-options
- Console/VT: `CONFIG_TTY`, `CONFIG_VT`, `CONFIG_VT_CONSOLE`, `CONFIG_FRAMEBUFFER_CONSOLE`
- Storage: `CONFIG_NVME_CORE`, `CONFIG_BLK_DEV_NVME`, `CONFIG_SATA_AHCI`, `CONFIG_ATA`, `CONFIG_SCSI`, `CONFIG_BLK_DEV_SD`, `CONFIG_VIRTIO`, `CONFIG_VIRTIO_PCI`, `CONFIG_VIRTIO_BLK`
- Filesystems: `CONFIG_EXT4_FS`, `CONFIG_BTRFS_FS`, `CONFIG_VFAT_FS`, `CONFIG_ISO9660_FS`, `CONFIG_SQUASHFS`, `CONFIG_OVERLAY_FS`, `CONFIG_TMPFS`, `CONFIG_DEVTMPFS`, `CONFIG_PROC_FS`, `CONFIG_SYSFS`, `CONFIG_SHMEM`
- USB (early boot): `CONFIG_USB`, `CONFIG_USB_XHCI_HCD`, `CONFIG_USB_EHCI_HCD`, `CONFIG_USB_OHCI_HCD`, `CONFIG_USB_UHCI_HCD`, `CONFIG_USB_STORAGE`, `CONFIG_USB_UAS`, `CONFIG_USB_HID`
- Input: `CONFIG_INPUT`, `CONFIG_INPUT_EVDEV`, `CONFIG_INPUT_KEYBOARD`, `CONFIG_KEYBOARD_ATKBD`, `CONFIG_INPUT_MOUSE`, `CONFIG_MOUSE_PS2`, `CONFIG_HID`, `CONFIG_HID_GENERIC`, `CONFIG_HID_MULTITOUCH`
- Graphics (early): `CONFIG_DRM`, `CONFIG_DRM_KMS_HELPER`, `CONFIG_DRM_FBDEV_EMULATION`, `CONFIG_DRM_SYSFB_HELPER`, `CONFIG_SYSFB_SIMPLEFB`, `CONFIG_DRM_SIMPLEDRM`, `CONFIG_FB`, `CONFIG_BACKLIGHT_CLASS_DEVICE`
- Networking core: `CONFIG_NET`, `CONFIG_PACKET`, `CONFIG_UNIX`, `CONFIG_INET`, `CONFIG_IPV6`, `CONFIG_NETFILTER`, `CONFIG_NF_TABLES`
- Security: `CONFIG_SECURITY`, `CONFIG_SECURITY_APPARMOR`, `CONFIG_LSM`, `CONFIG_SECCOMP`, `CONFIG_SECCOMP_FILTER`
- Init: `CONFIG_BINFMT_ELF`, `CONFIG_BINFMT_SCRIPT`, `CONFIG_BLK_DEV_INITRD`, `CONFIG_RD_GZIP`, `CONFIG_RD_ZSTD`

### Modules (m) — loaded after root mount

- GPU: `CONFIG_DRM_AMDGPU`, `CONFIG_DRM_RADEON`, `CONFIG_DRM_I915`, `CONFIG_DRM_XE`, `CONFIG_DRM_NOUVEAU`
- Ethernet: `CONFIG_E1000`, `CONFIG_E1000E` (VIRTIO_NET built-in for QEMU)
- Wi-Fi: `CONFIG_CFG80211`, `CONFIG_MAC80211`, `CONFIG_IWLWIFI`, `CONFIG_ATH10K`, `CONFIG_RTW88`
- Bluetooth: `CONFIG_BT`, `CONFIG_BT_HCIBTUSB`, `CONFIG_BT_INTEL`, `CONFIG_BT_BCM`, `CONFIG_BT_RTL`
- Audio: `CONFIG_SND`, `CONFIG_SND_HDA_INTEL`, `CONFIG_SND_USB_AUDIO`
- FUSE: `CONFIG_FUSE_FS`
- HID extras: `CONFIG_UHID`, `CONFIG_MOUSE_USB`
- Netfilter helpers: `CONFIG_NFT_CT`, `CONFIG_NFT_NAT`, `CONFIG_NFT_REJECT`, `CONFIG_IP_NF_IPTABLES`, `CONFIG_IP6_NF_IPTABLES`

### Dependency notes

- `CONFIG_DRM_SIMPLEDRM` requires `CONFIG_DRM` and `CONFIG_MMU`; on x86 with `CONFIG_SYSFB_SIMPLEFB=y` it uses the EFI framebuffer.
- `CONFIG_DRM_AMDGPU` selects its own helpers (DRM_SCHED, DRM_TTM, firmware loader, I2C, HWMON, BACKLIGHT). It is a module so firmware can be loaded from the root filesystem.
- `CONFIG_DRM_AMDGPU` and `CONFIG_DRM_EFIDRM`/`CONFIG_DRM_VESADRM` are mutually exclusive with `CONFIG_SYSFB_SIMPLEFB` (the dependency is `(!SYSFB_SIMPLEFB || COMPILE_TEST)`). SimpleDRM is the chosen early-boot path.
- `CONFIG_MICROCODE` is `def_bool y` on x86 when `CPU_SUP_AMD` or `CPU_SUP_INTEL` is set; there is no separate `CONFIG_MICROCODE_AMD` symbol in 6.18.
- `CONFIG_MT76` does not exist as a single symbol; the MediaTek family uses `MT76_CORE` and per-chip symbols.

## 4. AMD graphics stack

See `docs/GRAPHICS-STACK.md`. Summary:

- Kernel: DRM, KMS, SimpleDRM, amdgpu (module), firmware loader, PCI, ACPI.
- Userspace: linux-firmware (amdgpu blobs), Mesa (RADV/RadeonSI), libdrm, Vulkan loader, EGL, GBM, Wayland, XWayland, Qt 6.
- Enabling `CONFIG_DRM_AMDGPU` alone does not provide OpenGL, Vulkan, EGL, GBM, or a compositor.

## 5. Build and test strategy

### Test configurations

1. Minimal prototype: `kernel/configs/ropos_proto.config` on tinyconfig. Serial console only. Already validated (8/8 boot checks).
2. Desktop prototype: `kernel/configs/ropos_desktop.config` on x86_64_defconfig. Adds SimpleDRM framebuffer console and amdgpu module. Tested first in QEMU with virtio-gpu or qxl, then on real hardware.
3. Future production system: desktop config plus full networking, audio, security hardening, and signed modules. Tested in QEMU and on hardware before release.

### Incremental QEMU plan

1. Build desktop kernel with SimpleDRM only; boot in QEMU (OVMF) and confirm framebuffer console and serial output.
2. Add virtio-gpu driver; boot and confirm DRM device appears.
3. Add USB, input, NVMe in QEMU; confirm device detection.
4. Add networking; confirm virtio-net and basic connectivity.
5. Add audio; confirm virtio audio device.
6. Test amdgpu only on real hardware (RX 6600); QEMU cannot test amdgpu.

### Rules

- Keep the prototype config and its boot test independently working.
- Enable one group at a time; build and boot in QEMU after each group.
- Record kernel size and boot time for each change.
- Do not claim hardware support without a recorded test.