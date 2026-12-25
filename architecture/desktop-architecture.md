# RopaOS Desktop Architecture (Stage 3 preparation)

Date: 2026-12-19. Updated: 2026-12-25 (Stage 3.2 Milestone A source committed).
Status: Stage 3.2 Milestone A implemented in source, not verified; milestones
B–G are planning only. No compositor, shell or dock code exists yet.

## 0. Current state and gap

Working and verified today: UEFI boot of a desktop kernel with DRM/KMS
(`virtio_gpu` and `simpledrm` in QEMU), kernel USB/input/NVMe detection, serial
console shell, and boot DHCP with route, DNS, gateway and HTTP validation
(Stage 3.1, commit `c77e716`, 15/15 markers).

Implemented in source, not verified (Stage 3.2 Milestone A, commit `7c494a4`):

- rootfs-mode `ropa-init` with SquashFS read-only lower layer, tmpfs overlay,
  mount move, root pivot and systemd handoff;
- `scripts/build-rootfs.sh` pipeline for glibc userspace, systemd 258.2,
  udev/logind/journald/D-Bus, networkd/resolved, kmod, graphics runtime
  libraries (Wayland, libdrm, Mesa llvmpipe/radeonsi, libinput, libxkbcommon,
  font stack, Inter), kernel modules and AMDGPU Navi 23 firmware;
- `system/rootfs/`: accounts with locked root, no autologin, serial getty,
  networkd DHCP with resolved DNS from DHCP, in-image self-test;
- host and QEMU test scripts for Milestone A.

The Milestone A build stopped during LLVM. No SquashFS root image or
`RopaOS-Desktop-A.iso` exists yet, and the Milestone A tests have not been run.
Details: [`docs/ROOTFS.md`](../docs/ROOTFS.md).

Not present yet (full list in [`docs/DESKTOP-READINESS.md`](../docs/DESKTOP-READINESS.md)):

- a verified build and boot of the Milestone A root filesystem;
- PAM login and a non-root desktop session;
- Rust toolchain, Smithay, Qt 6, compositor, shell, dock and greeter;
- DRM/input probes and logind seat ACL tests.

Verified today: the Stage 3.1 prototype state described above.

Milestone mapping: Stage 3.2 A = systemd userspace bootstrap; B = DRM/input
access; C = Smithay compositor; D = Ropa Shell; E = Ropa Dock; F = login and
session; G = first graphical Live ISO. Plan and acceptance criteria are in
`docs/DESKTOP-READINESS.md` section 6.

## 1. Components

| Component | Language | Role |
|---|---|---|
| RopaBoot | Rust (no_std, UEFI) | UEFI boot manager: menu, signature check, A/B slot selection, boot counting |
| Ropa Compositor | Rust (Smithay) | Wayland compositor and window manager |
| Ropa Shell | C++/Qt 6 + QML | Panel, quick settings, notifications, overview, search |
| Ropa Dock | C++/Qt 6 + QML | Centered dock with Liquid Glass styling |
| Ropa Greeter | C++/Qt 6 + QML | Login and lock screen |
| ropa-session | Rust/C++ | User session setup: environment, portals, permissions |
| ropad | Rust (D-Bus service) | Core device/hardware info, permissions, power integration |
| ropad-notify | Rust | Notification daemon |
| ropad-clip | Rust | Clipboard manager |
| ropa-keys | Rust | Central shortcut daemon in the compositor |
| Upstream services | C/C++ | systemd, udev, D-Bus, NetworkManager, PipeWire, BlueZ, chrony |

## 2. Component dependencies

- RopaBoot depends on: UEFI firmware, GPT/ESP layout, signed UKI images.
- Ropa Compositor depends on: DRM/KMS device, GBM, EGL or Vulkan, libinput, xkbcommon, Wayland protocols, Ropa Shell/Dock as layer-shell clients.
- Ropa Shell depends on: Ropa Compositor (Wayland socket), ropad (D-Bus), notification daemon.
- Ropa Dock depends on: Ropa Compositor (layer-shell), window manager state from compositor.
- Ropa Greeter depends on: Ropa Compositor (or a minimal greeter compositor), PAM/authentication, user database.
- ropa-session depends on: systemd user session, D-Bus session bus, portal services.
- ropad depends on: udev, D-Bus system bus, hardware profile data.
- Notifications/clipboard depend on: compositor (for surface/overlay), D-Bus.

## 3. Startup order

1. UEFI firmware loads RopaBoot from the ESP.
2. RopaBoot selects a slot, verifies the UKI signature, and starts the kernel.
3. Kernel boots, initramfs runs ropa-init (mounts, unlock, verify, switch_root). `ropa-init` must reap all children and hand off cleanly; it does not stay as PID 1 on the real root (ADR-0007).
4. systemd starts: udev, journald, D-Bus, systemd-logind, networkd/resolved, chrony, and RopaOS units. Kernel modules and firmware load from the root image.
5. Display manager (Ropa Greeter) starts on the default VT and waits for login.
6. User logs in; ropa-session sets up the user environment and starts the user D-Bus session.
7. Ropa Compositor starts as the user's graphical session (unprivileged, DRM master and input devices granted by logind/udev).
8. Ropa Shell and Ropa Dock start as Wayland layer-shell clients.
9. Applications start on demand.

## 4. Rules

- The compositor must not depend on the shell; the shell depends on the compositor.
- System services start before the graphical session; the graphical session must not be required for system operation.
- Input handling flows through libinput into the compositor, which dispatches to clients.
- Window management (snap, workspaces, decorations) lives in the compositor, not in the shell.