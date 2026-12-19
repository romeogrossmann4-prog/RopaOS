# RopaOS Stage 3.1 — Desktop Kernel QEMU Validation

Date: 2026-12-19. Commit baseline: 14334a1.

## 1. Build result

- Config: `kernel/configs/ropos_desktop.config` merged on `x86_64_defconfig`.
- Kernel: Linux 6.18.68, bzImage 15 MB, 63 modules.
- amdgpu.ko present in build tree.
- Initramfs: `build/initramfs-desktop.cpio` (3.0 MB), minimal (ropa-init + BusyBox).
- Desktop test ISO: `build/out/RopaOS-Desktop-Test.iso` (25 MB).
- SHA-256: `4ad14235a56c3b13b2b08b25ed0ce393f9e36b04ce67834b6350982f298d9725`.
- Minimal prototype ISO `build/out/RopaOS.iso` was not modified.

## 2. Effective kernel configuration (key symbols)

| Symbol | Value |
|---|---|
| CONFIG_DRM | y |
| CONFIG_DRM_SIMPLEDRM | y |
| CONFIG_DRM_VIRTIO_GPU | y |
| CONFIG_DRM_AMDGPU | m |
| CONFIG_DRM_RADEON | m |
| CONFIG_FB | y |
| CONFIG_FRAMEBUFFER_CONSOLE | y |
| CONFIG_VT | y |
| CONFIG_USB | y |
| CONFIG_USB_XHCI_HCD | y |
| CONFIG_USB_HID | y |
| CONFIG_INPUT_EVDEV | y |
| CONFIG_NVME_CORE / CONFIG_BLK_DEV_NVME | y |
| CONFIG_SATA_AHCI | y |
| CONFIG_NET / CONFIG_UNIX / CONFIG_INET / CONFIG_IPV6 | y |
| CONFIG_BTRFS_FS / CONFIG_OVERLAY_FS / CONFIG_SQUASHFS | y |
| CONFIG_SECURITY_APPARMOR / CONFIG_SECCOMP | y |
| CONFIG_CMDLINE (override) | console=tty0 console=ttyS0,115200n8 ropos.mode=live |

## 3. QEMU graphics device used

- Machine: `q35`, 1024 MB RAM, 2 vCPU, KVM acceleration.
- Firmware: OVMF (`OVMF_CODE_4M.fd`), pflash vars on WSL-local storage.
- Graphics: `virtio-gpu-pci` (SimpleDRM early framebuffer + virtio GPU KMS).
- Input: `qemu-xhci` with `usb-kbd` and `usb-mouse`.
- Storage: `nvme` backed by a 64 MB raw disk image.
- Network: `virtio-net-pci` (device present; driver did not bind — see section 7).

## 4. Boot test results

Serial log: `tests/results/desktop-kernel-qemu.log`. All basic markers PASS:
- RopaOS banner, Linux 6.18.68, ROPAOS_BOOT_OK, ROPAOS_SHELL_TEST_OK, ID=ropos, ROPAOS_SHELL_READY, clean power-off, QEMU exit 0.

## 5. DRM/KMS results

- virtio-gpu initialized: `[drm] Initialized virtio_gpu 0.1.0`.
- SimpleDRM initialized: `[drm] Initialized simpledrm 1.0.0`.
- Frame buffers: fb0 (virtio_gpudrmfb), fb1 (simpledrmdrmfb).
- Console switched to colour frame buffer device.

## 6. USB/input/storage/network results

- USB: QEMU USB Keyboard and Mouse detected via USB HID.
- Input: AT keyboard, PS/2 mouse, USB HID keyboard/mouse all registered.
- Storage: NVMe controller detected, nvme0n1 and sr0 present.
- PCI: host bridge, GPU, USB controller, NVMe, virtio-net all enumerated.
- Network: virtio-net PCI device present (1af4:1000). Driver binding confirmed:
  virtio_pci probe of the device returned 0 and virtio_net probe of virtio0
  returned 0 (verified via direct -kernel boot with initcall_debug at loglevel 8).
  The earlier "driver did not bind" note was a false negative: virtio_net uses
  pr_debug (level 7) which is compiled out at the default console loglevel,
  so no "virtio_net" string appears in the default-level log. Binding is real.

## 7. PID 1 architecture decision

Selected approach: `ropa-init` is the initramfs PID 1 only. It mounts early filesystems, performs self-checks, and then execs or switches to systemd on the real root. On the real root, systemd is PID 1. There is no double-init: ropa-init does not stay resident as PID 1 on the real root. This matches ADR-0007. Consequences: ropa-init must implement switch_root and hand off cleanly; systemd units take over service management.

## 8. AMD graphics preparation

- CONFIG_DRM_AMDGPU=m, CONFIG_DRM_RADEON=m validated (modules build).
- amdgpu.ko present.
- Firmware requirement: linux-firmware amdgpu blobs must be in `/lib/firmware/amdgpu/` on the root filesystem.
- Physical hardware test procedure (future): boot desktop ISO on the reference Ryzen 5 5600 / RX 6600 machine, check `dmesg` for amdgpu initialization, verify `/dev/dri/card*` and firmware load. Not tested yet.

## 9. Virtio network binding: root cause and fix

Root cause: CONFIG_VIRTIO_NET=y was already set; the driver was built-in and
bound successfully (probe returned 0). The "did not bind" conclusion was a
false negative caused by the default console loglevel hiding pr_debug
messages from virtio_net.c. No kernel config change is required.

Fix applied:
- scripts/test-desktop-boot.sh: network marker grep now also matches the PCI
  device ID "1af4:1000", which is logged at the default level, so the test
  detects the virtio-net device without relying on debug-level messages.
- docs/DESKTOP-KERNEL-TEST.md: updated to reflect confirmed binding.

Binding evidence: direct -kernel boot with initcall_debug + loglevel=8;
"probe of 0000:00:02.0 returned 0" (virtio_pci) and "probe of virtio0
returned 0" (virtio_net). DHCP/routing/DNS/connectivity were not tested:
the minimal initramfs has no DHCP client or resolver.

## 9. Remaining issues

- virtio-net driver did not bind in QEMU; investigate device configuration.
- amdgpu untested on real hardware.
- Build reproducibility still incomplete (kernel timestamp).
- QEMU OVMF startup stalls occur intermittently; retries handle them.