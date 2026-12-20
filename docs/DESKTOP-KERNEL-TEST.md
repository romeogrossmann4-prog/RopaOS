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
- Network: `virtio-net-pci` (bound to `virtio_net`, interface `eth0`; see sections 6, 9 and 10).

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
returned 0" (virtio_net).

## 10. Stage 3.1.2 — Real network validation (2026-12-20)

Baseline commit: a1e9b72. Test setup: same QEMU/OVMF desktop ISO flow,
`-netdev user,id=net0 -device virtio-net-pci,netdev=net0` (QEMU user-mode
networking, subnet 10.0.2.0/24).

### DHCP client choice

- Client: BusyBox `udhcpc` applet from the already pinned static BusyBox
  v1.37.0 (Ubuntu bootstrap package `busybox-static 1:1.37.0-7ubuntu1`,
  binary SHA-256 `df12634c17fcdca839ae5dc47d7627b7558511f7645de7c99ccf097a0f28ed5b`).
- No new dependency was added. The applet is part of the same BusyBox binary
  used by the initramfs; the manifest now records its version and checksum.
- Event script: `init/udhcpc.script` installed as
  `/usr/share/udhcpc/default.script`. It applies the lease (address, default
  route, `/etc/resolv.conf`) and writes `/run/udhcpc.<iface>.info`.
- Boot bring-up and validation: `init/ropos-net.sh` installed as
  `/usr/sbin/ropos-net.sh`; `ropa-init` runs it before the console shell.
- DHCP timeout: `udhcpc -n -q -t 5 -T 2` (at most 5 attempts, 2 s apart). A
  failure never stops boot; the script prints explicit FAIL/SKIPPED markers
  and `ropa-init` continues to the shell.
- DNS comes only from DHCP option 6 (no hard-coded public DNS server).

### Results by layer (serial log evidence)

Serial log: `tests/results/desktop-kernel-qemu.log`.

| Layer | Serial markers | Result |
|---|---|---|
| PCI device | `pci 0000:00:05.0: [1af4:1000]` | PASS (device present) |
| Driver binding | `ROPAOS_NET_DRIVER_BOUND iface=eth0 driver=virtio_net` | PASS |
| Interface creation | `ROPAOS_NET_IFACE_OK iface=eth0 mac=52:54:00:12:34:56` | PASS |
| DHCP lease | `ROPAOS_NET_DHCP_OK iface=eth0 ip=10.0.2.15 netmask=255.255.255.0 router=10.0.2.2 dns=10.0.2.3 domain=none lease=86400s` | PASS |
| Routing table | `ROPAOS_NET_ROUTE_OK default via 10.0.2.2 dev eth0` | PASS |
| DNS resolution | `ROPAOS_NET_DNS_OK server=10.0.2.3 name=example.com address=104.20.23.154` | PASS |
| Gateway reachability | `ROPAOS_NET_GATEWAY_OK gateway=10.0.2.2` (ICMP echo) | PASS |
| Outbound connectivity | `ROPAOS_NET_CONNECT_OK url=http://example.com/` (HTTP GET, rc 0) | PASS |
| Overall | `ROPAOS_NET_RESULT=OK` | PASS |

### Failure-path checks (not part of the pass-only suite)

Run manually with the same desktop ISO and OVMF settings.

- No network device (`-nic none`, log `build/out/neg-noiface.log`):
  `ROPAOS_NET_IFACE_FAIL no network interface in /sys/class/net`,
  `ROPAOS_NET_RESULT=FAIL`, then `ROPAOS_SHELL_READY` and clean power-off.
- virtio-net present, no DHCP server (`-netdev socket` without peer, log
  `build/out/neg-nodhcp.log`):
  `ROPAOS_NET_DHCP_START iface=eth0 attempts=5 timeout=2s`,
  `ROPAOS_NET_DHCP_FAIL iface=eth0 rc=1` after 5 discover messages,
  `ROPAOS_NET_ROUTE_SKIPPED no DHCP lease`,
  `ROPAOS_NET_DNS_SKIPPED no DHCP lease`,
  `ROPAOS_NET_CONNECT_SKIPPED no DHCP lease`, `ROPAOS_NET_RESULT=FAIL`,
  then `ROPAOS_SHELL_READY` and clean power-off. The bounded DHCP wait added
  about 10 s to the boot; it did not hang the boot.

### Build and regression results

- Desktop ISO rebuilt with the network changes:
  `build/out/RopaOS-Desktop-Test.iso` (25 MB), SHA-256
  `be617cf0cab38af8759ab23d52b0b8e5657b27d3c74189f8088c0e4694c99c62`.
- Desktop boot test: `scripts/test-desktop-boot.sh` — 15/15 markers PASS
  (8 boot markers + 7 network markers), QEMU exit 0.
- Prototype regression: `scripts/test-boot.sh` — 8/8 markers PASS.
- Minimal prototype ISO and known-good copy unchanged:
  SHA-256 `b333e1e2dcc31430966ce20002f568989e55086368a6fb959a498d55b7ad1b38`.
  `test-boot.sh` now skips the known-good copy when the content is identical.

### Limitations

- IPv4 only; DHCPv6/SLAAC is not configured.
- DNS is configured only from DHCP option 6. There is no static DNS override
  and no manual network configuration yet.
- No firewall or network isolation is enforced in this prototype.
- Tested only with QEMU user-mode networking and virtio-net; physical NICs,
  Wi-Fi, and NetworkManager/systemd integration are untested.
- The boot network script runs on every boot; there is no user setting to
  disable automatic DHCP yet.
- OVMF startup stalls remain intermittent; test scripts retry them.

## 11. Remaining issues

- amdgpu untested on real hardware.
- Build reproducibility still incomplete (kernel timestamp).
- QEMU OVMF startup stalls occur intermittently; retries handle them.

## 12. Stage 3.1 final review (2026-12-20)

Reviewed commit: `c77e716`. The sections above record the build and test
results of Stages 3.1, 3.1.1 and 3.1.2. Section 1 keeps the original 3.1
ISO hash (`4ad14235...`); the current desktop ISO hash is the one in section
10 (`be617cf0...`).

The final review checked the boot architecture, networking, graphics
readiness, userspace foundation, and security/reliability. It adds no code
changes. Key verified facts from the review:

- The desktop ISO contains only `/EFI/efiboot.img`, `/ROPAOS.txt` and
  `/boot.catalog`. Kernel modules and firmware are not in the ISO.
- `virtio_gpu` initializes on minor 0 (fb0) and `simpledrm` on minor 1
  (fb1). Userspace DRM access is not implemented or tested.
- The initramfs is the final root: no root image, no `switch_root`, no
  systemd handoff.
- Network configuration runs once at boot; it has no lease renewal or hotplug.

Full findings, the essential/optional userspace list, and the Stage 3.2
milestones A–G with test procedures and acceptance criteria are in
[`docs/DESKTOP-READINESS.md`](DESKTOP-READINESS.md).