# RopaOS Tests

Test scripts live in `scripts/` for the prototype; recorded results are stored in `tests/results/`.

## Stage 2 prototype boot test

Script: `scripts/test-boot.sh` (Linux/WSL), `scripts\test-boot.cmd` (CMD), `scripts\test-boot.ps1` (PowerShell).

| Check | Marker in serial log | Meaning |
|---|---|---|
| Kernel boot | `Linux version 6.18.68` | RopaOS prototype kernel started under UEFI (OVMF) |
| Banner | `RopaOS 0.1.0-dev` | ropa-init started as PID 1 |
| Self-checks | `ROPAOS_BOOT_OK` | /proc, /sys, /dev/console and /bin/sh usable |
| Shell | `ROPAOS_SHELL_READY`, `ROPAOS_SHELL_OK` | Console shell starts and runs a command |
| Release info | `ID=ropos` | initramfs release file readable |
| Power off | QEMU exits by itself | ACPI poweroff from RopaOS works |

Result log: `tests/results/prototype-qemu-boot.log`.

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
