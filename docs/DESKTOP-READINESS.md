# RopaOS Stage 3.1 Final Review — Desktop Readiness

Date: 2026-12-20. Reviewed commit: `c77e716`.
Status: review only. No code changes. Stage 3.2 has not started.

This review checks the boot architecture, networking, graphics readiness,
userspace foundation, and security/reliability of the Stage 3.1 prototype.
It also defines the Stage 3.2 implementation plan.

Verified state of the reviewed commit:

- Minimal prototype ISO: `build/out/RopaOS.iso`, SHA-256
  `b333e1e2dcc31430966ce20002f568989e55086368a6fb959a498d55b7ad1b38`.
  Known-good copy is identical.
- Desktop test ISO: `build/out/RopaOS-Desktop-Test.iso`, SHA-256
  `be617cf0cab38af8759ab23d52b0b8e5657b27d3c74189f8088c0e4694c99c62`.
- Desktop ISO contents (verified with `xorriso`): `/EFI/efiboot.img`,
  `/ROPAOS.txt`, `/boot.catalog`. There are no kernel modules and no
  firmware files outside the kernel image.
- QEMU serial log (`tests/results/desktop-kernel-qemu.log`): all 15 boot and
  network markers pass; `virtio_gpu` and `simpledrm` both initialize.

Severity scale:

- **Critical**: blocks the graphical desktop or can lose data.
- **Non-critical**: must be fixed or tracked, but does not block the next
  milestone on its own.

---

## 1. Boot architecture review

Files reviewed: `init/ropa-init.c`, `scripts/build-desktop-test.sh`,
`scripts/build-prototype.sh`, `scripts/test-desktop-boot.sh`,
`scripts/test-boot.sh`, `kernel/configs/ropos_desktop.config`,
`docs/DESKTOP-KERNEL-TEST.md`, `docs/GRAPHICS-STACK.md`.

### 1.1 What works today

- `ropa-init` runs as PID 1 from the built-in initramfs.
- Early mounts: `/proc`, `/sys`, `/dev` (devtmpfs), `/dev/pts`, `/dev/shm`,
  `/run`, `/tmp`. Mount results are printed after the console is reopened.
- Hardware summary, boot self-checks, shell smoke test, serial console shell,
  and ACPI power-off work. The prototype test passes 8/8 and the desktop
  test passes 15/15.
- `ropa-init` runs `/usr/sbin/ropos-net.sh` before the console shell. A
  network failure prints markers and boot continues.
- `systemd` transition is designed in ADR-0007 and `docs/DESKTOP-KERNEL-TEST.md`
  section 7, but it is not implemented.

### 1.2 Critical findings

| ID | Finding | Evidence | Effect |
|---|---|---|---|
| B-C1 | No real root filesystem and no `switch_root`. The initramfs ramfs is the final root. | `ropa-init.c` has no mount of a root image, no `pivot_root`/`switch_root`, no systemd exec. No squashfs image exists in the ISO. | No services, no persistent `/usr`, no users, no writable state image. Blocks the desktop. |
| B-C2 | Kernel modules and firmware are not shipped. | `build-desktop-test.sh` copies only `bzImage` into the ESP and only `EFI/efiboot.img` + `ROPAOS.txt` into the ISO. The build reports 63 modules, but the ISO has none. No `/lib/modules`, no `/lib/firmware`, no `modprobe`/`insmod` applet. | `amdgpu.ko`, `e1000e.ko`, Wi-Fi, Bluetooth, and audio modules cannot load. No GPU driver, no firmware, no non-virtio NICs. |
| B-C3 | PID 1 reaps only the one child it waits for. | `wait_for_child()` calls `waitpid(pid, ...)` for a known PID. There is no `SIGCHLD` handler and no `waitpid(-1, ..., WNOHANG)` loop. | Orphaned grandchildren become zombies. This breaks once a service manager or shell jobs exist. |
| B-C4 | Shutdown is immediate and uncoordinated. | Any of `SIGTERM`, `SIGINT`, `SIGUSR1`, `SIGUSR2` calls `ropa_poweroff()` from `wait_for_child()`. It does `sync()` and `reboot(RB_POWER_OFF)` only. It does not stop children, signal them, unmount filesystems, or wait for them. | Data loss risk once a writable root or overlay exists. No clean service shutdown. |
| B-C5 | No device manager and no seat management. | Only devtmpfs. No udev/mdev, no logind, no module autoload, no hotplug. | No module loading on device add. Device nodes stay root-only. No user access to `/dev/dri` or `/dev/input`. |
| B-C6 | No user model. | Initramfs has no `/etc/passwd`, `/etc/group`, PAM, `login`, `su`, or `passwd`. The console shell is unauthenticated root. | No login, no session user, no privilege separation. Blocks Wayland compositor startup as a normal user. |
| B-C7 | Boot cmdline cannot be changed by a bootloader. | `CONFIG_CMDLINE_OVERRIDE=y` in `kernel/configs/ropos_desktop.config` (and in the prototype config). | RopaBoot, UKIs, and the boot menu cannot pass parameters (for example recovery or Private Mode). Must change before RopaBoot. |
| B-C8 | No recovery path if `/bin/sh` or the initramfs is broken. | Shell `fork`/`exec` failure loops with `_exit(127)`, then `Shell exited` and poweroff. Mount failures are only warnings. `/dev/console` open failure is not checked. | A broken image panics or powers off with no diagnostic shell. |

### 1.3 Non-critical findings

| ID | Finding |
|---|---|
| B-N1 | `/tmp` and `/dev/shm` are created with mode 0755, not 1777. Non-root processes cannot use them. `/proc`, `/sys`, `/run` are mounted without `nosuid`/`nodev`/`noexec` hardening. |
| B-N2 | The console shell has no controlling TTY. `ropa-init` does not call `setsid()` or `TIOCSCTTY`. Job control, Ctrl-C, and terminal signals do not work. |
| B-N3 | `run_network_setup()` has no global timeout around `ropos-net.sh`. DHCP is bounded by `-t 5 -T 2`, and each check has its own timeout, but a slow DNS server can delay the console shell. |
| B-N4 | `ropos-net.sh` runs as root in the PID 1 context. The environment is mostly clean, and the path is fixed, but the main boot flow has no service isolation. |
| B-N5 | `ropa-init` checks `g_poweroff` after `fork()`, so a signal during the pause can leave a newly forked shell unreaped before poweroff. |
| B-N6 | There is no ACPI power-button handling, no Ctrl-Alt-Del policy, and no `utmp`/`wtmp`. |
| B-N7 | `sleep(1)` before the shell is a fixed race workaround for serial tests. It is harmless but not a real fix. |
| B-N8 | Kernel config has no `CONFIG_IKCONFIG` or `CONFIG_IKHEADERS`; checking the effective config on the target needs the build .config. |
| B-N9 | The initramfs `cpio` and kernel image are still not bit-for-bit reproducible (mtimes, UTS timestamp, ISO dates). |

---

## 2. Networking review

Files reviewed: `init/ropos-net.sh`, `init/udhcpc.script`,
`scripts/build-desktop-test.sh`, `scripts/test-desktop-boot.sh`,
`docs/DESKTOP-KERNEL-TEST.md` sections 10–11.

### 2.1 Validated behavior

- Interface detection, driver-bound check, DHCP lease, route, DNS from DHCP
  option 6, gateway ICMP, and HTTP GET all passed in QEMU user-mode networking.
- Failure paths pass: no interface and no DHCP server both print explicit
  FAIL/SKIPPED markers and continue to the console shell. The no-DHCP wait
  adds about 10 s.
- No static DNS server is configured. DNS comes only from DHCP option 6.
- `udhcpc` retry behavior is bounded: `-n -q -t 5 -T 2` gives at most five
  discover attempts, 2 s apart, then exit.

### 2.2 Critical findings

| ID | Finding | Effect |
|---|---|---|
| N-C1 | No lease renewal and no link-loss handling. `udhcpc -q` exits right after the lease is bound. No daemon renews the lease or deconfigures the address. | After the lease time (for example 1 hour on a home router), the address expires and the network stops. Not acceptable for the desktop. |
| N-C2 | No hotplug or late NIC support. The script runs once at boot, before udev or module loading exists. | USB NICs, Wi-Fi, or NICs that probe late are never configured. |
| N-C3 | Network settings live in one root shell script with no service supervision. | No restart on failure, no state reporting, no integration with desktop network UI. Must move to systemd-networkd or NetworkManager in Stage 3.2. |

### 2.3 Non-critical findings

| ID | Finding |
|---|---|
| N-N1 | Lease data is not fully validated in `udhcpc.script`. `ip`, `subnet`, `router`, `dns`, `domain`, and `serverid` are written to `/etc/resolv.conf` and `/run/udhcpc.<iface>.info` as received. The `domain` string can contain a newline and inject extra lines into `resolv.conf` or the info file. `for gw in $router` and `for ns in $dns` use unquoted word splitting. This is not command execution, but it is configuration injection from an untrusted DHCP server. |
| N-N2 | `ropos-net.sh` validates only `ip` with `*[!0-9.]*`. Values like `1.2.3.4.5` pass the check (the kernel then rejects them). Subnet, router, DNS, and domain are not validated. |
| N-N3 | `route del default` removes any default route without `dev "$IFACE"`. Adding several DHCP routers uses `|| exit 1`, so a second router can make the event script fail after the first route is installed. `deconfig` does not remove the route or clear `resolv.conf`. |
| N-N4 | Interface selection prefers `eth0`, else the first interface that is not `lo` or a tunnel. It does not skip bridges, bonds, VPN, `veth`, or `docker` names, and it does not check carrier state (`operstate`/`carrier`). A NIC without a cable still waits the full DHCP timeout. |
| N-N5 | The pid file `/run/udhcpc.<iface>.pid` stays after `-q` exit (stale PID). |
| N-N6 | DHCP hostname option is hard-coded `ropos` (`-x hostname:ropos`) and does not use `/etc/hostname`. |
| N-N7 | The DNS check trusts BusyBox `awk` parsing of `nslookup` output. The HTTP check accepts `wget` exit code 0 and does not check response content. Both depend on external `example.com`. |
| N-N8 | `resolv.conf` is written directly into `/etc`. On a read-only root or with systemd-resolved this file must move to a managed location (for example `/run/systemd/resolve/stub-resolv.conf`). |
| N-N9 | The `wget -q` call sends all output to a log that is then empty, so a failed HTTP request can lose its diagnostic message. |
| N-N10 | `test-desktop-boot.sh` does not check `ROPAOS_NET_RESULT=OK` directly; it checks the individual layers. That is acceptable today but should be tightened. |
| N-N11 | DHCP is not authenticated, DNS is plaintext UDP, and no firewall rules are loaded. QEMU user-mode NAT currently limits exposure. A real network needs nftables default-deny and DoT. |
| N-N12 | `ropos-net.sh` runs on every boot; there is no user setting to disable automatic DHCP. |

---

## 3. Graphics readiness

Evidence: desktop kernel config, QEMU serial log, ISO contents check.
All statements about hardware remain untested.

| Capability | State | Evidence / gap |
|---|---|---|
| DRM/KMS kernel core | **Ready in kernel** | `CONFIG_DRM=y`, `CONFIG_DRM_KMS_HELPER=y`, `CONFIG_DRM_FBDEV_EMULATION=y`. |
| virtio-gpu (QEMU) | **Ready in kernel** | Log: `Initialized virtio_gpu 0.1.0 ... on minor 0`, `fb0: virtio_gpudrmfb`. VirtGL/3D is off (`-virgl`); software rendering only. |
| SimpleDRM early framebuffer | **Ready in kernel** | Log: `Initialized simpledrm 1.0.0 ... on minor 1`, `fb1: simpledrmdrmfb`. |
| amdgpu (RX 6600) | **Not ready** | Module is built (`amdgpu.ko`) but is not in the ISO. Firmware is not present. No hardware test. |
| `/dev/dri` device management | **Not ready** | devtmpfs only. No udev, no logind ACLs, no render node policy. No userspace test has opened `/dev/dri`. |
| Wayland compositor startup | **Not ready** | No Wayland libraries, no Smithay, no Rust toolchain in the image, no DRM userspace. |
| GPU firmware installation | **Not ready** | No `linux-firmware`, no `/lib/firmware`, no firmware loader userspace helper needed for amdgpu. |
| Mesa / Vulkan / EGL / GBM | **Not ready** | None built or shipped. No libdrm. |
| Input: kernel | **Partly ready** | Kernel detects PS/2 and USB HID keyboard/mouse; `CONFIG_INPUT_EVDEV=y`, `CONFIG_USB_HID=y`, `CONFIG_HID_GENERIC=y`, `CONFIG_USB_XHCI_HCD=y`. |
| Input: userspace | **Not ready** | No libinput, no libxkbcommon, no udev, no keymap data, no seat. Input events are not read by any process. |
| Display output test | **Not tested** | `test-desktop-boot.sh` uses `-display none`. Only kernel DRM registration is observed, not pixels. |
| Audio | **Not ready** | `snd-hda-intel`/`snd-usb-audio` are modules, not shipped. No ALSA, no PipeWire. Optional for first compositor; needed before a usable desktop. |

Extra graphics findings:

- G-N1: Both `virtio_gpu` (card0/fb0) and `simpledrm` (card1/fb1) stay
  registered in QEMU. Userspace must pick the device carefully, or the
  kernel/initramfs must unregister simpledrm when a native driver binds.
- G-N2: `CONFIG_DRM_VIRTIO_GPU_KMS=y` gives KMS only. No 3D acceleration in
  QEMU with the current test setup. Mesa llvmpipe can render in software for
  compositor tests.
- G-N3: The desktop config has `CONFIG_MOUSE_USB=m` while USB HID is
  built-in. USB mice work through `usbhid`/`hid-generic`; the legacy
  `usbmouse` module is not needed for normal HID mice.
- G-N4: `ropos_desktop.config` enables `CONFIG_SECURITY_APPARMOR=y` and
  `CONFIG_SECCOMP=y`, but no policy or sandbox profile exists yet.

---

## 4. Userspace foundation

### 4.1 Essential for the first graphical live session

| Component | Why it is essential | Milestone |
|---|---|---|
| RopaOS base runtime (glibc, libgcc, dynamic loader) | Real userspace binaries need a C runtime and dynamic linker. The prototype only has a static init and static BusyBox. | A |
| Read-only root image (squashfs) + tmpfs overlay + `switch_root` | Moves from initramfs-only boot to a real root with `/usr`, services, and state. | A |
| `systemd` (PID 1), `journald` | Service supervision, dependencies, sandboxing, clean shutdown. ADR-0007. | A |
| `udev` (in systemd) + `kmod` | Device nodes, module autoload, hotplug, permissions, uevent handling. | A/B |
| Kernel modules + `linux-firmware` (amdgpu subset) + AMD microcode | amdgpu cannot initialize the RX 6600 without firmware. | A/B |
| `systemd-logind` | Seat management, DRM master and device ACLs for unprivileged compositor and input. | A/B |
| D-Bus (system and session bus) | logind and desktop services need it. | A |
| `systemd-networkd` + `systemd-resolved` (or NetworkManager) | DHCP renewal, link changes, DNS from DHCP, no static DNS. | A |
| `libdrm` | Userspace DRM/KMS API. | B |
| Mesa (`libgbm`, EGL, GLES; RADV/RadeonSI drivers, llvmpipe for QEMU) | Buffer allocation and rendering for compositor and apps. | B/C |
| `libinput`, `libxkbcommon`, `xkeyboard-config` | Keyboard, mouse, touchpad, keymap handling. | B |
| Wayland (`libwayland`, `wayland-protocols`, scanner) | Display protocol. | C |
| Rust toolchain (pinned rustc/cargo, vendored crates) | Builds the compositor and Rust services. Must be recorded in `DEPENDENCIES.md`. | C |
| Smithay | Wayland compositor framework. ADR-0003. | C |
| `wlr-layer-shell` protocol XML | Shell and dock are layer-shell clients. | C/D |
| Font stack: FreeType, HarfBuzz, fontconfig, one open font (for example Inter, OFL) | Text display in shell and dock. | D |
| Qt 6 (Core, Gui, Qml, Quick, Wayland platform plugin) | Shell/dock UI. ADR-0003. | D |
| User database + PAM (shadow, linux-pam) | Login, password verification, user session. | F |

### 4.2 Optional or later

| Component | When | Note |
|---|---|---|
| Vulkan loader + RADV | After first GLES/EGL compositor works | Needed for games and Vulkan apps, not for first bring-up. |
| XWayland | Before Wine/legacy X11 apps | Not needed for the first graphical shell. |
| PipeWire + WirePlumber + ALSA-lib | Before audio features | Needed for a complete desktop; defer from C to F/G. |
| Text input / IME (for example Fcitx 5 or IBus) | After shell/dock | CJK input support is a product requirement later. |
| `polkit` | With login and system services | Needed for privileged desktop actions. |
| Portal services (xdg-desktop-portal) | With sandboxed apps | Needed for Flatpak and file pickers. |
| `gamescope`, MangoHud | Gaming stage | Not part of first desktop ISO. |
| NetworkManager, Wi-Fi (`wpa_supplicant`), Bluetooth (`BlueZ`) | After first graphical ISO | systemd-networkd covers Ethernet DHCP for Stage 3.2. |
| `chrony` (NTP) | Before HTTPS use | Clock must be correct for certificates. Add in A or G. |
| Secure Boot, dm-verity, signed images | Stage 7/later | Not part of Stage 3.2. |

---

## 5. Security and reliability review

Observed, not inferred:

- The console shell is root without authentication. Anyone with serial or
  physical console access has full control. There is no getty or login.
- All boot scripts run as root with no sandbox, no capabilities drop, and no
  service hardening.
- DHCP configuration data is untrusted input. It is validated only partly
  (see N-N1, N-N2).
- No firewall rules are loaded. No service listens on the network today
  (only the DHCP client), so current network exposure is low.
- No signature verification for the running system: kernel tarball SHA-256
  is pinned and matches kernel.org, but the GPG signature file is not
  verified. BusyBox comes from the WSL bootstrap package. No module, rootfs,
  or boot signature. Secure Boot is untested.
- Dependencies are not yet built by RopaOS. Only static `ropa-init` and the
  initramfs are assembled locally. All other binaries are host bootstrap
  packages.
- No time sync, no `/etc/machine-id`, no entropy seed file, no `/etc/fstab`.
- Shutdown risks: immediate poweroff, no child stop, no unmount, no service
  stop (B-C4). Boot risks: no recovery shell, unchecked console open,
  kernel cmdline override (B-C7, B-C8).
- Test blind spots: `-display none` hides graphics output. External
  `example.com` makes the network test depend on the internet. Only
  QEMU user-mode virtio-net is tested. No physical NIC, Wi-Fi, USB, or
  hardware GPU test exists.
- The review makes no security claims for features that have not been
  implemented or tested.

---

## 6. Stage 3.2 implementation plan — first graphical desktop

Order: A → B → C → D → E → F → G. Each milestone ends with:
build passes, focused QEMU test passes, docs (`ROADMAP.md`, `CHANGELOG.md`,
relevant architecture files) updated, Git commit created. Do not start a
milestone before the previous acceptance criteria are met.

Cross-cutting rules:

- Pin every new upstream component in `architecture/DEPENDENCIES.md` (URL,
  version, SHA-256, GPG when available, licence) before building it.
- Keep the minimal prototype ISO and its test working until G replaces it.
- Record real test output. Do not mark hardware supported without a hardware
  test.
- Keep all builds, sources, artifacts, and logs local.

### Milestone A — Graphical userspace bootstrap

Goal: Boot from the built-in initramfs into a real read-only root image with
systemd as PID 1, udev, modules/firmware, and DHCP/DNS as services.

Files and components:

- `init/ropa-init.c`: add general child reaping (`SIGCHLD` + `waitpid(-1,
  WNOHANG)`), ordered shutdown (SIGTERM children, wait, sync, unmount),
  console TTY session, `/tmp` and `/dev/shm` mode 1777, mount hardening.
- `scripts/build-desktop-test.sh` (or a new `scripts/build-rootfs.sh`):
  build a squashfs root image, include `modules/` (`modules_install`),
  firmware files, and a tmpfs-overlay boot flow.
- `system/` (new): systemd units, `ropos-overlay.service`,
  `system.conf`/`logind.conf` minimal config, `sysusers.d`/`tmpfiles.d`,
  `networkd` `.network` file (DHCP, `UseDNS=yes`), `resolved.conf` with DNS
  from DHCP only.
- `manifests/sources.lock` (new): pinned base runtime, systemd, kmod, D-Bus,
  systemd dependencies.
- `init/ropos-net.sh` + `udhcpc.script`: retire from boot path once
  systemd-networkd works; keep the failure-path test concept as networkd
  link/lease checks.
- Kernel config: replace `CONFIG_CMDLINE_OVERRIDE` with extendable cmdline
  only when RopaBoot lands; for A keep the built-in cmdline but record the
  RopaBoot change. Add `CONFIG_SQUASHFS_XZ=y` (already set) and
  `CONFIG_FW_LOADER_COMPRESS` only if compressed firmware is used.

Dependencies: base runtime toolchain, systemd (meson/ninja build deps),
kmod, D-Bus, squashfs-tools, linux-firmware (amdgpu subset), systemd-networkd,
systemd-resolved.

Implementation order:

1. `ropa-init`: reaping, TTY, permissions, shutdown; keep the prototype
   initramfs path working.
2. Base root image assembly with glibc, BusyBox or coreutils, systemd,
   kmod, D-Bus, networkd/resolved; QEMU boot with `switch_root` and serial
   getty.
3. Install kernel modules and amdgpu firmware into the root image; verify
   `modprobe`/autoload in QEMU (virtio modules, loop, etc.).
4. Move DHCP/DNS to systemd-networkd/resolved; verify DNS only from DHCP
   option 6 and lease renewal (watch a short lease renew in QEMU).
5. Failure paths: missing root image, failed switch_root, no DHCP link.

Test procedure:

- `scripts/test-desktop-boot.sh`: boot QEMU, check serial markers:
  `ROPA_INIT_SWITCH_ROOT`, `systemd` PID 1 (`systemctl is-system-running`),
  udev active, module loaded from root image, DHCP lease via networkd,
  DNS `example.com` resolves via resolved, reboot/poweroff exits cleanly.
- Keep `scripts/test-boot.sh` prototype regression passing.
- Failure-path run with `-nic none` and with no DHCP server.

Acceptance criteria:

- `switch_root` succeeds; systemd is PID 1; no zombies after a stress child
  test; `poweroff` cleanly stops services and exits QEMU 0.
- Kernel modules load from the image; `amdgpu.ko` and AMD firmware are
  present in the image; amdgpu hardware load is not claimed (untested).
- Non-root user can read/write `/tmp` and `/dev/shm`.
- Network comes up by service with DHCP DNS and renews a short lease.
- Prototype ISO and known-good copy unchanged; desktop test passes.

### Milestone B — DRM and input access

Goal: An unprivileged test process can use DRM/KMS and input devices through
logind and udev.

Files and components:

- `libdrm`, `libinput`, `libxkbcommon`, `xkeyboard-config`.
- Mesa with llvmpipe/softpipe (QEMU) and RADV/RadeonSI (AMD) plus libgbm/EGL.
- udev rules and logind seat configuration; a test user.
- `tests/tools/drm-probe.c` or Rust tool: open card/render node, list
  connectors/modes, do a dumb-buffer modeset; exit code and markers.
- `tests/tools/input-probe.c`: open event devices, print key/button events.

Dependencies: Milestone A, logind running with active seat.

Implementation order:

1. Create test user and seat; verify logind grants ACLs on `/dev/dri/card*`
   and `/dev/input/event*` to the active session.
2. Build libdrm and the DRM probe; run as the user in QEMU (virtio-gpu).
3. Build Mesa (llvmpipe first) + libgbm/EGL; verify GBM buffer allocation.
4. Build libinput/libxkbcommon; run input probe with QEMU-injected key and
   pointer events.
5. Build AMD Mesa driver and verify module presence; physical RX 6600 test
   stays separate and recorded as untested until run.

Test procedure:

- QEMU with virtio-gpu and a graphical display backend (VNC localhost or
  QMP screendump) to verify modeset output.
- Run DRM probe as non-root via logind session; run input probe and inject
  QEMU key events.
- Repeated boot test for udev node creation order (card0/card1, simpledrm).

Acceptance criteria:

- Non-root probe opens `/dev/dri/card*` and `/dev/dri/renderD128` without
  privilege errors.
- Modeset succeeds and a test pattern is visible in a QEMU screenshot or
  pixel check.
- Non-root input probe receives keyboard and mouse events from QEMU.
- No manual chmod/chown is needed; logind/udev does it.
- Mesa/EGL render test (offscreen or GBM) passes.

### Milestone C — Smithay compositor

Goal: Ropa Compositor starts as a non-root user, takes DRM master, renders,
and accepts input.

Files and components:

- `desktop/compositor/` (new Rust crate): Smithay backend (DRM/GBM + libinput
  + udev seat), EGL/GLES renderer, `xdg-shell`, `wl_output`, layer-shell,
  logging to journald, graceful exit.
- Pinned Rust toolchain and vendored crate dependencies (recorded in
  `DEPENDENCIES.md`); `wayland-protocols`, `wlr-layer-shell` XML.
- A minimal test client for protocol and render checks.

Dependencies: Milestone B, Rust toolchain, Wayland libraries, EGL/GBM.

Implementation order:

1. Rust toolchain and offline crate vendor set; `cargo fmt --check`,
   `cargo clippy -- -D warnings`.
2. Minimal DRM backend + libinput seat: modeset clear color, print input
   events, exit on SIGTERM.
3. EGL/GLES renderer path; Wayland socket and socket permissions;
   `xdg-shell` and layer-shell implementations.
4. Test client creates a surface; screenshot or pixel check confirms output.
5. Session entry point (`systemd --user` service or console starter) and
   log markers.

Test procedure:

- Unit tests for protocol/state logic; `cargo test`.
- QEMU graphical test with virtio-gpu (software rendering), QMP screendump
  or VNC screenshot, injected input events.
- Run as non-root through logind seat; verify clean exit and no leaked
  file descriptors/DRM master.

Acceptance criteria:

- Compositor starts as the session user, takes DRM master, renders a
  visible frame (screenshot verified), and dispatches keyboard/mouse input.
- `cargo fmt --check` and `cargo clippy -- -D warnings` pass.
- Clean shutdown releases DRM master; system journal has no errors.
- `ROPA_COMPOSITOR_READY` marker in the test log.

### Milestone D — Ropa Shell

Goal: Shell UI starts as a Wayland layer-shell client and shows a panel.

Files and components:

- `desktop/shell/` (new Qt 6/QML app): top panel with clock, workspace
  indicator, quick-settings button placeholder.
- Qt 6 (Core, Gui, Qml, Quick, Wayland QPA) with layer-shell support (small
  C++ helper or QML plugin if Qt lacks native layer-shell).
- Font stack: FreeType, HarfBuzz, fontconfig, one open font (OFL).
- Design tokens file (black/red palette from `architecture/ARCHITECTURE.md`
  §3.7) shared with the dock.

Dependencies: Milestone C, Qt 6, font stack.

Implementation order:

1. Font stack and a minimal Qt Wayland client test.
2. Layer-shell bridge; panel surface on the top layer.
3. Clock and basic panel layout; QML unit/smoke test.
4. Start shell only after compositor socket is ready; restart on crash is
   handled by the session unit (documented policy).

Test procedure:

- QML tests for panel state.
- QEMU screenshot check for the panel (pixel/text presence).
- Verify layer ordering and exclusive zone in compositor logs.

Acceptance criteria:

- Shell renders a top panel as a non-root client with readable text.
- No crash on compositor start, session stop, or missing tray data.
- Screenshot check passes in QEMU; no Qt warnings in journal.

### Milestone E — Ropa Dock

Goal: Centered dock with Liquid Glass styling starts as a layer-shell client.

Files and components:

- `desktop/dock/` (new Qt 6/QML app): centered bottom dock, pinned apps,
  running indicators, hover magnification, optional blur with solid
  fallback.
- Shared design tokens and icon set (original assets).
- Simple app-launch request path to the compositor.

Dependencies: Milestone C, D; compositor window-management state protocol.

Implementation order:

1. Dock window on the bottom layer with exclusive zone.
2. Pinned and running app model; test app launch request.
3. Visual styling with fallback when blur is unavailable.
4. Input handling: hover, click, context menu placeholder.

Test procedure:

- QML tests for dock model and layout.
- QEMU screenshot check for dock placement and appearance; injected
  pointer events for hover/click.
- Performance check: frame time with software rendering recorded honestly.

Acceptance criteria:

- Dock appears centered at the bottom, does not overlap the shell panel,
  and launches a test app through the compositor.
- No crash without a compositor blur capability (solid fallback works).
- Screenshot check passes; no leaked processes after session exit.

### Milestone F — Login and session management

Goal: Boot to a login screen, start the graphical session as a normal user,
and return to login on logout.

Files and components:

- `linux-pam`, `shadow`, base user tools (`useradd`, `passwd`),
  `/etc/passwd`, `/etc/group`, `/etc/shadow`.
- `desktop/greeter/` (Ropa Greeter, Qt 6/QML or minimal greeter session).
- `ropas-session` (new): sets `XDG_RUNTIME_DIR`, imports environment,
  starts the user `systemd --user` instance, compositor, shell, dock.
- Logind session integration, `PAM` config, greeter systemd unit (or
  getty-based autologin for the first test).
- Lock/unlock and logout flow; console root shell removed or restricted.

Dependencies: Milestones C, D, E; systemd-logind, PAM, D-Bus session bus.

Implementation order:

1. User database and PAM; console `getty` login for a test user.
2. `systemd --user` session unit and `ropas-session`; replace console
   getty with graphical session start for the test user.
3. Ropa Greeter UI and PAM authentication; start user session after login.
4. Logout returns to greeter; lock/unlock; handle failed login with delay.
5. Remove unauthenticated root shell from the normal boot path; keep a
   documented recovery entry.

Test procedure:

- QEMU keyboard injection: wrong password rejected, correct password starts
  the session; logout returns to greeter.
- Verify session user UID is non-zero, compositor has DRM master via logind,
  no root-owned desktop processes.
- Poweroff during a session shuts down cleanly.

Acceptance criteria:

- No desktop process runs as root; login is required; logout is clean.
- Greeter and session start from systemd units and survive one restarted
  compositor/shell without reboot (policy documented).
- All session processes are stopped on logout; no zombies.

### Milestone G — First graphical Live ISO

Goal: One bootable ISO that reaches a graphical RopaOS session in QEMU,
with the existing test suite and honest limitations documented.

Files and components:

- `scripts/build-live-iso.sh` (new or evolution of desktop build): squashfs
  root, initramfs, kernel image, modules, firmware, ESP, ISO, manifest,
  SHA-256.
- Boot flow: read-only squashfs + tmpfs overlay; no automatic writes to
  internal disks; tmpfs home and state for the live session; optional
  persistence is out of scope for this milestone.
- `system/` units for the live session, networkd/resolved, chrony (time),
  nftables default-deny inbound firewall.
- Reproducibility pass: fixed `KBUILD_BUILD_TIMESTAMP`, deterministic
  cpio/squashfs timestamps, fixed ISO dates.
- Updated `ROADMAP.md`, `CHANGELOG.md`, `docs/DESKTOP-KERNEL-TEST.md`,
  `docs/DESKTOP-READINESS.md`, `architecture/DEPENDENCIES.md`.
- Extended `scripts/test-desktop-boot.sh`: graphical markers, screenshot or
  pixel check, disk-image-unchanged check, failure path without GPU.

Dependencies: Milestones A–F; squashfs-tools, chrony, nftables, complete
firmware/module manifest.

Implementation order:

1. Assemble live root image and boot to greeter in QEMU.
2. Add graphical test checks (screenshot/pixel), input check, clean logout
   and poweroff.
3. Add firewall, time sync, disk-unchanged check.
4. Reproducibility fixes; rebuild twice; record hashes.
5. Keep the minimal prototype ISO and its passing test untouched; preserve
   a known-good desktop ISO copy.

Test procedure:

- Full QEMU/OVMF boot test under KVM with virtio-gpu,
  `-display vnc`/QMP screendump, injected keyboard/mouse.
- Verify no writes to the attached disk image (hash comparison before and
  after boot).
- Failure paths: no network, no GPU (simpledrm fallback), no DHCP server.
- Prototype regression `scripts/test-boot.sh`.

Acceptance criteria:

- ISO boots to the Ropa Greeter and into the Ropa desktop session in QEMU.
- Screenshot confirms shell panel and dock; input works; logout and poweroff
  are clean; attached disk image is unchanged.
- `git diff --check` passes; build manifest lists all components and hashes;
  docs and changelog updated; known-good ISO preserved.
- Remaining limitations (physical RX 6600, Wi-Fi, audio, XWayland, Vulkan
  apps, Secure Boot) are listed as not implemented/untested.

---

## 7. What this review could not verify

- Physical hardware: Ryzen 5 5600, RX 6600, NVMe, USB, audio, display
  output. No hardware boot test exists yet.
- amdgpu firmware load and GPU acceleration: the module is not shipped and
  QEMU cannot test amdgpu.
- Graphical output: all current tests use `-display none`; only kernel DRM
  registration is observed.
- DHCP lease renewal and link-loss behavior: not implemented and not tested.
- Real NICs, Wi-Fi, Bluetooth, audio devices, suspend/resume.
- Secure Boot, module signatures, image signatures, firewall rules (not
  implemented).
- Reproducible builds: current images are not bit-for-bit reproducible.
