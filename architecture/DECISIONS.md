# RopaOS Architecture Decision Records (summary)

Format: ID, title, status, decision, reason, consequences.

## ADR-0001 — Kernel basis: upstream Linux longterm built from source
**Status:** Accepted (2026-12-19)
**Decision:** Use a pinned upstream Linux 6.18.x longterm kernel, fetched from kernel.org, verified, configured with RopaOS config, patched and built by RopaOS. Do not use a custom kernel for the product. Do not use any distribution kernel package or config.
**Reason:** Working GPU drivers (amdgpu/Mesa/Vulkan), gaming (Proton/Wine), hardware coverage and mature security are requirements. A custom kernel would block every one of these for years. See `ARCHITECTURE.md` §2.
**Consequences:** RopaOS must own kernel config, hardening, patch tracking, signing and CVE update process. A custom kernel remains a research item only.

## ADR-0002 — Independent build system with pinned, verified source manifest
**Status:** Accepted (2026-12-19)
**Decision:** RopaOS has its own scripted build pipeline (`scripts/`, later `ropabuild`) that downloads sources only from official upstream locations over HTTPS, verifies SHA-256 and GPG where available, builds locally, records toolchain versions and checksums, and produces reproducible artifacts. Bootstrap uses host/WSL tools only to build the real RopaOS toolchain.
**Reason:** No distribution base may be inherited; builds must be local, auditable and reproducible.
**Consequences:** Long initial toolchain build. Every dependency must be recorded in `DEPENDENCIES.md` (later `manifests/`).

## ADR-0003 — Desktop stack: Rust/Smithay Wayland compositor + Qt 6/QML shell and applications
**Status:** Accepted (2026-12-19)
**Decision:** Ropa Compositor and window manager are written in Rust on Smithay (Wayland). The shell, dock, greeter, installer UI and applications use Qt 6 / QML for UI and Rust/C++ for backends. XWayland is included for legacy X11 and Wine.
**Reason:** Smithay gives low-level control for a custom, high-performance compositor with animations and window management without writing Wayland protocol plumbing from zero. Qt 6/QML gives fast, themeable, accessible native UI and a large widget/rendering base with good performance for desktop apps. Rust avoids memory-safety bugs in privileged compositor code.
**Consequences:** Two main languages (Rust + C++/QML). Shared design tokens are delivered as QML style and Rust constants generated from one source later.

## ADR-0004 — Immutable root, btrfs, A/B image updates, signed and atomic
**Status:** Accepted (2026-12-19)
**Decision:** System root is an immutable btrfs subvolume (`/usr` read-only, dm-verity where possible) with two slots (A/B) and shared writable `@var` and `@home`. Updates write a complete signed image to the inactive slot, verify it and switch on reboot. `RopaBoot` counts boots and rolls back automatically after failures. LUKS2 is offered during installation.
**Reason:** Atomic updates, reliable rollback and integrity verification; never lose the last working system.
**Consequences:** System packages are not upgraded in place. System services and libraries must be image-built. User apps live in `/var` (native) or Flatpak.

## ADR-0005 — Packaging and Windows compatibility
**Status:** Accepted (2026-12-19)
**Decision:** System image updates for the OS. Native user apps as signed `.rpk` packages in sandboxed locations; Flatpak supported. Windows software runs through an integrated Wine/Proton stack (DXVK, VKD3D-Proton) managed by RopaCompat, with isolated prefixes and honest compatibility ratings. Proprietary apps are not bundled without a licence; Ropa Store obtains them from official sources where permitted.
**Reason:** Practical software availability without inheriting a distribution's repositories or violating licences; honest limits for anti-cheat/DRM.
**Consequences:** Need Flatpak/OSTree and Wine/Proton builds from source. Ropa Store needs a curated catalogue with licence metadata.

## ADR-0006 — Security: defence in depth using audited upstream primitives
**Status:** Accepted (2026-12-19)
**Decision:** Secure Boot with RopaOS keys and signed UKIs, LUKS2/Argon2id, systemd sandboxing + AppArmor, application sandbox via Landlock + seccomp + bubblewrap, nftables firewall, DoT DNS, ClamAV + YARA in Ropa Shield, network kill switch and Tor in Private Mode, no telemetry by default. Do not implement own cryptography where an audited library exists.
**Reason:** The Tails-inspired security goals are only credible with proven primitives and clear limits.
**Consequences:** Key ceremony and signing infrastructure needed before RC. Security claims require tests and independent review.

## ADR-0007 — Service manager: systemd from source; own initramfs init
**Status:** Accepted (2026-12-20, Stage 3.2 Milestone A)
**Decision:** The initramfs PID 1 is RopaOS's own `ropa-init`. On the real root, upstream systemd (built from source by RopaOS, with RopaOS units and configuration) supervises services. No distribution systemd package or preset is used.
**Conditions checked before acceptance (2026-12-20):**
- `ropa-init` stays PID 1 only inside the initramfs. It mounts the read-only root and overlay, moves the needed mounts, and executes the systemd handoff with `switch_root`/exec. It does not stay alive on the real root. There is only one init system at a time.
- The prototype (`RopaOS.iso`) keeps the initramfs-only shell path. ADR-0007 applies to the desktop root filesystem only.
- systemd is built from a pinned upstream source with RopaOS configuration. No distribution unit files or presets are inherited.
**Reason:** A complete, reliable service manager with cgroups, sandboxing, logind and socket activation is a large, security-sensitive piece; systemd is explicitly allowed as an upstream component. `ropa-init` still gives RopaOS full control of early boot, unlock, verification and the Live/Private Mode logic.
**Consequences:** Building systemd adds dependencies (meson, etc.). RopaOS unit hardening is mandatory. Stage 3.2 A completes the handoff and service supervision.

## ADR-0010 — Live root filesystem: SquashFS lower + tmpfs overlay, switch_root to systemd
**Status:** Accepted (2026-12-20, Stage 3.2 Milestone A)
**Decision:** The Stage 3.2 desktop root is a SquashFS image stored on the boot medium. `ropa-init` mounts it read-only as the overlay lower layer, mounts a RAM-backed tmpfs overlay (upper/work) under `/run/overlay`, and starts systemd on the merged overlay with `switch_root` semantics (same PID 1). The initramfs remains a separate, small root that is removed from view after the handoff. Writable runtime state lives in RAM until a later persistence/install milestone. The installed system later uses btrfs + A/B slots (ADR-0004, ADR-0008); the boot handoff stays the same.
**Reason:** A read-only verified base plus a RAM overlay gives a clean live environment with no writes to internal disks. It gives systemd a normal writable `/etc`, `/var`, and `/run` without changing the immutable image.
**Consequences:** Builds must produce a SquashFS image and an ISO that contains it. `/etc/machine-id` is generated at runtime in the overlay. Data does not persist across reboots. Booting needs a working loop device or direct mount support in the initramfs.

## ADR-0008 — Root filesystem: btrfs
**Status:** Proposed
**Decision:** btrfs for root/state/home with subvolumes and snapshots; FAT32 ESP; zram swap; LUKS2 underneath btrfs.
**Reason:** Snapshots, subvolumes (A/B slots, separate home/var), compression, scrub, mature tooling.
**Consequences:** btrfs-progs must be in initramfs/recovery. Need careful mount options and explicit subvolume layout in the installer.

## ADR-0009 — Prototype uses Linux EFI stub, then own RopaBoot
**Status:** Accepted (2026-12-19)
**Decision:** The Stage 2 prototype boots the kernel directly as `EFI/BOOT/BOOTX64.EFI` from an El Torito ESP image on the ISO. Stage 3 adds the own `RopaBoot` UEFI boot manager (menu, cmdline, signature checks, boot counting).
**Reason:** Proves UEFI boot, kernel and init quickly without borrowing GRUB or a distribution's boot setup.
**Consequences:** Prototype has no boot menu; cmdline is built into the prototype kernel (both prototype and desktop configs set `CONFIG_CMDLINE_OVERRIDE=y`). The Stage 3.1 review notes that override mode prevents a bootloader or UKI from passing parameters; change it before RopaBoot and Private Mode (see `docs/DESKTOP-READINESS.md`, finding B-C7).
