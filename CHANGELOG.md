# Changelog

All notable changes to RopaOS are recorded here.
Format follows Keep a Changelog. Version numbers use SemVer for RopaOS releases.

## [0.1.0-dev] — 2026-12-25

### Added (public open-source collaboration preparation — docs only)
- Rewrote `README.md` for public collaboration: identity, founders, verified
  status, architecture overview, implemented vs planned features, local build
  and QEMU test instructions, repository structure, roadmap, contributing and
  licensing.
- Updated `ROADMAP.md` with four states (done, implemented/not verified, in
  progress, planned). Stage 3.2 Milestone A is marked implemented in source and
  not verified. Milestones B–G and later desktop, installer, hardware,
  application and gaming milestones are listed.
- Updated architecture documents: `architecture/ARCHITECTURE.md`,
  `desktop-architecture.md`, `DEPENDENCIES.md` and `DIAGRAMS.md` now describe the
  actual boot chain, kernel, `ropa-init`, root filesystem and initramfs, and
  separate current implementation from future design.
- Added `docs/ROOTFS.md` (Stage 3.2 Milestone A root filesystem and boot
  handoff) and `docs/LICENSING.md` (MIT recommendation, pending founder
  approval; no licence applied).
- Added `CONTRIBUTING.md` and `SECURITY.md`.
- Added GitHub collaboration files: `.github/ISSUE_TEMPLATE/bug_report.yml`,
  `.github/ISSUE_TEMPLATE/feature_request.yml` and
  `.github/pull_request_template.md`.
- Added `docs/GITHUB-PLAN.md` with milestones, issues and GitHub CLI commands.
- Extended `docs/BUILD.md` and `tests/README.md` for the Stage 3.2 Milestone A
  build and tests.

### Status note

Documentation and collaboration files only. No functional code changed. No
build or QEMU test was run in this change. The Stage 3.2 Milestone A build is
still incomplete: the local build stopped during LLVM, and neither Milestone A
test has been run.

## [0.1.0-dev] — 2026-12-20

### Added (Stage 3.1 final review and desktop readiness — docs only)
- `docs/DESKTOP-READINESS.md`: review of boot architecture, networking, graphics readiness, userspace foundation, and security/reliability at commit `c77e716`. Lists critical and non-critical findings, essential vs optional userspace components, and the Stage 3.2 milestones A–G (files, dependencies, order, test procedure, acceptance criteria).
- `ROADMAP.md`: Stage 3.2 milestone table, blocking review findings, updated current phase and open decisions.
- `architecture/ARCHITECTURE.md`: reviewed prototype state (§3.1.1) and graphics test requirement.
- `architecture/desktop-architecture.md`: current state and gap, updated startup order with systemd/logind.
- `architecture/DEPENDENCIES.md`: Stage 3.2 desktop userspace foundation table (all not yet built or shipped).
- `architecture/RISKS.md`: risks R19–R28 from the review.
- `architecture/DECISIONS.md`: review notes on ADR-0007 and ADR-0009.
- `docs/DESKTOP-KERNEL-TEST.md`: section 12 with the review summary.

### Review results (2026-12-20)

No code changed. `c77e716` preserved as baseline. Minimal prototype ISO and
known-good copy unchanged (`b333e1e2...`). Desktop ISO unchanged
(`be617cf0...`). `git diff --check` passed. ISO contents checked with
`xorriso`: only `/EFI/efiboot.img`, `/ROPAOS.txt`, `/boot.catalog`.

- Critical findings: no root image or `switch_root`; modules and firmware
  missing from the ISO; PID 1 reaps only one child and stops without
  coordination; no udev/logind/users/login; no graphical userspace; DHCP
  runs once with no renewal or hotplug and partial validation;
  `CONFIG_CMDLINE_OVERRIDE=y` blocks bootloader parameters.
- Non-critical findings: `/tmp` and `/dev/shm` mode 0755, shell without
  controlling TTY, unscoped default-route handling, interface selection,
  stale udhcpc pid file, no firewall/NTP/machine-id, no recovery shell,
  incomplete reproducibility, `-display none` test blind spot, simpledrm
  and virtio_gpu both registered.
- Desktop readiness: kernel DRM/KMS, SimpleDRM, virtio-gpu, USB/HID input and
  NVMe are validated in QEMU. DRM userspace, `/dev/dri` management, Wayland,
  Mesa/EGL/GBM, GPU firmware, and input userspace are not ready.
- Stage 3.2 plan: A graphical userspace bootstrap, B DRM/input access,
  C Smithay compositor, D Ropa Shell, E Ropa Dock, F login/session,
  G first graphical Live ISO.
- Tests: no build or QEMU test run (documentation-only change);
  `git diff --check` passed; artifact hashes and ISO contents checked.

### Added (Stage 3.1.2 — real network validation)
- `init/udhcpc.script`: DHCP event script for BusyBox `udhcpc`. Applies address, default route and `/etc/resolv.conf` from the lease and writes `/run/udhcpc.<iface>.info`. DNS comes only from DHCP option 6; no public DNS server is hard-coded.
- `init/ropos-net.sh`: boot network bring-up and validation, installed as `/usr/sbin/ropos-net.sh` and run by `ropa-init` before the console shell. Prints separate `ROPAOS_NET_*` markers for driver binding, interface creation, DHCP, route, DNS, gateway ping and outbound HTTP.
- DHCP timeout and failure handling: `udhcpc -n -q -t 5 -T 2`; failures print `ROPAOS_NET_DHCP_FAIL` and SKIPPED markers, then boot continues to the console shell.
- `scripts/build-desktop-test.sh`: installs the network scripts and BusyBox network applets (`udhcpc`, `ip`, `ifconfig`, `route`, `nslookup`, `ping`, `wget`, `awk`, etc.), and records BusyBox version/checksum and `dhcp_client=busybox-udhcpc` in the desktop manifest.
- `scripts/test-desktop-boot.sh`: checks the network layers; accepts either banner fragment because kernel messages can interleave on the serial console; KVM attempt timeout raised to 45 s.
- `scripts/test-boot.sh`: skips copying to `build/known-good/RopaOS.iso` when the ISO content is identical.

### Network test results — passed (2026-12-20)

QEMU 10.2.1 + OVMF, KVM, `virtio-net-pci` with `-netdev user` (10.0.2.0/24).

| Layer | Result |
|---|---|
| Driver bound (`eth0`, `virtio_net`) | PASS |
| Interface created (`eth0`, MAC `52:54:00:12:34:56`) | PASS |
| DHCP lease: `10.0.2.15/24`, router `10.0.2.2`, DNS `10.0.2.3`, lease 86400 s | PASS |
| Default route: `default via 10.0.2.2 dev eth0` | PASS |
| DNS: `example.com` -> `104.20.23.154` via `10.0.2.3` | PASS |
| Gateway ping `10.0.2.2` | PASS |
| Outbound HTTP GET `http://example.com/` | PASS |
| Desktop boot test `scripts/test-desktop-boot.sh` | 15/15 PASS, QEMU exit 0 |
| Prototype regression `scripts/test-boot.sh` | 8/8 PASS |
| Failure paths (no interface; no DHCP server) | boot continues, clear FAIL markers, clean power-off |

Desktop test ISO: `build/out/RopaOS-Desktop-Test.iso` (25 MB), SHA-256 `be617cf0cab38af8759ab23d52b0b8e5657b27d3c74189f8088c0e4694c99c62`. Minimal prototype ISO and known-good copy unchanged (SHA-256 `b333e1e2dcc31430966ce20002f568989e55086368a6fb959a498d55b7ad1b38`).

Limits: IPv4 only; DNS only from DHCP option 6 (no static override yet); no firewall/network isolation; tested only with QEMU user-mode networking and virtio-net; physical NIC/Wi-Fi/systemd NetworkManager untested.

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
- Verified UEFI boot: `RopaOS.iso` (25 MB, SHA-256 `b333e1e2dcc31430966ce20002f568989e55086368a6fb959a498d55b7ad1b38`), serial log in `tests/results/prototype-qemu-boot-passing.log`.

### Changed (Stage 2 review cleanup)
- `init/ropa-init.c`: early mounts use a static table and one `mount_fs` helper, duplicated wait loops use one `wait_for_child` helper, empty-file reads are guarded, `ropa_poweroff` is marked noreturn. Output and boot markers unchanged.
- Shared QEMU/OVMF helpers moved to `scripts/qemu-env.sh` and used by `run-qemu.sh` and `test-boot.sh`; removed unused `scripts/wsl-env.sh`.
- `test-boot.sh`: reads the kernel version from `BUILD-MANIFEST.txt`, prints QEMU output on failure, and retries the intermittent WSL2/KVM OVMF firmware startup stall (`ROPAOS_TEST_ATTEMPTS`, KVM attempts capped at 30 s).
- `build-prototype.sh`: downloads to a `.part` file, removes partial kernel trees before extraction, runs `merge_config.sh` inside the cache directory, checks more critical kernel symbols and required tools.
- Kernel config: added `CONFIG_SHMEM=y` so `CONFIG_TMPFS=y` survives `olddefconfig`.
- `test-boot.sh`: uses `ROPAOS_QEMU_MEM` and `ROPAOS_QEMU_SMP`, preserves serial and QEMU output for every attempt, validates required tools, and propagates the known `ROPAOS_` variables through the Windows wrappers via `WSLENV`.
- Environment variables use the `ROPAOS_` prefix: `ROPAOS_BUILD_CACHE`, `ROPAOS_QEMU_MEM`, `ROPAOS_QEMU_SMP`, `ROPAOS_TEST_TIMEOUT`, `ROPAOS_TEST_ATTEMPTS`.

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
- All Windows wrappers were verified: `build-prototype.cmd`, `build-prototype.ps1`, `test-boot.cmd` and `test-boot.ps1` exited 0 from CMD and PowerShell. `build-prototype.sh` and `test-boot.sh` were also run directly in WSL.
- OVMF under WSL2/KVM intermittently stalls during firmware startup before the kernel starts; `test-boot.sh` retries that case automatically.
- Physical hardware (reference Ryzen 5 5600 + RX 6600) and USB boot are untested.
