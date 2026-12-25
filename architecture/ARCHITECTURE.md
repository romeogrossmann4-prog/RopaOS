# RopaOS — Technical Architecture

Version 0.2 — updated 2026-12-25 (Stage 3.2 Milestone A source status)
Founders: Romeo and Paul. Slogan: **GAMING WITHOUT LIMITS.**

This document describes the complete RopaOS architecture. It states what is independently developed, what comes from upstream, how subsystems interact, and why the main decisions were made. Details of each decision are in [DECISIONS.md](DECISIONS.md). Components and licences are in [DEPENDENCIES.md](DEPENDENCIES.md). Risks are in [RISKS.md](RISKS.md).

---

## 1. Product requirements

1. Independent desktop operating system for gaming, productivity, privacy, security, development and daily use.
2. Delivered as one bootable UEFI ISO (`RopaOS.iso`, x86-64) with:
   - **Mode A — Full Live System**: complete graphical session from USB, never touches internal disks automatically, optional encrypted persistence.
   - **Mode B — Graphical Installer**: automatic or manual partitioning, UEFI/GPT/ESP, NVMe/SATA, optional LUKS2 encryption, user setup, verification.
3. Not based on an existing distribution: no inherited package repositories, root filesystem, release identity or default configuration.
4. Local-first: builds, artifacts, logs and data stay on the developer's computer. No cloud build. No telemetry by default.
5. Own identity: RopaOS branding, boot flow, desktop shell (Ropa Dock), installer, store, five core applications, security model, update model and recovery.

## 2. Kernel architecture: investigation and decision

Two options were compared before any code was written.

| Criterion | A. Upstream Linux kernel, independently configured and built | B. Fully custom kernel for RopaOS |
|---|---|---|
| Development complexity | Medium: kernel config, patches, drivers from upstream; team focuses on userspace | Very high: CPU, memory, scheduler, VFS, network, USB, GPU, audio drivers from zero |
| Hardware support | Very broad: AMD/Intel/NVIDIA GPUs, NVMe, SATA, USB, Wi-Fi, Bluetooth, audio, controllers | Near zero at start; years of driver work needed |
| GPU driver availability | `amdgpu` in kernel, Mesa RADV/RadeonSI/ANV in userspace, Vulkan works | No usable GPU acceleration without porting huge driver stacks |
| Gaming compatibility | Wine/Proton/DXVK/VKD3D-Proton/Steam require Linux syscalls and drivers; they work on Linux | Proton, Steam and Windows games cannot run without a Linux-compatible ABI and driver stack |
| Security | Mature hardening (KASLR, SELinux/AppArmor, Landlock, seccomp, lockdown, IMA, dm-verity) plus RopaOS hardening config | Unproven; every vulnerability class must be solved from scratch |
| Performance | Mature scheduler, IO, GPU and power management | Unknown; high risk of regressions |
| Maintainability | Stable longterm branch with security backports; RopaOS owns config and patches | Permanent large team required forever |
| Long-term cost | Manageable; work concentrates on product value | Extremely high |

**Decision (ADR-0001): Option A.** RopaOS uses a directly sourced upstream Linux kernel longterm release (6.18.x, pinned to 6.18.68 for the prototype), built from source with a RopaOS-owned configuration and a RopaOS patch set, and signed with RopaOS keys for Secure Boot.
The B option (custom kernel) stays a **long-term research objective** (for example a unikernel for single-purpose services), not a product kernel. This is the only realistic way to provide working GPU acceleration and gaming in a first release.

The same reasoning applies to low-level primitives that are hard to get right: RopaOS integrates audited upstream cryptography, protocol and driver implementations instead of rewriting them. RopaOS's own work is the system architecture, integration, configuration, desktop environment, applications, build/release infrastructure, installer, security policy and user experience.

## 3. System overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│ Applications                                                            │
│ Ropa Store · Ropa Virtual · Ropa Terminal · Ropa Connect · Ropa Shield  │
│ Ropa Player · Ropa Task Manager · Ropa File Manager · Settings · Games │
│ Flatpak apps · Wine/Proton apps · native RopaOS apps                    │
├─────────────────────────────────────────────────────────────────────────┤
│ Ropa Desktop Environment                                                │
│ Ropa Compositor (Wayland, window mgmt, snap, workspaces, overview)      │
│ Ropa Shell + Ropa Dock (Liquid Glass UI, panel, quick settings,         │
│ notifications) · Ropa Greeter (login/lock) · ropa-session · portals     │
├─────────────────────────────────────────────────────────────────────────┤
│ Ropa System Services (systemd units, D-Bus)                             │
│ ropad (user/device services) · ropa-net (NM+firewall) · ropa-audio     │
│ ropa-update · ropa-driver · ropa-shieldd · ropa-polkit · ropa-log       │
│ upstream: systemd/udev · NetworkManager · PipeWire · BlueZ · chrony     │
├─────────────────────────────────────────────────────────────────────────┤
│ Runtime and security                                                    │
│ glibc · Qt 6 · Rust std · Mesa/Vulkan · XWayland · Wayland · Flatpak    │
│ LUKS2 · AppArmor + Landlock + seccomp · nftables · ClamAV/YARA          │
├─────────────────────────────────────────────────────────────────────────┤
│ Initramfs (own ropa-init)  →  upstream Linux 6.18 LTS (RopaOS config)   │
├─────────────────────────────────────────────────────────────────────────┤
│ RopaBoot (own UEFI boot manager, signed)  →  UEFI Secure Boot / GPT     │
└─────────────────────────────────────────────────────────────────────────┘
```

### 3.1 Boot chain (target 1.0)

1. **UEFI firmware** verifies `RopaBoot` against RopaOS keys enrolled in `db` (or the user's own keys).
2. **RopaBoot** (own UEFI application, Rust, `no_std`) reads the ESP, shows the RopaOS boot menu (RopaOS, RopaOS Private Mode, recovery, previous version), checks signatures of Unified Kernel Images (UKI: kernel + initramfs + cmdline), applies boot counting and starts the selected UKI. On failure it falls back to the previous working slot.
3. **UKI / kernel** boots with the RopaOS kernel config. Root is selected from the active A/B slot.
4. **`ropa-init`** (own PID 1 of the initramfs, Rust; prototype in C): mounts early filesystems, unlocks LUKS2 (passphrase, optional TPM), verifies root with dm-verity (read-only), mounts `/usr` read-only and `/var` state, then `switch_root` to the real root and starts systemd.
5. **systemd** (upstream, built by RopaOS) starts RopaOS units to `graphical.target`: udev, journald, NetworkManager, PipeWire, D-Bus, ropa services.
6. **Ropa Greeter** shows the login screen matched to the RopaOS identity. After login **ropa-session** sets up the user session (environment, portal, permissions), starts **Ropa Compositor**, then **Ropa Shell** and **Ropa Dock**.
7. Applications start as Wayland clients (Qt 6/QML), Flatpak apps in sandboxes, or Wine/Proton prefixes.

For the prototype (Stage 2): UEFI (OVMF) → Linux EFI stub (`BOOTX64.EFI` = bzImage) → built-in initramfs → `ropa-init` → BusyBox shell over the serial console. No boot manager, no graphics yet.

#### 3.1.1 Stage 3.1 reviewed state (2026-12-20, commit `c77e716`) — verified

The Stage 3.1 prototype boots straight into the initramfs: there is no root
filesystem, no root handoff, and no systemd. The desktop kernel initializes
DRM/KMS (`virtio_gpu` and `simpledrm` in QEMU), and the boot network script
obtains a DHCP lease and verifies route, DNS, gateway and HTTP through QEMU
user-mode networking. The boot test passed all 15 markers (2026-12-20).

The review in [`docs/DESKTOP-READINESS.md`](../docs/DESKTOP-READINESS.md) lists
the gaps that block the desktop: no root image or root handoff, kernel modules
and firmware not shipped in the ISO, PID 1 that reaps only one child and stops
without coordination, no udev/logind/user accounts/login, no graphical
userspace, boot-once DHCP with no renewal, and `CONFIG_CMDLINE_OVERRIDE=y`
blocking bootloader parameters. Stage 3.2 (milestones A–G) closes these gaps;
the plan is in the same document.

#### 3.1.2 Stage 3.2 Milestone A — implemented in source, not verified

Commit `7c494a4` adds the source for Milestone A. **It is not verified yet.**
The local build stopped during the LLVM build, so no SquashFS root image and no
`RopaOS-Desktop-A.iso` exist, and neither Milestone A test has been run.

Implemented in source:

- `ropa-init` rootfs mode (`-DROPA_ROOTFS=1`): mounts the SquashFS root image
  from the boot medium as a read-only lower layer, builds a tmpfs overlay under
  `/overlay`, moves `/dev`, `/proc` and `/sys`, pivots root and executes
  systemd as the final PID 1 (ADR-0007, ADR-0010). It reaps children with
  `SIGCHLD` and starts an emergency shell on root failure. The prototype
  initramfs-only path is unchanged.
- `scripts/build-rootfs.sh`: local cross toolchain (binutils 2.44, GCC 15.2.0,
  glibc 2.42), systemd 258.2, D-Bus, kmod, util-linux, graphics runtime
  libraries (Wayland, libdrm, Mesa llvmpipe/radeonsi, libinput, libxkbcommon,
  font stack, Inter font), kernel modules, AMDGPU Navi 23 firmware subset,
  source-built BusyBox, SquashFS image and live ISO.
- `manifests/desktop-rootfs-sources.lock`: 28 pinned sources with SHA-256.
- `system/rootfs/`: accounts with a locked root account, `os-release`,
  systemd units, networkd DHCP configuration, resolved with DNS from DHCP only,
  serial getty without autologin, and an in-image self-test service.
- `scripts/test-rootfs.sh` (host checks) and
  `scripts/test-desktop-rootfs-boot.sh` (QEMU/OVMF boot markers). Both are
  written but have not been run.

Detailed description: [`docs/ROOTFS.md`](../docs/ROOTFS.md).

Still future design in this stage: milestones B–G (DRM/input access, Smithay
compositor, Ropa Shell, Ropa Dock, login and session, first graphical Live
ISO). No compositor, shell, dock, Qt, login UI or graphical output exists.

### 3.2 Storage layout (installed system)

| Partition/subvolume | Format | Purpose |
|---|---|---|
| ESP (~1 GB) | FAT32 | `RopaBoot`, per-slot UKIs, boot counting state |
| Root slot A (`@root-a`) | btrfs, read-only snapshot | System image A (`/usr`, system defaults) |
| Root slot B (`@root-b`) | btrfs | System image B for A/B updates |
| State (`@var`) | btrfs, writable | `/var`, machine identity, Flatpak apps, logs |
| Home (`@home`) | btrfs, subvolumes per user | User data; per-user encryption option via systemd-homed/fscrypt later |
| Swap | zram (RAM) + optional encrypted swap file | Memory pressure |
| Recovery | separate small partition or ESP UKI | Recovery environment |

Optional **LUKS2** wraps the btrfs partition (LUKS2 + Argon2id). The ESP stays unencrypted by design.

### 3.3 Update architecture

- Updates are **complete signed system images**, not in-place package upgrades.
- **Ropa Update** (`ropa-updated`) downloads a signed manifest and image into the inactive slot, checks Ed25519 signature with the RopaOS release key, writes and fsyncs the slot, verifies its checksum, and writes a boot entry.
- On boot, `RopaBoot` increments a boot counter. A successful boot marks the slot good. After N failed boots, `RopaBoot` boots the previous slot again (automatic rollback).
- Security updates are a separate channel and can install without user interaction; feature updates require user consent.
- The last known working slot is never overwritten during an update.
- An update history and rollback action exist in Settings.

### 3.4 Package and application model

- **System**: immutable image delivered by Ropa Update. System components are installed only by image updates (reliable, verifiable, rollback-safe).
- **User applications**: native RopaOS packages (`.rpk`, signed, installed under `/var/lib/ropa/apps` with per-app sandbox profile) and **Flatpak** via Ropa Store.
- **Windows software**: Wine/Proton prefixes managed by **RopaCompat**; isolated per application; compatibility rating shown honestly.
- **Ropa Store** is one installation path, not the only one: users can install compatible packages from official vendor sites.

### 3.5 Security architecture (defence in depth)

| Layer | Mechanism |
|---|---|
| Firmware/boot | UEFI Secure Boot with RopaOS keys, signed RopaBoot + UKI, rollback protection (boot counter, TPM optional) |
| Storage | LUKS2 (Argon2id), dm-verity for read-only system image, encrypted swap, optional per-user encrypted home |
| Kernel | RopaOS hardening config, module signing, lockdown when Secure Boot is on, KASLR, LSM stacking |
| Services | systemd sandboxing (`ProtectSystem`, `PrivateTmp`, `NoNewPrivileges`, seccomp, capabilities), AppArmor profiles |
| Applications | Landlock + seccomp + bubblewrap sandbox, explicit permissions (files, network, devices) through Ropa permissions portal, Flatpak sandboxing |
| Network | nftables firewall (default deny inbound), DNS encryption (DoT) via systemd-resolved, per-app network permission, network kill switch, optional Tor routing in Private Mode |
| Malware | Ropa Shield daemon integrating ClamAV (signatures) + YARA (rules) + fanotify download/removable scanning + quarantine; honest limits |
| Integrity | Signed system image, IMA appraisal (planned), file-integrity monitor for critical config, audit logs |
| Privacy | No telemetry by default, no mandatory account, opt-in diagnostics, local-only data, transparent network activity view |

**Two security profiles:**

- **Ropa Security Mode** (normal persistent desktop): full gaming, apps, persistence with encryption and hardening.
- **Ropa Private Mode** (separate live boot entry): amnesia session (all user data in RAM/tmpfs, wiped at shutdown), Tor-first networking with kill switch, strict app permissions, optional encrypted persistence. It does not claim anonymity against account-based identification.

### 3.6 Graphics and gaming stack

- Kernel: `amdgpu` (first target: RX 6600 / RDNA2), `i915`/`xe` (Intel), `nouveau` + optional proprietary NVIDIA driver package (user-installed, signed and verified by Ropa Driver Manager).
- User space: Mesa (RADV, RadeonSI, ANV, lavapipe), Vulkan loader, libdrm, Wayland protocols, libinput.
- Compositor: **Ropa Compositor** in Rust on Smithay: windows, decorations, snap layouts, workspaces, overview, animations, multi-monitor, fractional scaling, variable refresh rate where available, layer-shell for shell UI. XWayland for legacy X11 apps and Wine.
- Compatibility: Wine (staging branch) / Proton, DXVK, VKD3D-Proton, Vulkan; FSync/NTSync where available. Kernel-level anti-cheat and some DRM are documented as unsupported.
- Gaming features: gaming mode session (gamescope upstream microcompositor), performance profiles (power-profiles-daemon style: gaming/performance/balanced/silent/power-save), FPS overlay (MangoHud integration), screen capture (PipeWire + ropa-recorder), game library manager, shader cache management, per-game profiles.

### 3.7 Desktop environment

- **Ropa Compositor** — Rust, Smithay. Own window manager logic.
- **Ropa Shell** — Qt 6/QML layer-shell clients: top bar/panel, workspace switcher, overview, quick settings, notification center, calendar, search (`Win+S`), clipboard UI (`Win+V`), widgets (`Win+W`), gaming overlay (`Win+G`), screenshot/recording (`Win+Shift+S`, `Win+Alt+R`).
- **Ropa Dock** — centered dock, Liquid Glass (blur, transparency, highlights, soft shadows, magnification on hover, running indicators, pinned/minimized, drag-and-drop, context menus, auto-hide, position configurable, tray, clock, volume/network/battery). It "resembles the macOS Dock in feel while keeping Windows-level usability" (product requirement), with original RopaOS assets and design tokens.
- **Design system**: black/red palette (`#080808`, `#101010`, `#181818`, `#222222`, `#E52535`, `#FF303F`, `#F2F2F2`, `#999999`), dark default, light alternative, typography hierarchy, glass blur used only where it helps (dock, menus, notifications, quick settings, floating toolbars) so performance and readability stay first.
- **Input shortcuts**: the full Windows-style shortcut set listed in the product specification, handled by a central `ropa-keys` daemon in the compositor with a configurable shortcut manager and conflict resolution.
- **Greeter**: `ropagreet` login/lock screen (user picker, password, session choice, avatar, optional future biometrics via fprintd).
- **Services**: notifications (`ropad-notify`), clipboard manager (`ropad-clip` with privacy mode, expiry, sensitive-app exclusion, optional encrypted storage), portals, settings daemon.

### 3.8 Hardware and drivers

- Automatic detection via udev + `ropad-hw` collecting CPU/GPU/NVMe/USB/audio/network/controller data into a hardware profile.
- **Ropa Driver Manager**: identifies hardware, checks available signed drivers/firmware from the RopaOS repository, installs, updates, rolls back, and reports diagnostics. Unsigned or incompatible packages are rejected.
- Firmware: Linux firmware package (upstream `linux-firmware`) filtered and verified; microcode updates for AMD/Intel at early boot.
- First physical target: Ryzen 5 5600, Radeon RX 6600, NVMe SSD. Untested hardware is listed as untested.

### 3.9 System services

Independently developed services: `ropa-init` (initramfs PID 1), `ropad` (core D-Bus service: device/hardware info, permissions, power integration), `ropa-session`, `ropad-notify`, `ropad-clip`, `ropad-shield` (security), `ropa-updated`, `ropa-driverd`, `ropa-stored`, `ropacompatd`, `ropagamed`.
Upstream services built from source and configured by RopaOS: systemd/udev/journald/logind, D-Bus, NetworkManager + wpa_supplicant, PipeWire + WirePlumber, BlueZ, chrony, systemd-resolved (or Unbound), cups (printing), fprintd (optional), Flatpak, XWayland.

Service rules: least privilege (each unit has its own user, capabilities, sandboxing), declared dependencies, no hidden background services, structured logs in journald.

### 3.10 Recovery

- Recovery boot entry/partition: boot repair (reinstall/repair RopaBoot), update rollback, filesystem check (btrfs scrub), disk diagnostics (smartctl), account recovery (+ password reset), configuration recovery (reset user defaults), system restore (select slot/snapshot), security diagnostics.
- Recovery environment is a small signed image with RopaOS tools and a minimal UI. It never auto-repairs without user confirmation.

## 4. Build and release architecture

- **100% local build** on the developer machine (WSL2 Ubuntu as bootstrap environment; later RopaOS can build itself in Ropa VM).
- **Source manifest** (`manifests/` planned, prototype uses `scripts/build-prototype.sh` constants): every component pins name, version, official URL, SHA-256, GPG verification when available, licence, build options.
- **Bootstrap stages**:
  1. Bootstrap toolchain (build tools from the host, used only to build the real toolchain).
  2. RopaOS toolchain: GCC + binutils + glibc (and later LLVM/Clang for Rust/C++ bits) built from source into `/tools`, recorded versions.
  3. Cross/self-hosted base system built with the RopaOS toolchain.
  4. Desktop, applications, services, kernel, initramfs.
  5. Rootfs image, Live ISO, installer assets, signed release metadata.
- **Reproducibility**: fixed versions, `SOURCE_DATE_EPOCH`, deterministic filesystem/ISO timestamps, recorded compiler versions and build logs, SHA-256 for every artifact.
- **Release artifacts**: `RopaOS.iso`, `RopaOS.iso.sha256`, `RopaOS.iso.sig`, build manifest, SBOM/component manifest, release notes, installation guide, compatibility list, known issues.
- **Prototype pipeline** (working today): `scripts/build-prototype.sh` verifies and unpacks the kernel, builds the kernel with the RopaOS config, compiles `ropa-init` statically, assembles the initramfs with static BusyBox, builds the UEFI ISO with an ESP (El Torito), and writes `RopaOS.iso` + `.sha256`.

## 5. Independent vs upstream work

| Subsystem | RopaOS (independent) | Upstream integration (built from source by RopaOS) |
|---|---|---|
| Boot | RopaBoot UEFI boot manager, boot menu, boot counting, signing policy | Linux EFI stub (prototype), edk2 OVMF for testing, UEFI specs |
| Kernel | RopaOS config, patches, hardening, module signing | Linux 6.18 LTS |
| Init | `ropa-init` (initramfs, early boot, unlock, switch_root, recovery shell) | systemd, udev, journald as service manager on the real root |
| Base | Root filesystem layout, build system, package manifest, toolchain configuration | GCC/binutils/glibc, BusyBox (prototype), coreutils alternatives |
| Graphics | Ropa Compositor, window management, shell, dock, login, theme, animations | Mesa, Vulkan loader, Wayland protocols, libinput, XWayland, Qt 6 |
| Desktop apps | All RopaOS applications and services | Qt 6, FFmpeg, QEMU, OpenSSH/libssh2, ClamAV, YARA, Flatpak |
| Compatibility | RopaCompat manager, profiles, UI, ratings | Wine, Proton, DXVK, VKD3D-Proton |
| Security | Security policy, Shield daemon/UI, permissions model, Private Mode, key management | LUKS2/cryptsetup, AppArmor, Landlock, seccomp, nftables, Tor, ClamAV, YARA, OpenSSL/libsodium |
| Updates | Ropa Update client/daemon, A/B layout, rollback logic, signing | btrfs-progs, Ed25519 via libsodium/OpenSSL |
| Installer | Ropa Installer UI + backend | QEMU/KVM (testing), parted/libfdisk/sgdisk equivalents |
| Store | Ropa Store UI/daemon, `.rpk` format, ratings | Flatpak, OSTree (if used by Flatpak) |
| Identity | Name, logo, palette, Liquid Glass design system, icons, boot animation, sounds, all UI text | — |

## 6. Repository layout (actual, and planned directories)

Actual directories in the repository:

```
architecture/      Architecture, ADRs, dependencies, risks, diagrams
docs/              Build guide, rootfs notes, readiness review, research, licensing
manifests/         Pinned source manifests (desktop-rootfs-sources.lock)
assets/branding/   Original logo and identity assets (ropos-mark.svg)
kernel/configs/    ropos_proto.config and ropos_desktop.config
init/              ropa-init (C prototype + rootfs mode), ropos-net.sh, udhcpc.script
scripts/           Build, QEMU, test scripts and Windows wrappers
tests/             Test overview and recorded test results
build/             Local build output and caches (not committed)
```

Planned directories (future design only, not present yet):

```
boot/              RopaBoot UEFI boot manager
desktop/           compositor, shell, dock, greeter, settings, notifications
applications/      ropa-virtual, ropa-terminal, ropa-connect, ropa-shield, ropa-player, ...
compatibility/     ropacompat
gaming/            profiles, overlays
networking/        firewall, DNS, Tor integration
security/          shield, permissions, keys
updates/           ropa-update
installer/         installer UI and backend
recovery/          recovery environment
packages/          package format and recipes
```

`system/rootfs/` exists now and holds the Stage 3.2 Milestone A runtime
configuration. The planned service directories above do not exist yet.

## 7. Testing strategy

1. **Unit tests** for each Rust/C++/C module.
2. **Build verification**: reproducible builds, checksum matches, signature verification.
3. **QEMU/OVMF boot tests**: UEFI boot, kernel boot, init, services, desktop session, installer dry-run on virtual disks, update + rollback, LUKS unlock, Secure Boot with RopaOS keys, Private Mode network isolation. Graphics tests use a graphical display backend (VNC localhost or QMP screendump) plus injected input; a `-display none` serial-only run does not verify visible output.
4. **Integration tests**: application install/remove, Windows compatibility, VM start/stop, media playback, scanning with EICAR test file (safe industry test string).
5. **Hardware tests** on the reference machine (Ryzen 5 5600, RX 6600, NVMe) and documented hardware list. Nothing is marked supported without a recorded test.
6. **Security review**: dependency audit, static analysis, permission audit, network leak test for kill switch, independent review before public security claims.

## 8. Release definitions

| Release | Definition |
|---|---|
| **Alpha — First Boot** | Independent build pipeline, UEFI boot, working kernel, basic init, QEMU compatibility, basic graphical environment |
| **Beta — Full Desktop** | Complete Ropa Shell, Liquid Glass Dock, dark/light mode, window management, Settings, Task Manager, File Manager, five core apps, Store, basic gaming compatibility |
| **RC — Complete System** | Live USB, graphical installer, driver manager, update system, security architecture, recovery, Windows compatibility, gaming integration, hardware testing |
| **1.0 — Public Release** | Fully bootable ISO with Live + installation modes, verified boot, persistent encrypted installation, working desktop, functional apps, automatic updates, documented hardware compatibility, tested security controls, complete documentation |

A release is not complete because the UI looks finished. It is complete when the listed functions are implemented and tested.

## 9. Hardware targets

- Architecture: x86-64, UEFI (CSM not required), GPT.
- Minimum: 4 GB RAM (Live), 2 cores, 16 GB storage, Vulkan-capable GPU for desktop acceleration (software fallback exists).
- Recommended entry: 8 GB RAM, SSD, Vulkan GPU.
- Preferred gaming: 16+ GB RAM, dedicated GPU, SSD/NVMe.
- First reference: AMD Ryzen 5 5600, AMD Radeon RX 6600 8 GB, 32 GB DDR4, 1 TB NVMe, Windows 11 host + WSL2 + QEMU for development.

## 10. Known limits and honest statements

- Wine/Proton cannot run kernel-level anti-cheat or all DRM-protected software. These need Windows.
- Secure Boot requires RopaOS keys to be enrolled; the ISO can also boot with Secure Boot off during development.
- Private Mode does not make the user anonymous to services with accounts, cookies or payment data. Tor is slow and not suitable for low-latency gaming.
- Malware detection is signature/rule/behaviour based; it cannot guarantee detection of all malware.
- KVM acceleration on the host requires virtualization; WSL2 exposes `/dev/kvm` on this machine, otherwise QEMU falls back to TCG (slow).
- Physical hardware compatibility is unknown until tested on that hardware.
