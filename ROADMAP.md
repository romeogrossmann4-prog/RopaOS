# RopaOS Roadmap

Status legend: `done`, `in progress`, `planned`, `blocked`, `research`.

Current phase: **Stage 3 preparation — Desktop Kernel & Graphics Foundation** (Stage 2 baseline commit 63804d5)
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
| 2 | Bootable prototype: UEFI ISO, kernel, ropa-init, shell, QEMU boot | done — baseline commit 63804d5 (serial prototype) |
| 3 | Graphical foundation: desktop kernel, graphics stack, compositor, shell, dock, login | in progress — preparation (config, architecture, graphics plan) |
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
| Kernel source fetch with SHA-256 verification (Linux 6.18.68 longterm) | done — SHA-256 matches kernel.org `sha256sums.asc`; GPG check still to add |
| RopaOS kernel config fragment (`kernel/configs/ropos_proto.config`) | done |
| `ropa-init` PID 1 (mounts, hardware info, self-checks, shell smoke test, shell launch) | done (C prototype) |
| Built-in initramfs with BusyBox 1.37.0 (static, bootstrap package) | done |
| UEFI ISO generation (El Torito ESP, Linux EFI stub) | done — 25 MB ISO, SHA-256 file, build manifest |
| QEMU/OVMF boot test with serial log evidence | done — all 8 checks pass (`tests/results/prototype-qemu-boot-passing.log`) |
| Windows CMD / PowerShell / WSL Bash wrappers | done — `build-prototype.cmd`, `build-prototype.ps1`, `test-boot.cmd` and `test-boot.ps1` verified from CMD/PowerShell; `build-prototype.sh` and `test-boot.sh` verified in WSL |
| Alpha acceptance checklist and test record | done for boot; graphics part still open |

### Stage 2 notes and lessons

- Kernel networking is disabled in the prototype config (partial networking stack failed to link with `tinyconfig`); networking comes in Stage 4.
- The ISO boots the kernel directly as `EFI/BOOT/BOOTX64.EFI` (Linux EFI stub) with a built-in cmdline; there is no boot menu yet.
- ESP image: 24 MB FAT16. EDK2/OVMF rejects FAT32 below the FAT32 cluster minimum, and El Torito stores the boot image size in 16-bit 512-byte sectors (max 32 MB), so the ESP must stay small.
- OVMF pflash variable store must be on WSL-local storage (`/tmp`), not on `/mnt/c`.
- Test runs use `-serial file:` with stdin from `/dev/null`; the shell then gets EOF, exits, and `ropa-init` powers off by ACPI.
- Heavy build cache (kernel tree/objects) lives in WSL ext4 (`/root/.cache/ropos-build`); deliverables are in the project `build/`.

## Stage 3 preparation tasks — Desktop Kernel & Graphics Foundation

| Task | Status |
|---|---|
| Desktop kernel config (`kernel/configs/ropos_desktop.config`) | done — validated against x86_64_defconfig (merge + olddefconfig, no warnings) |
| AMD graphics stack plan (`docs/GRAPHICS-STACK.md`) | done |
| Desktop architecture (`architecture/desktop-architecture.md`) | done |
| Kernel config plan update (`docs/KERNEL-STAGE3.md`) | done |
| QEMU incremental test plan | done (documented; not yet executed) |
| Implement desktop kernel boot in QEMU | planned |
| Implement RopaBoot | planned |
| Implement Ropa Compositor | planned |

## Next milestones

### M2 — Alpha: First Boot (remaining)
- own `RopaBoot` UEFI boot manager with boot menu and cmdline passing (stage 3 start)
- kernel config for the desktop target: graphics (simpledrm/fbdev, amdgpu), input, USB, audio, NVMe, networking
- boot splash; text console on VGA + serial
- separate initramfs image; root on read-only squashfs inside ISO with tmpfs overlay
- GPG signature verification of kernel source in the build script
- `build-prototype.cmd` / `build-prototype.ps1` run successfully from CMD/PowerShell (done)

### M3 — Beta: Full Desktop
- Ropa Compositor (Wayland, Smithay): window management, snap layouts, workspaces, animations
- Ropa Shell: panel/dock with Liquid Glass, launcher, quick settings, notifications, clock, tray
- Ropa Greeter (login), settings daemon, theme engine (dark/light)
- Ropa File Manager, Task Manager, Terminal (tabs, split, search), Clipboard manager
- Ropa Virtual (QEMU/KVM), Ropa Connect (SSH/SFTP), Ropa Shield (scan + quarantine + firewall UI), Ropa Player (FFmpeg)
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
| Service manager: systemd from source vs own `ropad` | M2/M3 | ADR-0007 proposed: systemd from source; `ropa-init` stays initramfs PID 1 |
| Filesystem: btrfs vs ext4 for root | M4 | ADR-0008 proposed: btrfs subvolumes + snapshots |
| Compositor base: Smithay vs wlroots | M3 | ADR-0003: Smithay (Rust) |
| Boot manager implementation: Rust UEFI vs systemd-boot fork | M2 | planned own Rust `RopaBoot` |
| Project licence for original code | before public release | founders must choose |

## Known blockers and limits

- **Physical hardware tests**: the development host is the first test target. Until the ISO boots on the Ryzen 5 5600 / RX 6600 machine from USB, hardware support claims stay "untested".
- **Graphics bring-up**: the prototype has no framebuffer/VT/GPU drivers. The RX 6600 (RADV/Mesa, amdgpu) is the first GPU target for Stage 3.
- **Full kernel config build time**: the Stage 2 config is tiny; the desktop/gaming kernel is much larger and will take longer to build.
- **Secure Boot**: needs a key ceremony (PK/KEK/db), signing infrastructure and OVMF secboot tests with custom keys.
- **Kernel anti-cheat/DRM**: kernel-level Windows anti-cheat and some DRM will not work with Wine/Proton. Documented, not hidden.
- **Anonymity**: Private Mode uses Tor and network isolation but cannot protect against account-based identification.
- **Malware detection**: ClamAV/YARA integration is signature- and rule-based. No "100% protection" claims.
- **Build host**: WSL2 Ubuntu tools are bootstrap-only. The final RopaOS build system builds its own toolchain from pinned sources. WSL Ubuntu is not a RopaOS base.
- **BusyBox in prototype**: taken from the Ubuntu bootstrap package (`1:1.37.0-7ubuntu1`). Must be built from pinned upstream source (or replaced by own utilities) before any release.
