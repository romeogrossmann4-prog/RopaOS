# RopaOS

**GAMING WITHOUT LIMITS.**

RopaOS is an independent, locally built x86-64 desktop and gaming operating system.
Founded by **Romeo** and **Paul**.

RopaOS is **not** based on, forked from, or rebranded from an existing Linux distribution.
It uses selected upstream open-source components (for example the Linux kernel, BusyBox, Mesa, Wayland, Qt and FFmpeg) that RopaOS configures, builds, integrates and signs with its own build system.

> **Status: early development (Stage 2 prototype).** The repository contains the architecture documents and the first bootable UEFI prototype: Linux 6.18.68 kernel built from source with the RopaOS prototype config, own `ropa-init` PID 1, static BusyBox userland and a 25 MB `RopaOS.iso`. It boots under UEFI (OVMF) in QEMU, runs self-checks, executes shell commands and powers off cleanly. It has **no graphics, no installer and no desktop yet**. See [ROADMAP.md](ROADMAP.md).

## Prototype (current state)

| Item | State |
|---|---|
| Stage 1: environment, research, architecture, planning | Done (documents in this repository) |
| Stage 2: bootable prototype | UEFI boot verified in QEMU/OVMF with KVM (2026-12-19); all build and test wrappers verified; serial console only |
| Installer, desktop, applications, store, gaming stack, updates | Not started |

Verified boot markers (see `tests/results/prototype-qemu-boot-passing.log`):

```
RopaOS 0.1.0-dev (prototype)  |  GAMING WITHOUT LIMITS.
Linux version 6.18.68 ... #4 SMP ... x86_64
ROPAOS_BOOT_OK
ROPAOS_SHELL_OK / ID=ropos / ROPAOS_SHELL_TEST_OK
ROPAOS_SHELL_READY
reboot: Power down
```

Release definitions are in [architecture/ARCHITECTURE.md](architecture/ARCHITECTURE.md#release-definitions).

## Repository layout

```
architecture/   Architecture, decisions (ADRs), dependencies, risks, diagrams
assets/         RopaOS branding assets (original work)
boot/           RopaBoot UEFI boot manager (planned; prototype uses the Linux EFI stub)
docs/           Environment report, build guide, research notes
init/           ropa-init: RopaOS PID 1 for initramfs / early boot
kernel/         RopaOS kernel configuration fragments and patches
scripts/        Build, test and QEMU launch scripts (Linux Bash)
tests/          Automated test scripts and recorded test plans
build/          Local build output and downloads (not committed)
```

## Build the prototype (Windows 11 + WSL2 Ubuntu)

All builds run on the local computer. No cloud or remote build server is used.

**First time only** (Git Bash or WSL): install the WSL build tools.

```bash
wsl.exe -d Ubuntu -u root -- bash -lc "apt-get update && apt-get install -y build-essential gcc make flex bison bc libssl-dev libelf-dev libncurses-dev cpio xz-utils zstd xorriso mtools dosfstools ovmf qemu-system-x86 qemu-utils file gdisk kmod gnupg ca-certificates curl wget busybox-static"
```

**Build and test** — from the project root:

| Action | Windows CMD | Windows PowerShell | WSL Bash (root) |
|---|---|---|---|
| Build ISO | `scripts\build-prototype.cmd` | `powershell -ExecutionPolicy Bypass -File scripts\build-prototype.ps1` | `./scripts/build-prototype.sh` |
| Automated boot test | `scripts\test-boot.cmd` | `powershell -ExecutionPolicy Bypass -File scripts\test-boot.ps1` | `./scripts/test-boot.sh` |
| Interactive QEMU | — | — | `./scripts/run-qemu.sh` |

The build verifies the kernel source, compiles the kernel, packs `ropa-init` and BusyBox into a built-in initramfs, creates `build/out/RopaOS.iso`, `RopaOS.iso.sha256` and `BUILD-MANIFEST.txt`. The boot test runs the ISO with UEFI firmware (OVMF) in QEMU and checks the serial log. A passing build is copied to `build/known-good/RopaOS.iso`.

Details: [docs/BUILD.md](docs/BUILD.md). Environment findings: [docs/ENVIRONMENT.md](docs/ENVIRONMENT.md). Test records: [tests/README.md](tests/README.md).

## Documentation

- [AGENTS.md](AGENTS.md) — binding development rules, conventions and safety restrictions
- [ROADMAP.md](ROADMAP.md) — stages, milestones, current phase and blockers
- [CHANGELOG.md](CHANGELOG.md) — change history
- [architecture/ARCHITECTURE.md](architecture/ARCHITECTURE.md) — full technical architecture
- [architecture/DECISIONS.md](architecture/DECISIONS.md) — architecture decision records
- [architecture/DEPENDENCIES.md](architecture/DEPENDENCIES.md) — upstream components and licences
- [architecture/RISKS.md](architecture/RISKS.md) — risk assessment
- [docs/RESEARCH.md](docs/RESEARCH.md) — technical research notes
- [docs/BUILD.md](docs/BUILD.md) — build system guide

## Privacy and local ownership

Project sources, build artifacts, logs and ISO images stay on the developer's computer.
RopaOS does not send telemetry, diagnostics or user files to external servers without explicit consent.
Downloads from official upstream sources are stored locally and recorded in the dependency manifest with checksums and signatures.
Local AI inference (for example Ollama on `127.0.0.1:11434`) is preferred. Be aware that AI coding assistants may use remote model inference; do not give them secrets or personal data.

## Licence

RopaOS original code: the founders have not yet selected a licence.
Upstream components keep their own licences; see [architecture/DEPENDENCIES.md](architecture/DEPENDENCIES.md).
All third-party trademarks remain the property of their owners.
