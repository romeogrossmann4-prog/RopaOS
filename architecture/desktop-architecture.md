# RopaOS Desktop Architecture (Stage 3 preparation)

Date: 2026-12-19. Status: planning. No desktop code exists yet.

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
3. Kernel boots, initramfs runs ropa-init (mounts, unlock, verify, switch_root).
4. systemd starts: udev, journald, D-Bus, NetworkManager, PipeWire, BlueZ, chrony, and RopaOS units.
5. Display manager (Ropa Greeter) starts on the default VT and waits for login.
6. User logs in; ropa-session sets up the user environment and starts the user D-Bus session.
7. Ropa Compositor starts as the user's graphical session.
8. Ropa Shell and Ropa Dock start as Wayland layer-shell clients.
9. Applications start on demand.

## 4. Rules

- The compositor must not depend on the shell; the shell depends on the compositor.
- System services start before the graphical session; the graphical session must not be required for system operation.
- Input handling flows through libinput into the compositor, which dispatches to clients.
- Window management (snap, workspaces, decorations) lives in the compositor, not in the shell.