# Changelog

All notable changes to RopaOS are recorded here.
Format follows Keep a Changelog. Version numbers use SemVer for RopaOS releases.

## [0.1.0-dev] — 2026-12-19

### Added
- Project repository initialized (`AGENTS.md`, `README.md`, `ROADMAP.md`, `CHANGELOG.md`).
- Architecture documentation: system overview, ADRs, dependency manifest, risk assessment, diagrams.
- Development environment report and research notes.
- Original RopaOS monogram asset (`assets/branding/ropos-mark.svg`).
- Prototype build pipeline (`scripts/build-prototype.sh`) with kernel source verification, kernel build, `ropa-init` static build, initramfs assembly, UEFI ISO creation and SHA-256 output.
- `init/ropa-init.c`: first RopaOS PID 1 (mounts /proc, /sys, /dev, /tmp, /run; hardware summary; self-test; console shell).
- QEMU/OVMF test script (`scripts/run-qemu.sh`) and automated boot test (`scripts/test-boot.sh`).
- Windows CMD and PowerShell wrappers for build and QEMU launch.

### Decided
- ADR-0001: base on upstream Linux 6.18 LTS built from source, not a custom kernel (custom kernel stays a research objective).
- ADR-0002: own scripted build system and verified source manifest.
- ADR-0003: Rust/Smithay Wayland compositor with Qt 6/QML shell and applications.
- ADR-0004: btrfs + A/B signed image updates with rollback.
- ADR-0005: native RopaOS packages + Flatpak; Wine/Proton compatibility layer.
- ADR-0006: defence-in-depth security architecture.

### Prototype verification
- See `tests/results/` for the recorded QEMU boot log of the prototype ISO.
