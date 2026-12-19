# RopaOS Roadmap

Status legend: `done`, `in progress`, `planned`, `blocked`, `research`.

Current phase: **Stage 2 — Bootable Prototype** (started 2026-12-19)
Last updated: 2026-12-19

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
| 1 | Environment inspection, research, architecture, plan, repository setup | done |
| 2 | Bootable prototype: UEFI ISO, kernel, ropa-init, shell, QEMU boot | in progress — first boot verified |
| 3 | Graphical foundation: compositor, Ropa Shell, Dock, window management, login, dark/light | planned |
| 4 | Core system: users, File Manager, Settings, Task Manager, clipboard, notifications, network, audio, devices | planned |
| 5 | Five core apps: Ropa Virtual, Terminal, Connect, Shield, Player | planned |
| 6 | Gaming and compatibility: Ropa Store, packages, Wine/Proton, Steam, Vulkan, profiles | planned |
| 7 | Security and privacy: Secure Boot, encryption, firewall, sandboxing, malware scan, Private Mode, Tor, signed updates | planned |
| 8 | Installer, drivers, updates, recovery | planned |
| 9 | Full testing: integration, boot, app, hardware, security, performance, update tests | planned |
| 10 | Public release: RopaOS.iso, checksums, docs, compatibility list, known issues | planned |

## Stage 2 tasks — Bootable Prototype

| Task | Status |
|---|---|
| Kernel source fetch with SHA-256 + GPG verification (Linux 6.18.68 longterm) | in progress |
| RopaOS kernel config fragment (`kernel/configs/ropos_proto.config`) | in progress |
| `ropa-init` PID 1 (mounts, hardware info, selftest, shell launch) | in progress |
| Built-in initramfs with BusyBox (upstream, static) | in progress |
| UEFI ISO generation (El Torito ESP, Linux EFI stub) | in progress |
| QEMU/OVMF boot test with serial log evidence | in progress |
| Windows CMD / PowerShell / WSL Bash wrappers | planned |
| Alpha acceptance checklist and test record | planned |

## Next milestones

### M2 — Alpha: First Boot (target: end of Stage 2/3 start)
- own `RopaBoot` UEFI boot manager with boot menu and cmdline passing
- kernel boot log quiet + RopaOS boot splash (framebuffer/pixman, then Vulkan)
- separate initramfs image; root on squashfs inside ISO (read-only) + tmpfs overlay
- keyboard layout, 80x25 or better text console; basic graphics (FB + simple splash)

### M3 — Beta: Full Desktop
- Ropa Compositor (Wayland, Smithay): window management, snap layouts, workspaces, animations
- Ropa Shell: panel/dock with Liquid Glass, launcher, quick settings, notifications, clock, tray
- Ropa Greeter (login), settings daemon, theme engine (dark/light)
- Ropa File Manager, Task Manager, Terminal (tabs, split, search), Clipboard manager
- Ropa Virtual (QEMU/KVM), Ropa Connect (SSH/SFTP), Ropa Shield (scan + quarantine + firewall UI), Ropa Player (FFmpeg/libmpv)
- Ropa Store with native packages and Flatpak; Ropa Update A/B client

### M4 — RC: Complete System
- graphical installer (GPT, ESP, btrfs, LUKS2, bootloader, user setup, verification)
- Ropa Driver Manager, Ropa Update with signed A/B images and rollback
- Secure Boot chain, recovery environment, Private Mode with Tor + kill switch
- Windows compatibility manager (Wine/Proton/DXVK/VKD3D), gaming mode/profiles
- QEMU test matrix, first physical hardware tests (Ryzen 5 5600 + RX 6600 target)

### M5 — 1.0 Public Release
- reproducible ISO build, signed release, checksums, release notes
- documented compatibility list, known issues, security documentation
- external security review before strong security claims

## Open decisions

| Topic | Needed by | Notes |
|---|---|---|
| Service manager: systemd from source vs own `ropad` | M2 | ADR-0007 proposed: systemd from source; `ropa-init` stays initramfs PID 1 |
| Filesystem: btrfs vs ext4 for root | M4 | ADR-0008 proposed: btrfs subvolumes + snapshots |
| Compositor base: Smithay vs wlroots | M3 | ADR-0003: Smithay (Rust) |
| Boot manager implementation: Rust UEFI vs systemd-boot fork | M2 | planned own Rust `RopaBoot` |
| Project licence for original code | before public release | founders must choose |

## Known blockers and limits

- **Physical hardware tests**: the development host is the first test target. Until the ISO boots on the Ryzen 5 5600 / RX 6600 machine from USB, hardware support claims stay "untested".
- **Kernel feature build time**: full gaming/desktop kernel config (amdgpu, NVMe, USB, audio, input) is larger than the prototype config; expect longer builds and a larger ISO.
- **Secure Boot**: needs a key ceremony (PK/KEK/db), signing infrastructure and OVMF test with custom keys. Cannot be done with vendor keys.
- **Kernel anti-cheat/DRM**: kernel-level Windows anti-cheat and some DRM will not work with Wine/Proton. This will be documented, not hidden.
- **Anonymity**: Private Mode uses Tor and network isolation but cannot protect against account-based identification.
- **Malware detection**: ClamAV/YARA integration is signature- and rule-based. No "100% protection" claims.
- **Build host**: WSL2 build tools are installed from Ubuntu repositories for bootstrapping only. The final RopaOS build system builds its own toolchain from pinned sources. The WSL Ubuntu installation is a build environment, not a RopaOS base.
