# RopaOS Tests

Test scripts live in `scripts/` for the prototype; recorded results are stored in `tests/results/`.

## Stage 2 prototype boot test — PASSED (2026-12-19)

Script: `scripts/test-boot.sh` (Linux/WSL), `scripts\test-boot.cmd` (CMD), `scripts\test-boot.ps1` (PowerShell).

Setup: QEMU 10.2.1, OVMF (edk2 2025.11, `OVMF_CODE_4M.fd`), KVM acceleration, 1024 MB RAM, 2 vCPU, `RopaOS.iso` as CD-ROM, serial output to file.

| Check | Marker in serial log | Result |
|---|---|---|
| Kernel boot under UEFI | `Linux version 6.18.68` | PASS |
| Banner / init start | `RopaOS 0.1.0-dev` | PASS |
| Init self-checks | `ROPAOS_BOOT_OK` | PASS |
| Shell executes commands (BusyBox) | `ROPAOS_SHELL_OK`, `ROPAOS_SHELL_TEST_OK` | PASS |
| Release info readable from shell | `ID=ropos` | PASS |
| Interactive console shell starts | `ROPAOS_SHELL_READY`, `ropa:/#` | PASS |
| Clean ACPI power-off | `reboot: Power down`, QEMU exit code 0 | PASS |

Recorded log: `tests/results/prototype-qemu-boot-passing.log` (committed).
Artifact: `build/out/RopaOS.iso` (25 MB), SHA-256 in `build/out/RopaOS.iso.sha256`; known-good copy in `build/known-good/RopaOS.iso`.

Hardware reported by QEMU: AMD Ryzen 5 5600 (2 logical CPUs stated), 990 MiB RAM, 5 PCI devices, no disks.

Notes:
- OVMF under WSL2/KVM intermittently stalls during firmware startup before the kernel starts (serial log stops after the terminal init sequences). `test-boot.sh` retries that case (`ROPAOS_TEST_ATTEMPTS`, default 3) and caps KVM attempts at 30 s.
- `test-boot.sh` uses `ROPAOS_TEST_TIMEOUT` (default 120 s per attempt), `ROPAOS_QEMU_MEM` (default 1024) and `ROPAOS_QEMU_SMP` (default 2).
- Per-attempt serial and QEMU logs are kept as `build/out/qemu-boot-attempt-N.log` and `build/out/qemu-stdout-attempt-N.log`.
- All entry points were executed successfully: `scripts/test-boot.sh`, `scripts/test-boot.cmd`, and `scripts/test-boot.ps1` (exit code 0, all 8 checks PASS).

What was **not** tested in this run:
- Physical hardware (Ryzen 5 5600 / RX 6600 / NVMe) and USB boot.
- Graphics output (not implemented in the prototype).
- Secure Boot with RopaOS keys, installer, updates, applications.

## Stage 3.1 desktop kernel and network test — PASSED (2026-12-20)

Script: `scripts/test-desktop-boot.sh`. QEMU 10.2.1 + OVMF, KVM,
virtio-net-pci with QEMU user-mode networking. 15/15 checks passed. Results
are recorded in `CHANGELOG.md` and `docs/DESKTOP-KERNEL-TEST.md`. The local
serial log is `tests/results/desktop-kernel-qemu.log` (not committed because
`tests/results/*.log` is ignored).

## Stage 3.2 Milestone A root filesystem tests — NOT YET RUN

These scripts exist in the repository but have not been executed. No
`RopaOS-Desktop-A.iso` or `rootfs-desktop-a.squashfs` exists yet, because the
Milestone A build has not completed.

| Script | Purpose | State |
|---|---|---|
| `scripts/test-rootfs.sh` | Host-side checks on the SquashFS root image and ISO | Not yet run |
| `scripts/test-desktop-rootfs-boot.sh` | QEMU/OVMF boot test that checks the serial `ROPAOS_*` markers | Not yet run |

See `docs/ROOTFS.md` for the expected contents and acceptance checks.

## Planned test areas (later stages)

- UEFI Secure Boot with RopaOS keys (OVMF secboot vars)
- Installer: automatic/manual partitioning, LUKS2, verification, reboot into installed system
- Live environment: no writes to internal disks, optional encrypted persistence
- Desktop: compositor start, dock, dark/light theme, shortcuts, window snapping
- Applications: store install/remove, five core apps, playback, scan with EICAR test string
- Compatibility: Wine/Proton app smoke tests
- Updates: A/B install, failed-boot rollback, signature rejection
- Security: firewall default deny, Private Mode kill switch, Tor leak test
- Hardware: reference machine (Ryzen 5 5600, RX 6600, NVMe), controllers, audio, Wi-Fi
