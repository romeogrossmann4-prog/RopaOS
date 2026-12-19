# RopaOS Build Guide

All builds run locally. No remote build server, cloud storage or CI is used.

## Environment

- Windows 11 with WSL2 Ubuntu 26.04 (bootstrap environment for the current prototype)
- Builds run as WSL root so that initramfs and rootfs files are owned by root
- Disk space: at least 10 GB free for the prototype (kernel tree + objects + outputs); more for the full system

First-time tool installation (Git Bash or WSL):

```bash
wsl.exe -d Ubuntu -u root -- bash -lc "apt-get update && apt-get install -y build-essential gcc make flex bison bc libssl-dev libelf-dev libncurses-dev cpio xz-utils zstd xorriso mtools dosfstools ovmf qemu-system-x86 qemu-utils file gdisk kmod gnupg ca-certificates curl wget busybox-static"
```

Check tools:

```bash
wsl.exe -d Ubuntu -u root -- bash -lc "gcc --version | head -1; qemu-system-x86_64 --version | head -1; xorriso -version 2>&1 | head -1; ls /usr/share/OVMF"
```

## Prototype build (Stage 2)

From the project root, use one of:

| Environment | Command |
|---|---|
| Windows CMD | `scripts\build-prototype.cmd` |
| Windows PowerShell | `powershell -ExecutionPolicy Bypass -File scripts\build-prototype.ps1` |
| WSL Bash | `./scripts/build-prototype.sh` (as root) |

Direct WSL call from Git Bash:

```bash
WROOT="$(pwd -W | sed -E 's#^([A-Za-z]):#/mnt/\L\1#')"
wsl.exe -d Ubuntu -u root -- bash -lc "cd '$WROOT' && ./scripts/build-prototype.sh"
```

### What the script does

1. Verifies `build/dl/linux-6.18.68.tar.xz` against the pinned SHA-256 (downloads it from kernel.org if missing).
2. Compiles `init/ropa-init.c` as a static binary (`-Os -static -Wall -Wextra -Werror`).
3. Builds the initramfs stage (`build/initramfs`) from `ropa-init`, static BusyBox and applet links, `/etc/ropos-release`, hostname and motd. Packs a deterministic `newc` cpio archive.
4. Configures the kernel: `make tinyconfig` + `kernel/configs/ropos_proto.config` + `INITRAMFS_SOURCE` = the cpio archive. Checks critical symbols, builds `bzImage` with `-j$(nproc)`.
5. Creates a 24 MB **FAT16** ESP image with the kernel as `EFI/BOOT/BOOTX64.EFI`.
6. Builds `build/out/RopaOS.iso` with xorriso (El Torito EFI boot from the ESP image, hybrid GPT for USB), writes `RopaOS.iso.sha256` and `BUILD-MANIFEST.txt`.

OVMF/El Torito notes (learned during Stage 2):

- Use FAT16 (24 MB) for the ESP image. EDK2/OVMF rejects FAT32 images below the FAT32 cluster minimum (~33 MB), and El Torito stores the boot-image sector count in 16 bits of 512-byte sectors (max 32 MB), so a larger image overflows the field to 0 and does not boot.
- The OVMF pflash variable store (`OVMF_VARS_4M.fd` copy) must be on WSL-local storage (`/tmp/ropas-ovmf-vars.fd`). With the variable image on `/mnt/c`, OVMF does not boot.
- The automated test runs QEMU in the foreground with `-serial file:` and stdin from `/dev/null`. It does not wrap QEMU in GNU `timeout` in a background job (OVMF stalled in that setup).

### Build cache

The Linux kernel source tree and object files are large and contain many small files. They are kept in the WSL ext4 filesystem at `/root/.cache/ropos-build` (override with `ROPAS_BUILD_CACHE`) for build speed. This cache stays on the local computer. Project deliverables, logs and the ISO are always written into the project `build/` folder. Deleting the cache is safe; the next build extracts and compiles again.

### Outputs (in `build/out/`)

| File | Description |
|---|---|
| `RopaOS.iso` | Bootable UEFI prototype ISO (25 MB) |
| `RopaOS.iso.sha256` | SHA-256 checksum |
| `BUILD-MANIFEST.txt` | Versions, hashes, toolchain and build date |
| `qemu.exit`, `qemu-stdout.log` | Created by the QEMU test |

On a passed boot test, the ISO is copied to `build/known-good/RopaOS.iso` and the serial log to `tests/results/prototype-qemu-boot-passing.log`.

Build log: `build/build-prototype.log`; kernel log: `build/kernel/build.log`; ISO tool log: `build/iso.log`.

## Prototype boot test

```bash
# Automated (boots, waits for shell, runs commands, checks markers, powers off)
wsl.exe -d Ubuntu -u root -- bash scripts/test-boot.sh

# Interactive (serial console; type "poweroff -f" to stop, Ctrl-A X to quit QEMU)
wsl.exe -d Ubuntu -u root -- bash scripts/run-qemu.sh
```

Windows wrappers: `scripts\test-boot.cmd`, `scripts\test-boot.ps1`.

The automated test boots QEMU in the foreground with `-serial file:/tmp/ropas-qemu-boot.log` and stdin from `/dev/null`. `ropa-init` runs its self-checks and a shell smoke test (`sh -c 'echo ROPAOS_SHELL_OK; cat /etc/ropos-release'`). The interactive shell then reads EOF and exits, and `ropa-init` powers the guest off through ACPI. The script writes `tests/results/prototype-qemu-boot.log` and checks for:

- `RopaOS 0.1.0-dev` banner
- `Linux version 6.18.68` kernel
- `ROPAOS_BOOT_OK` (init self-checks)
- `ROPAOS_SHELL_TEST_OK` (shell executed the smoke test)
- `ID=ropos` (release file readable from the shell)
- `ROPAOS_SHELL_READY` (interactive console shell started)
- `reboot: Power down` and QEMU exit code 0 (clean ACPI power-off)

On success it copies the ISO to `build/known-good/` and the log to `tests/results/prototype-qemu-boot-passing.log`.

## Prototype limitations (not bugs, not yet implemented)

- No graphical output yet: serial console only (kernel has no framebuffer/VT/GPU drivers in the small prototype config).
- No boot menu: the kernel is started directly as `BOOTX64.EFI`; cmdline is built into the kernel (`CONFIG_CMDLINE_OVERRIDE`).
- Kernel networking is disabled in the prototype config.
- No disk access to root, no installer, no desktop, no store, no updates.
- BusyBox is taken from the WSL bootstrap package for this prototype only.
- Secure Boot is not enabled for the prototype; OVMF boots unsigned code in Setup Mode.
- The interactive shell has no controlling TTY (job control off) in the prototype.
- Kernel source GPG signature verification is still to be added (SHA-256 is verified).

## Planned full build pipeline (later stages)

1. Bootstrap toolchain -> RopaOS toolchain (GCC, binutils, glibc) built from pinned sources.
2. Base system, init, services, desktop, apps built with the RopaOS toolchain.
3. Kernel (desktop/gaming config), initramfs, UKI, RopaBoot, rootfs image, installer assets, Live ISO.
4. Signing (Ed25519 release key, UEFI signatures) and release metadata.
5. Reproducible rebuild check and full QEMU integration test matrix.
