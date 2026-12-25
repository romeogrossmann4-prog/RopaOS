# RopaOS

**GAMING WITHOUT LIMITS.**

RopaOS is an independent, locally built x86-64 desktop and gaming operating
system. Founders: **Romeo** and **Paul**.

RopaOS is **not** a fork of, based on, or rebranded from an existing Linux
distribution. It does not inherit a distribution root filesystem, package
repositories, release identity or default configuration. It selects upstream
open-source components (for example the Linux kernel, BusyBox, systemd, glibc,
Mesa, Wayland and FFmpeg), then configures, builds, integrates and verifies them
with its own build system.

> **Project status: early development.** The repository contains a verified
> serial-console prototype ISO and the source for the next milestone, a desktop
> root filesystem that hands off from `ropa-init` to systemd. There is **no
> graphical desktop, no installer, no application suite and no gaming support
> yet**. See [ROADMAP.md](ROADMAP.md) for the exact state of each milestone.

## Current development status

Status values:

- **Done** — implemented and verified with a recorded test.
- **Implemented, not verified** — source exists in Git, but the build or test
  has not been completed.
- **In progress** — work has started.
- **Planned** — design only.

| Area | Status | Evidence |
|---|---|---|
| Stage 1: environment, research, architecture, planning | Done | Documents in this repository |
| Stage 2: bootable UEFI prototype | Done | UEFI boot verified in QEMU/OVMF with KVM (2026-12-19), 8/8 checks pass; serial log in `tests/results/prototype-qemu-boot-passing.log`; ISO SHA-256 `b333e1e2dcc31430966ce20002f568989e55086368a6fb959a498d55b7ad1b38` |
| Stage 3.1: desktop kernel and network boot test | Done | 15/15 QEMU markers pass (2026-12-20); recorded in [CHANGELOG.md](CHANGELOG.md) and `docs/DESKTOP-KERNEL-TEST.md` |
| Stage 3.1 final review and Stage 3.2 plan | Done | [docs/DESKTOP-READINESS.md](docs/DESKTOP-READINESS.md) |
| Stage 3.2 Milestone A: desktop root filesystem and systemd handoff | **Implemented, not verified** | Source committed in `7c494a4`. The local WSL build stopped during the LLVM build before any SquashFS or ISO was produced. `scripts/test-rootfs.sh` and `scripts/test-desktop-rootfs-boot.sh` have not been run yet. |
| Stage 3.2 Milestones B–G: compositor, shell, dock, login, graphical Live ISO | Planned | [ROADMAP.md](ROADMAP.md) |
| Installer, core apps, store, gaming stack, updates, hardware validation | Planned | [ROADMAP.md](ROADMAP.md) |

Verified prototype boot markers:

```text
RopaOS 0.1.0-dev (prototype)  |  GAMING WITHOUT LIMITS.
Linux version 6.18.68 ... #4 SMP ... x86_64
ROPAOS_BOOT_OK
ROPAOS_SHELL_OK / ID=ropos / ROPAOS_SHELL_TEST_OK
ROPAOS_SHELL_READY
reboot: Power down
```

## Architecture overview

All designs and decisions are in [architecture/ARCHITECTURE.md](architecture/ARCHITECTURE.md)
and [architecture/DECISIONS.md](architecture/DECISIONS.md).

**Implemented today (Stage 2 prototype):**

```text
UEFI firmware (OVMF in QEMU)
  -> Linux 6.18.68 kernel built from source (RopaOS prototype config)
  -> built-in initramfs (static ropa-init, static BusyBox)
  -> ropa-init PID 1: early mounts, self-checks, shell smoke test
  -> BusyBox shell on the serial console
  -> ACPI power-off
```

**Stage 3.2 Milestone A (source committed, not yet verified):**

```text
UEFI firmware
  -> Linux 6.18.68 desktop kernel
  -> initramfs with rootfs-mode ropa-init
  -> ropa-init mounts SquashFS root from the ISO read-only (lower layer)
  -> tmpfs overlay (upper/work) under /overlay
  -> moves /dev, /proc, /sys and pivots root
  -> expects /usr/lib/systemd/systemd to run as PID 1 (ADR-0007, ADR-0010)
  -> systemd services: udev, journald, logind, D-Bus, networkd, resolved
  -> in-image self-test on the serial console; no desktop session
```

The intended final architecture, including RopaBoot, the Ropa Compositor,
Ropa Shell, the Ropa Dock, the installer and A/B updates, is a design target
and is clearly marked as future work in the architecture documents.

## Implemented vs planned features

| Feature | Status |
|---|---|
| Independent local build pipeline with SHA-256 pinned source manifest | Done for the prototype and the Stage 3.2 A source lock |
| UEFI ISO boot in QEMU/OVMF (serial console) | Done (prototype) |
| Desktop kernel with DRM/KMS, virtio-gpu, simpledrm, amdgpu module | Kernel config done; tested in QEMU (Stage 3.1) |
| DHCP, route, DNS and HTTP validation in QEMU user-mode networking | Done (Stage 3.1.2) |
| Read-only SquashFS root + tmpfs overlay + systemd handoff | Source implemented; build and boot test not yet complete |
| systemd/udev/logind/journald/D-Bus/networkd/resolved in the root image | Source and configuration implemented; build not yet complete |
| Kernel modules and AMDGPU (Navi 23) firmware subset in the root image | Build script implemented; build not yet complete |
| Graphical desktop, compositor, shell, dock, login screen | Planned (Stage 3.2 B–F) |
| Installer, persistent encrypted installation | Planned |
| Applications, Ropa Store, Flatpak | Planned |
| Gaming stack (Wine/Proton, DXVK, VKD3D, Vulkan) | Planned; not implemented |
| Windows software compatibility | Planned; not implemented |
| A/B updates, Secure Boot, recovery | Planned |
| Physical hardware support (reference Ryzen 5 5600 / RX 6600) | Untested |

RopaOS makes no claim of Windows compatibility, a working graphical desktop,
an installer or gaming support. Those features are not implemented or verified.

## Local build instructions

All builds run on the local computer in WSL2 Ubuntu as root. No cloud or remote
build server is used. Details and tool lists: [docs/BUILD.md](docs/BUILD.md).

### Prototype (Stage 2)

From the project root:

| Action | Windows CMD | Windows PowerShell | WSL Bash (root) |
|---|---|---|---|
| Build ISO | `scripts\build-prototype.cmd` | `powershell -ExecutionPolicy Bypass -File scripts\build-prototype.ps1` | `./scripts/build-prototype.sh` |
| Automated boot test | `scripts\test-boot.cmd` | `powershell -ExecutionPolicy Bypass -File scripts\test-boot.ps1` | `./scripts/test-boot.sh` |
| Interactive QEMU | — | — | `./scripts/run-qemu.sh` |

The prototype build verifies the kernel tarball, compiles the kernel, packs
`ropa-init` and static BusyBox into a built-in initramfs, and writes
`build/out/RopaOS.iso`, `RopaOS.iso.sha256` and `BUILD-MANIFEST.txt`.

### Desktop root filesystem (Stage 3.2 Milestone A)

`scripts/build-rootfs.sh` builds a local cross toolchain, systemd userspace,
graphics runtime libraries, kernel modules, AMDGPU firmware, a SquashFS root
image and `build/out/RopaOS-Desktop-A.iso`. It needs the WSL build tools from
`docs/BUILD.md`, the kernel source tree in the local cache, and a large amount
of time and disk space. The build stores heavy state in
`/root/.cache/ropos-build` (override with `ROPAOS_BUILD_CACHE`).

```bash
wsl.exe -d Ubuntu -u root -- bash -lc "cd /mnt/c/path/to/RopaOS && ./scripts/build-rootfs.sh"
```

The build is resumable: completed stages are recorded as stamps under
`/root/.cache/ropos-build/stamps-rootfs/`. **This build has not been completed
yet**, so treat the script and its outputs as unverified.

## QEMU testing instructions

All QEMU tests use image files inside `build/` and UEFI firmware (OVMF).
They never touch physical disks. OVMF variable storage must be on WSL-local
storage (`/tmp`), as handled by `scripts/qemu-env.sh`.

| Test | Command (WSL root) | Status |
|---|---|---|
| Prototype boot test | `./scripts/test-boot.sh` | Verified (8/8) |
| Stage 3.1 desktop kernel/network test | `./scripts/test-desktop-boot.sh` | Verified (15/15) |
| Milestone A host rootfs checks | `./scripts/test-rootfs.sh` | Not yet run |
| Milestone A QEMU boot test | `./scripts/test-desktop-rootfs-boot.sh` | Not yet run |

Test output is written to the project `build/out/` and `tests/results/`
directories. The QEMU tests use a serial log (`-serial file:`); graphics
output is not tested, because no graphical userspace exists yet.

## Repository structure

```text
architecture/   Architecture, decision records (ADRs), dependencies, risks, diagrams
assets/         RopaOS branding assets (original work)
docs/           Build guide, root filesystem notes, research, test and roadmap notes
init/           ropa-init (C PID 1) and the Stage 3.1 network boot scripts
kernel/configs/ RopaOS prototype and desktop kernel config fragments
manifests/      Pinned source manifests with URLs and SHA-256 checksums
scripts/        Build, test and QEMU scripts (Linux Bash and Windows wrappers)
system/rootfs/  Stage 3.2 Milestone A runtime configuration (accounts, systemd units, network, self-test)
tests/          Test overview and recorded test results
build/          Local build output and caches (not committed)
```

Planned top-level directories such as `boot/`, `desktop/`, `applications/`,
`installer/` and `updates/` do not exist yet. They are future design only.

## Roadmap

See [ROADMAP.md](ROADMAP.md) for the full stage list, current milestone table
and open decisions. In short:

1. Stage 1–2: research, architecture, bootable UEFI prototype — done.
2. Stage 3.1: desktop kernel and network validation in QEMU — done.
3. Stage 3.2: first graphical desktop (Milestones A–G) — Milestone A source
   committed, not yet verified; B–G planned.
4. Later stages: core system, five core apps, gaming and compatibility,
   security, installer and updates, full testing, public release.

## Contributing

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before you
start. In short:

- Work on a feature branch and open a pull request.
- Do not claim a build, boot or test passed without showing the actual output.
- Do not add a distribution base or prebuilt distribution packages.
- Keep builds and artifacts local; do not upload build output or private data.
- Update `ROADMAP.md`, `CHANGELOG.md` and the relevant `architecture/` files
  with every change.

Security reports: see [SECURITY.md](SECURITY.md). Bug and feature reports:
use the GitHub issue templates.

## Licensing

The licence for original RopaOS code is **not yet decided**. The founders have
not approved a licence. A recommendation to use MIT for original RopaOS code is
documented in [docs/LICENSING.md](docs/LICENSING.md) and is pending founder
approval. Do not treat that document as an applied licence.

Upstream components keep their own licences and copyright notices. See
[architecture/DEPENDENCIES.md](architecture/DEPENDENCIES.md). All third-party
trademarks remain the property of their owners.

## Documentation

- [AGENTS.md](AGENTS.md) — binding development rules and safety restrictions
- [ROADMAP.md](ROADMAP.md) — stages, milestones and current phase
- [CHANGELOG.md](CHANGELOG.md) — change history
- [CONTRIBUTING.md](CONTRIBUTING.md) — contributor guidelines
- [SECURITY.md](SECURITY.md) — vulnerability reporting policy
- [architecture/ARCHITECTURE.md](architecture/ARCHITECTURE.md) — technical architecture
- [architecture/DECISIONS.md](architecture/DECISIONS.md) — architecture decision records
- [architecture/DEPENDENCIES.md](architecture/DEPENDENCIES.md) — upstream components and licences
- [architecture/RISKS.md](architecture/RISKS.md) — risk assessment
- [docs/BUILD.md](docs/BUILD.md) — build system guide
- [docs/ROOTFS.md](docs/ROOTFS.md) — Stage 3.2 root filesystem and boot handoff
- [docs/DESKTOP-READINESS.md](docs/DESKTOP-READINESS.md) — Stage 3.1 review and Stage 3.2 plan
- [docs/LICENSING.md](docs/LICENSING.md) — licence recommendation (pending approval)
- [tests/README.md](tests/README.md) — test overview and test results
