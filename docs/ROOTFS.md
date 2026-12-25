# RopaOS Stage 3.2 Root Filesystem and Boot Handoff

Status: **implemented in source, not yet verified.** Source committed in
`7c494a4`. The local build has not completed, so no SquashFS root image or
`RopaOS-Desktop-A.iso` exists yet, and the host and QEMU tests have not been run.

This document describes the Stage 3.2 Milestone A implementation. It does not
describe future milestones (compositor, shell, dock, login). Those are plans in
`docs/DESKTOP-READINESS.md` and `architecture/desktop-architecture.md`.

## 1. Boot chain (Milestone A)

```text
UEFI firmware (OVMF in QEMU)
  -> EFI/BOOT/BOOTX64.EFI = Linux 6.18.68 desktop kernel (EFI stub)
  -> built-in initramfs:
       init = ropa-init built with -DROPA_ROOTFS=1
       static BusyBox in /bin
  -> ropa-init (PID 1 inside the initramfs):
       mounts /proc, /sys, /dev (devtmpfs), /tmp (tmpfs), /overlay (tmpfs)
       finds rootfs.squashfs on the boot medium (ISO)
       attaches the image through a loop device
       mounts SquashFS read-only as lower layer at /mnt/root
       creates tmpfs upper/work under /overlay
       mounts overlay at /mnt/newroot (lowerdir=/mnt/root, upperdir, workdir)
       validates the new root (/usr/lib/systemd/systemd, /etc/os-release)
       moves /dev, /proc, /sys into the new root
       pivots root and executes /usr/lib/systemd/systemd as final PID 1
  -> systemd (PID 1 on the overlay root)
       udev, journald, logind, D-Bus, networkd, resolved, serial getty
       ropos-selftest.service runs the in-image self-test once
```

If the root image is missing or a mount or handoff step fails, `ropa-init`
prints a `ROPAOS_ROOT_*_FAIL` marker and starts an emergency shell on the
console. There is no graphical output in this milestone.

Design references: ADR-0007 (systemd as service manager on the real root with
`ropa-init` as initramfs PID 1) and ADR-0010 (SquashFS lower layer plus tmpfs
overlay, boot handoff). See `architecture/DECISIONS.md`.

## 2. ropa-init

`init/ropa-init.c` is C11, compiled as a static binary with
`-Wall -Wextra -Werror`. It has two build modes:

- **Prototype mode (default):** Stage 2/3.1 initramfs-only boot. Early mounts,
  hardware summary, boot self-checks, network script, BusyBox shell on the
  serial console, ACPI power-off. This path stays working and is the verified
  prototype.
- **Rootfs mode (`-DROPA_ROOTFS=1`):** mounts the SquashFS root, builds the
  tmpfs overlay, moves the needed mounts, pivots and executes systemd. It also
  handles child reaping (`SIGCHLD` and `waitpid(-1, WNOHANG)`), ordered
  shutdown signals in the prototype path, and starts an emergency shell on root
  failure. It does not stay alive beside systemd.

## 3. Root filesystem contents

Built by `scripts/build-rootfs.sh` from pinned sources in
`manifests/desktop-rootfs-sources.lock` (28 sources, each with URL and SHA-256).
Current status of each part refers to the build pipeline, not to verified output.

| Area | Source | State |
|---|---|---|
| Toolchain | binutils 2.44, GCC 15.2.0, glibc 2.42 | Built in the local cache (stamp `toolchain`) |
| Base libraries | zlib 1.3.1, expat 2.7.1, libffi 3.4.7 | Built in the local cache (stamp `base-libs`) |
| Core userspace | kmod 34, libcap 2.76, libxcrypt 4.4.38, util-linux 2.40.4, systemd 258.2, D-Bus 1.16.2 | Built in the local cache (stamp `core-userspace`) |
| Graphics runtime libraries | Wayland 1.24.0, wayland-protocols 1.44, libdrm 2.4.124, xkeyboard-config 2.44, libxkbcommon 1.8.0, libevdev 1.13.4, mtdev 1.1.6, libinput 1.28.1, FreeType 2.13.3, HarfBuzz 10.4.0, fontconfig 2.16.0, Inter 4.1 | Built in the local cache (stamp `graphics-runtime`) |
| LLVM and Mesa | LLVM 19.1.7, Mesa 25.0.7 (llvmpipe, radeonsi) | In progress; build was interrupted during LLVM |
| BusyBox | 1.37.0, built from pinned source (static copy for initramfs, dynamic copy for root) | Not built yet |
| Kernel modules | Linux 6.18.68 desktop config (`modules_install`) | Not built/installed yet |
| Firmware | `linux-firmware` 20250627, AMDGPU subset (Navi 23 / RX 6600 target) | Not extracted yet |
| Root image | SquashFS, xz compression, read-only | Not built yet |
| Live ISO | `RopaOS-Desktop-A.iso` with rootfs.squashfs and EFI boot image | Not built yet |

Runtime configuration from `system/rootfs/` is copied into the root image
during the finalize stage:

- `/etc/passwd`, `/etc/group`, `/etc/shadow`, `/etc/gshadow`: `root`,
  `messagebus`, `nobody`; root account locked; shadow and gshadow mode 0640
  owned by root:shadow.
- `/etc/os-release` and `/usr/lib/os-release`: identify `ID=ropos`.
- `/etc/machine-id`: empty template in the image; generated at runtime in the
  overlay by systemd.
- `/etc/fstab`, `/etc/nsswitch.conf`, `/etc/ld.so.conf`, `/etc/hostname`.
- `/etc/systemd/network/20-wired.network`: DHCP IPv4, `UseDNS=yes`.
- `/etc/systemd/resolved.conf.d/ropos.conf`: no static or fallback DNS server;
  DNS comes from DHCP.
- `/etc/systemd/journald.conf.d/ropos.conf`, `logind.conf.d/ropos.conf`.
- `/etc/systemd/system/ropos-selftest.service` and
  `/usr/libexec/ropos/selftest.sh`: print `ROPAOS_*` markers on the serial
  console and verify the root, services, modules, firmware, udev, graphics
  library presence and network.
- Enabled units: `ropos-selftest`, `systemd-networkd`, `systemd-resolved`,
  `systemd-logind`, `dbus`, `dbus.socket`, `serial-getty@ttyS0`, `tmp.mount`.

There is no graphical session, no compositor, no shell and no Qt in this image.

## 4. Writable state and persistence

- The root is a read-only SquashFS lower layer with a RAM-backed tmpfs upper
  layer. Nothing persists across reboots.
- `/tmp`, `/dev/shm`, `/run` and the overlay upper layer are in RAM.
- Persistent installation (btrfs, A/B slots, LUKS2) is future work (ADR-0004,
  ADR-0008).

## 5. Tests and acceptance

Host checks (`scripts/test-rootfs.sh`, not yet run) inspect the built SquashFS
and ISO: file layout, permissions, accounts, binary interpreters and shared
library resolution, enabled units, network configuration, module vermagic,
firmware checksums, graphics library presence, and that the prototype and
Stage 3.1 ISOs are unchanged.

QEMU boot test (`scripts/test-desktop-rootfs-boot.sh`, not yet run) checks the
serial markers for root image mount, overlay, handoff, systemd as PID 1, services,
account and permission state, module loading, udev autoload, DRM/input nodes,
graphics library presence, DHCP acquisition and renewal, DNS, gateway, HTTP,
the in-image self-test result, the serial login prompt, clean power-off through
logind, an unchanged attached disk image, and forbidden markers.

Milestone A is not done until the build completes and both test scripts pass
with recorded output. Physical hardware and GPU acceleration remain untested.
