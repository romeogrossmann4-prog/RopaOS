# RopaOS Roadmap

Status legend: `done`, `in progress`, `planned`, `blocked`, `research`.

Current phase: **Stage 3.2 — First Graphical Desktop** (planning complete; implementation not started)
Last updated: 2026-12-20
Review baseline: commit `c77e716` (Stage 3.1 complete). Readiness review: [`docs/DESKTOP-READINESS.md`](docs/DESKTOP-READINESS.md).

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
| 3 | Graphical foundation: desktop kernel, graphics stack, compositor, shell, dock, login | in progress — Stage 3.1 done (desktop kernel + network validated in QEMU); Stage 3.2 planned |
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
| Implement desktop kernel boot in QEMU | done — Stage 3.1 (commit 3c2eaf0; virtio-net binding confirmed a1e9b72) |
| Real network validation (DHCP, route, DNS, gateway, HTTP) | done — Stage 3.1.2 (commit c77e716; see `docs/DESKTOP-KERNEL-TEST.md` sections 10–11) |
| Final Stage 3.1 review and desktop readiness plan | done — 2026-12-20 (`docs/DESKTOP-READINESS.md`) |
| Implement RopaBoot | planned |
| Implement Ropa Compositor | planned — Stage 3.2 C |

## Stage 3.2 tasks — First Graphical Desktop

Plan and acceptance criteria: [`docs/DESKTOP-READINESS.md`](docs/DESKTOP-READINESS.md) section 6. Do not start a milestone before the previous one is accepted.

| Milestone | Content | Status |
|---|---|---|
| A | Graphical userspace bootstrap: squashfs root + tmpfs overlay + `switch_root`, systemd/udev/logind, modules + amdgpu firmware, networkd/resolved DHCP with renewal, PID 1 reaping and clean shutdown | planned |
| B | DRM and input access: libdrm, Mesa (llvmpipe/RADV), GBM/EGL, libinput, libxkbcommon, logind seat ACLs, DRM and input probes | planned |
| C | Smithay compositor: Rust toolchain, Wayland, Smithay, DRM/EGL backend, xdg-shell + layer-shell | planned |
| D | Ropa Shell: Qt 6/QML layer-shell panel, font stack, design tokens | planned |
| E | Ropa Dock: centered dock, pinned/running apps, Liquid Glass fallback | planned |
| F | Login and session management: PAM, users, Ropa Greeter, `ropas-session`, logout/lock | planned |
| G | First graphical Live ISO: squashfs live image, graphical QEMU test, firewall, NTP, reproducibility pass | planned |

### Stage 3.1 review — blocking findings (2026-12-20)

- No real root filesystem and no `switch_root`; the initramfs is the final root.
- Kernel modules and firmware are not in the desktop ISO (`amdgpu.ko` and firmware are missing).
- PID 1 reaps only one child and stops without stopping or unmounting anything.
- No udev, no logind, no user accounts or login. The console shell runs as root without authentication.
- No graphical userspace (libdrm/GBM/EGL/Mesa, Wayland, Smithay, Rust, Qt 6, fonts, libinput).
- DHCP runs once at boot with no lease renewal, no hotplug, and partly unvalidated lease data.
- `CONFIG_CMDLINE_OVERRIDE=y` blocks RopaBoot/UKI parameters.

Full findings: `docs/DESKTOP-READINESS.md`.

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
| Service manager: systemd from source vs own `ropad` | Stage 3.2 A | ADR-0007 proposed: systemd from source; `ropa-init` stays initramfs PID 1. Review of 2026-12-20 recommends accepting it in Stage 3.2 A (`docs/DESKTOP-READINESS.md`). |
| Filesystem: btrfs vs ext4 for root | M4 | ADR-0008 proposed: btrfs subvolumes + snapshots |
| Compositor base: Smithay vs wlroots | M3 | ADR-0003: Smithay (Rust) |
| Boot manager implementation: Rust UEFI vs systemd-boot fork | M2 | planned own Rust `RopaBoot` |
| Project licence for original code | before public release | founders must choose |

## Known blockers and limits

- **Physical hardware tests**: the development host is the first test target. Until the ISO boots on the Ryzen 5 5600 / RX 6600 machine from USB, hardware support claims stay "untested".
- **Graphics bring-up**: the desktop kernel has DRM/KMS, SimpleDRM and virtio-gpu, and `amdgpu` is built as a module. Userspace graphics (libdrm, Mesa, Wayland, Smithay, Qt 6) and GPU firmware are not implemented or shipped yet. The RX 6600 (RADV/Mesa, amdgpu) is the first GPU target for Stage 3 and is untested.
- **Full kernel config build time**: the Stage 2 config is tiny; the desktop/gaming kernel is much larger and will take longer to build.
- **Secure Boot**: needs a key ceremony (PK/KEK/db), signing infrastructure and OVMF secboot tests with custom keys.
- **Kernel anti-cheat/DRM**: kernel-level Windows anti-cheat and some DRM will not work with Wine/Proton. Documented, not hidden.
- **Anonymity**: Private Mode uses Tor and network isolation but cannot protect against account-based identification.
- **Malware detection**: ClamAV/YARA integration is signature- and rule-based. No "100% protection" claims.
- **Build host**: WSL2 Ubuntu tools are bootstrap-only. The final RopaOS build system builds its own toolchain from pinned sources. WSL Ubuntu is not a RopaOS base.
- **BusyBox in prototype**: taken from the Ubuntu bootstrap package (`1:1.37.0-7ubuntu1`). Must be built from pinned upstream source (or replaced by own utilities) before any release.
