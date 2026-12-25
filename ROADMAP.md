# RopaOS Roadmap

Status legend:

- **Done** — implemented and verified with a recorded test.
- **Implemented, not verified** — source is committed, but the build or test has
  not been completed.
- **In progress** — work has started.
- **Planned** — design only.
- **Blocked** — cannot continue yet.

Current phase: **Stage 3.2 — First Graphical Desktop**
Last updated: 2026-12-25. Review baseline: commit `7c494a4`
(Stage 3.2 Milestone A source committed).

## Release definitions

| Release | Target |
|---|---|
| **Alpha — First Boot** | Independent build pipeline, UEFI boot, working kernel, basic init, QEMU compatible, basic graphical environment |
| **Beta — Full Desktop** | Ropa Shell, Liquid Glass Dock, dark/light mode, window management, Settings, Task Manager, File Manager, five core apps, Store, basic gaming compatibility |
| **RC — Complete System** | Live USB, graphical installer, driver manager, updates, security architecture, recovery, Windows compatibility, gaming integration, hardware tests |
| **1.0 — Public Release** | Verified boot, live + install modes, persistent install, secure storage, working desktop/apps/updates, documented hardware compatibility, tested security controls, full docs |

## Stages

| Stage | Content | Status |
|---|---|---|
| 1 | Environment inspection, research, architecture, plan, repository setup | Done |
| 2 | Bootable prototype: UEFI ISO, kernel, ropa-init, shell, QEMU boot | Done — verified 2026-12-19 (8/8) |
| 3 | Graphical foundation: desktop kernel, graphics stack, compositor, shell, dock, login | In progress — Stage 3.1 done and verified; Stage 3.2 in progress |
| 4 | Core system: users, File Manager, Settings, Task Manager, clipboard, notifications, network, audio, devices | Planned |
| 5 | Five core apps: Ropa Virtual, Terminal, Connect, Shield, Player | Planned |
| 6 | Gaming and compatibility: Ropa Store, packages, Wine/Proton, Steam, Vulkan, profiles | Planned |
| 7 | Security and privacy: Secure Boot, encryption, firewall, sandboxing, malware scan, Private Mode, Tor, signed updates | Planned |
| 8 | Installer, drivers, updates, recovery | Planned |
| 9 | Full testing: integration, boot, app, hardware, security, performance, update tests | Planned |
| 10 | Public release: RopaOS.iso, checksums, docs, compatibility list, known issues | Planned |

## Completed and verified

### Stage 2 — Bootable Prototype (verified 2026-12-19)

| Task | Status |
|---|---|
| Kernel source fetch with SHA-256 verification (Linux 6.18.68 longterm) | Done — SHA-256 matches kernel.org `sha256sums.asc`; GPG check still to add |
| RopaOS kernel config fragment (`kernel/configs/ropos_proto.config`) | Done |
| `ropa-init` PID 1 prototype (mounts, hardware info, self-checks, shell) | Done (C, static) |
| Built-in initramfs with static BusyBox 1.37.0 | Done |
| UEFI ISO generation (El Torito ESP, Linux EFI stub) | Done — 25 MB ISO, SHA-256 file, build manifest |
| QEMU/OVMF boot test with serial log evidence | Done — 8/8 checks (`tests/results/prototype-qemu-boot-passing.log`) |
| Windows CMD / PowerShell / WSL Bash wrappers | Done — all four wrappers verified |
| Reproducibility check | Done — `ropa-init` reproducible; kernel, initramfs, ESP and ISO not bit-for-bit reproducible yet |

### Stage 3.1 — Desktop kernel and network validation (verified 2026-12-20)

| Task | Status |
|---|---|
| Desktop kernel config (`kernel/configs/ropos_desktop.config`) | Done — validated against `x86_64_defconfig` |
| Desktop kernel boot in QEMU (DRM/KMS, virtio-gpu, simpledrm) | Done — commit `3c2eaf0` |
| virtio-net driver binding confirmed | Done — commit `a1e9b72` |
| Real network validation (DHCP, route, DNS, gateway, HTTP) | Done — commit `c77e716`, 15/15 markers pass |
| Final Stage 3.1 review and Stage 3.2 plan | Done — `docs/DESKTOP-READINESS.md` |

## Stage 3.2 — First Graphical Desktop

Plan and acceptance criteria: `docs/DESKTOP-READINESS.md` section 6.

| Milestone | Content | Status |
|---|---|---|
| A | Graphical userspace bootstrap: SquashFS root + tmpfs overlay + root handoff to systemd, systemd/udev/logind/journald/D-Bus, networkd/resolved with DHCP renewal, kmod, kernel modules and AMDGPU firmware, accounts with locked root, no unauthenticated root shell | **Implemented, not verified** — source committed in `7c494a4`; local build stopped during the LLVM build; no SquashFS or ISO produced yet; `scripts/test-rootfs.sh` and `scripts/test-desktop-rootfs-boot.sh` not yet run |
| B | DRM and input access: libdrm, Mesa (llvmpipe/radeonsi), GBM/EGL, libinput, libxkbcommon, logind seat ACLs, DRM and input probes | Planned (libraries are built by the Milestone A build script but no probes or seat tests exist yet) |
| C | Smithay compositor: Rust toolchain, Wayland, Smithay, DRM/EGL backend, xdg-shell + layer-shell | Planned |
| D | Ropa Shell: Qt 6/QML layer-shell panel, font stack, design tokens | Planned |
| E | Ropa Dock: centered dock, pinned/running apps, Liquid Glass fallback | Planned |
| F | Login and session management: PAM, users, Ropa Greeter, `ropas-session`, logout/lock | Planned |
| G | First graphical Live ISO: graphical QEMU test, firewall, NTP, reproducibility pass | Planned |

### Milestone A — source state

Committed files (commit `7c494a4`):

- `scripts/build-rootfs.sh`: builds a local cross toolchain, glibc base,
  systemd, D-Bus, kmod, graphics runtime libraries, kernel modules, firmware,
  initramfs, SquashFS root and live ISO.
- `init/ropa-init.c`: `-DROPA_ROOTFS=1` mode with SquashFS lower layer, tmpfs
  overlay, mount move, pivot and systemd handoff, signal-based child reaping,
  and an emergency shell on failure.
- `system/rootfs/`: accounts, `os-release`, fstab, systemd units and drop-ins,
  networkd/resolved configuration, self-test service and script.
- `manifests/desktop-rootfs-sources.lock`: 28 pinned sources with SHA-256.
- `scripts/test-rootfs.sh` and `scripts/test-desktop-rootfs-boot.sh`: host and
  QEMU checks.

Why Milestone A is **not** marked done:

- The local WSL build did not finish. Completed stages in the local cache:
  toolchain, base-libs, core-userspace and graphics-runtime. The build was
  interrupted during LLVM. BusyBox, initramfs, firmware, kernel, finalize,
  SquashFS and ISO stages did not run.
- No `build/rootfs-desktop-a.squashfs` and no
  `build/out/RopaOS-Desktop-A.iso` exist.
- Neither test script has been executed.

Milestone A becomes done only when the build completes, `test-rootfs.sh`
passes, `test-desktop-rootfs-boot.sh` passes, the documentation is updated and
the result is verified. No hardware or GPU acceleration is claimed by
Milestone A.

### Completed Stage 3.1 review findings (for reference)

The Stage 3.1 review at commit `c77e716` found these blocking issues; Milestone
A source addresses them, but the fixes are not verified until the build and
tests complete:

- No real root filesystem and no root handoff; the initramfs was the final root.
- Kernel modules and firmware were not in the desktop ISO.
- PID 1 reaped only one child and stopped without coordination.
- No udev, logind, user accounts or login; console shell was unauthenticated root.
- No graphical userspace.
- DHCP ran once with no renewal or hotplug, with partial lease validation.
- `CONFIG_CMDLINE_OVERRIDE=y` blocks RopaBoot/UKI parameters.

## Future desktop, installer, hardware, application and gaming milestones

### M2 — Alpha: First Boot (remaining after Stage 3.2)

- Own `RopaBoot` UEFI boot manager with menu, cmdline passing, boot counting.
- Switch `CONFIG_CMDLINE_OVERRIDE` to an extendable cmdline before RopaBoot.
- Boot splash and text console on VGA + serial.
- GPG signature verification of kernel source in the build script.
- Persistent installation layout and graphical installer (GPT, ESP, btrfs,
  LUKS2, bootloader, user setup, verification).
- Physical hardware validation on the reference machine (Ryzen 5 5600, RX 6600,
  NVMe) and USB boot.

### M3 — Beta: Full Desktop

- Ropa Compositor (Wayland, Smithay): window management, snap layouts,
  workspaces, animations.
- Ropa Shell and Ropa Dock with the Liquid Glass design system.
- Ropa Greeter login, `ropas-session`, settings and theme engine.
- Ropa File Manager, Task Manager, Terminal, Clipboard manager.
- Five core apps: Ropa Virtual, Connect, Shield, Player, plus Store.
- Native packages (`.rpk`) and Flatpak; Ropa Update A/B client.

### M4 — RC: Complete System

- Driver manager, signed A/B image updates and rollback, recovery environment.
- Secure Boot chain, LUKS2, dm-verity, firewall, Private Mode with Tor and kill
  switch, ClamAV/YARA integration.
- Windows compatibility manager (Wine/Proton/DXVK/VKD3D) and gaming profiles,
  performance modes, overlays and capture.
- QEMU test matrix and first physical hardware tests.

### M5 — 1.0 Public Release

- Reproducible ISO build, signed release, checksums, release notes.
- Documented compatibility list, known issues, security documentation.
- External security review before strong security claims.

## Hardware support status

- First reference target: AMD Ryzen 5 5600, Radeon RX 6600 8 GB, NVMe SSD.
- QEMU/OVMF virtual hardware is the only environment tested so far.
- No physical hardware is verified. All hardware support claims stay
  **untested** until a recorded hardware boot test exists.
- The RX 6600 (amdgpu + Mesa RADV/RadeonSI) is the first GPU target and is
  untested on hardware.

## Open decisions

| Topic | Needed by | Notes |
|---|---|---|
| Project licence for original RopaOS code | before public release | Founders must choose. Recommendation: MIT for original code, upstream licences preserved. See `docs/LICENSING.md`. |
| Filesystem: btrfs vs ext4 for root | M2/M4 | ADR-0008 proposed: btrfs subvolumes + snapshots |
| Compositor base: Smithay vs wlroots | M3 | ADR-0003: Smithay (Rust) |
| Boot manager implementation: Rust UEFI vs systemd-boot fork | M2 | Planned own Rust `RopaBoot` |
| Mailbox for security reports | before public release | Use GitHub private vulnerability reporting if enabled; verify before announcing |

## Known blockers and limits

- **Milestone A build time and resources**: the full local toolchain and
  userspace build is long and needs WSL2 with enough disk space and RAM.
- **Physical hardware untested**: no physical boot exists yet.
- **Graphics userspace**: only libraries are in the Milestone A build script.
  There is no compositor, no shell and no visible graphics output test.
- **Kernel anti-cheat/DRM**: kernel-level Windows anti-cheat and some DRM will
  not work with Wine/Proton. This is a documented limit.
- **Anonymity**: Private Mode uses Tor and network isolation but cannot protect
  against account-based identification.
- **Malware detection**: ClamAV/YARA is signature and rule based. No "100%
  protection" claims.
- **Reproducibility**: prototype images are not bit-for-bit reproducible yet.
- **Boot cmdline**: `CONFIG_CMDLINE_OVERRIDE=y` remains in both kernel configs
  until RopaBoot lands.
