# Changelog

All notable changes to RopaOS are recorded here.
Format follows Keep a Changelog. Version numbers use SemVer for RopaOS releases.

## [0.1.0-dev] — 2026-12-19

### Added
- Project repository initialized (`AGENTS.md`, `README.md`, `ROADMAP.md`, `CHANGELOG.md`, `.gitignore`, `.gitattributes`).
- Architecture documentation: `architecture/ARCHITECTURE.md`, `DECISIONS.md` (ADR-0001..0009), `DEPENDENCIES.md`, `RISKS.md`, `DIAGRAMS.md`.
- Development environment report (`docs/ENVIRONMENT.md`), research notes (`docs/RESEARCH.md`), build guide (`docs/BUILD.md`), test plan (`tests/README.md`).
- Original RopaOS monogram asset (`assets/branding/ropos-mark.svg`).
- Prototype build pipeline (`scripts/build-prototype.sh`) with kernel source SHA-256 verification, kernel build, static `ropa-init` build, deterministic initramfs assembly, 24 MB FAT16 ESP creation, UEFI El Torito ISO creation, SHA-256 checksum and `BUILD-MANIFEST.txt`.
- `init/ropa-init.c`: RopaOS PID 1 prototype (mounts proc/sysfs/devtmpfs/devpts/tmpfs, reopens console, hardware summary from /proc and /sys, boot self-checks, shell smoke test, interactive BusyBox shell, ACPI power-off).
- `kernel/configs/ropos_proto.config`: minimal RopaOS prototype kernel config (x86-64 SMP, EFI stub, serial console, ACPI, PCI, SATA/AHCI/NVMe/virtio block, ext4/iso9660/vfat, DEVTMFS, built-in initramfs). Networking deliberately disabled at this stage.
- QEMU/OVMF test scripts: `scripts/run-qemu.sh` (interactive), `scripts/test-boot.sh` (automated, marker checks, known-good copy), plus Windows CMD/PowerShell wrappers `scripts/build-prototype.cmd/.ps1` and `scripts/test-boot.cmd/.ps1`.
- Verified UEFI boot: `RopaOS.iso` (25 MB, SHA-256 `66404a15f64155f85931003ed60cbdc9e1ca0c8833594792a96777ca085daf59`), serial log in `tests/results/prototype-qemu-boot-passing.log`.

### Decided
- ADR-0001: base on upstream Linux 6.18 LTS built from source, not a custom kernel (custom kernel stays a research objective).
- ADR-0002: own scripted build system and verified source manifest.
- ADR-0003: Rust/Smithay Wayland compositor with Qt 6/QML shell and applications.
- ADR-0004: btrfs + A/B signed image updates with rollback.
- ADR-0005: native RopaOS packages + Flatpak; Wine/Proton compatibility layer.
- ADR-0006: defence-in-depth security architecture.
- ADR-0007 (proposed): systemd from source as service manager, own `ropa-init` for initramfs/early boot.
- ADR-0008 (proposed): btrfs root with subvolumes and snapshots.
- ADR-0009: prototype boots the kernel via the Linux EFI stub; own `RopaBoot` boot manager comes next.

### Prototype boot test — passed (2026-12-19)

QEMU 10.2.1 + OVMF (edk2 2025.11) on WSL2, KVM acceleration, 1024 MB RAM, 2 vCPU, boot from `RopaOS.iso` as CD-ROM.

| Check | Marker | Result |
|---|---|---|
| RopaOS banner | `RopaOS 0.1.0-dev` | PASS |
| Kernel booted under UEFI | `Linux version 6.18.68` | PASS |
| ropa-init self-checks | `ROPAOS_BOOT_OK` | PASS |
| Shell smoke test (BusyBox) | `ROPAOS_SHELL_OK`, `ROPAOS_SHELL_TEST_OK` | PASS |
| Release file from shell | `ID=ropos` | PASS |
| Interactive console shell started | `ROPAOS_SHELL_READY`, `ropa:/#` | PASS |
| Clean ACPI power-off | `reboot: Power down` | PASS |
| QEMU exit | exit code 0 by itself | PASS |

Hardware summary printed by `ropa-init` in QEMU: AMD Ryzen 5 5600 (2 logical CPUs exposed), 990 MiB RAM, 5 PCI devices, no disks.

### Known prototype limits
- Serial console only; no graphics, framebuffer, desktop, installer or applications yet.
- No boot menu; built-in kernel cmdline (`console=tty0 console=ttyS0,115200n8 ropos.mode=live`).
- Kernel networking disabled.
- BusyBox from the Ubuntu bootstrap package (prototype only).
- Kernel GPG signature not yet checked automatically (SHA-256 verified against kernel.org `sha256sums.asc`).
- `test-boot.cmd` and `test-boot.ps1` were verified from CMD and PowerShell (all 8 checks passed). `build-prototype.cmd` / `.ps1` use the same path conversion but were not executed; builds were run with `build-prototype.sh` in WSL.
- Physical hardware (reference Ryzen 5 5600 + RX 6600) and USB boot are untested.
