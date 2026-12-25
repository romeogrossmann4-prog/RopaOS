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
- The automated test runs QEMU in the foreground with `-serial file:` and stdin from `/dev/null`.
- OVMF under WSL2/KVM sometimes stalls during firmware startup before the kernel starts (the serial log stops after the terminal init sequences). `test-boot.sh` detects this case (QEMU timeout, no `Linux version` in the log) and retries, up to `ROPAOS_TEST_ATTEMPTS` attempts (default 3). Under KVM each attempt is capped at 30 seconds so a stall recovers quickly.
- Test environment variables: `ROPAOS_TEST_TIMEOUT` (per-attempt timeout, default 120 s), `ROPAOS_TEST_ATTEMPTS` (default 3), `ROPAOS_QEMU_MEM` (default 1024), `ROPAOS_QEMU_SMP` (default 2).

### Build cache

The Linux kernel source tree and object files are large and contain many small files. They are kept in the WSL ext4 filesystem at `/root/.cache/ropos-build` (override with `ROPAOS_BUILD_CACHE`) for build speed. This cache stays on the local computer. Project deliverables, logs and the ISO are always written into the project `build/` folder. Deleting the cache is safe; the next build extracts and compiles again.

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

Windows wrappers: `scripts\test-boot.cmd`, `scripts\test-boot.ps1`. All wrappers (`build-prototype.cmd/.ps1` and `test-boot.cmd/.ps1`) were executed successfully on 2026-12-19. `ROPAOS_*` variables set in Windows are propagated to WSL through `WSLENV`.

The automated test boots QEMU in the foreground with `-serial file:/tmp/ropas-qemu-boot.log` and stdin from `/dev/null`. It retries when OVMF stalls at startup (see the notes above). `ropa-init` runs its self-checks and a shell smoke test (`sh -c 'echo ROPAOS_SHELL_OK; cat /etc/ropos-release'`). The interactive shell then reads EOF and exits, and `ropa-init` powers the guest off through ACPI. The script writes `tests/results/prototype-qemu-boot.log` and checks for:

- `RopaOS 0.1.0-dev` banner
- `Linux version 6.18.68` kernel
- `ROPAOS_BOOT_OK` (init self-checks)
- `ROPAOS_SHELL_TEST_OK` (shell executed the smoke test)
- `ID=ropos` (release file readable from the shell)
- `ROPAOS_SHELL_READY` (interactive console shell started)
- `reboot: Power down` and QEMU exit code 0 (clean ACPI power-off)

On success it copies the ISO to `build/known-good/` and the log to `tests/results/prototype-qemu-boot-passing.log`.

## Desktop root filesystem build (Stage 3.2 Milestone A)

Status: **implemented in source, not yet verified.** The build has not been
completed locally. It needs the WSL bootstrap tools listed above plus `meson`,
`ninja`, `pkg-config`, `gperf`, `autoconf`, `automake`, `libtool`, `bison`,
`flex`, `m4`, `patch`, `perl`, `gettext`, `msgfmt`, `bzip2`, `unzip`,
`squashfs-tools`, `file`, and `python3`. It also needs the Linux 6.18.68 source
tree in the local build cache. Heavy state goes to `/root/.cache/ropos-build`
(override with `ROPAOS_BUILD_CACHE`).

From the project root in WSL as root:

```bash
./scripts/build-rootfs.sh
```

Optional environment variables:

- `ROPAOS_JOBS`: parallel build jobs (default: `nproc`).
- `ROPAOS_STOP_AFTER`: step name after which to stop.
- `ROPAOS_BUILD_CACHE`: cache directory.

Stages are stamped under `$CACHE/stamps-rootfs/`; completed stages are skipped
on the next run. Per-step logs are written to `build/rootfs-logs/`. The script
pins 28 sources in `manifests/desktop-rootfs-sources.lock` and verifies each
SHA-256 before use.

Outputs on success:

| File | Description |
|---|---|
| `build/rootfs-desktop-a.squashfs` | Read-only SquashFS root image (xz) |
| `build/out/RopaOS-Desktop-A.iso` | Live ISO with the root image and EFI boot image |
| `build/out/RopaOS-Desktop-A.iso.sha256` | ISO checksum |
| `build/out/BUILD-MANIFEST-DESKTOP-A.txt` | Versions, hashes, module and firmware counts |
| `build/out/desktop-a-firmware.sha256` | Installed AMDGPU firmware checksums |

Tests for this build (see `docs/ROOTFS.md`):

```bash
# Host-side checks on the SquashFS and ISO (not yet run)
./scripts/test-rootfs.sh

# QEMU/OVMF boot test with serial markers (not yet run)
./scripts/test-desktop-rootfs-boot.sh
```

The build never touches `build/out/RopaOS.iso`, the known-good prototype copy
or `build/out/RopaOS-Desktop-Test.iso`.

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

## Reproducibility check (Stage 2, 2026-12-19)

Two independent builds were run from the same pinned source (`linux-6.18.68.tar.xz`, SHA-256 `9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b`) and the same config.

| Artifact | Build A | Build B | Result |
|---|---|---|---|
| `ropa-init` | `a9dd958c5aa7e3bd9fa1ee6c355981a8552a525520a634daf4a0771ea8ccd336` | `a9dd958c5aa7e3bd9fa1ee6c355981a8552a525520a634daf4a0771ea8ccd336` | Reproducible |
| `bzImage` | `7dc02734d5dd214b7efce471de3c3deb7e6fa220e0166cd7f05d3da937607be7` | `a195040862c5e3b3069f8d0686780b64e56d31470cc216d9ecd118716c7cb5e6` | Not reproducible |
| `initramfs.cpio` | `33ed1bf1524f0dfcbffdaf067b2aa6215e9caa489b07b4eb55a65956d5ece67` | `6ba30fc33cd2b06c5b748075ad85bf2870adf9d4ab82c81f99d92678847102fa` | Not reproducible |
| `esp.img` | `099234b90ce775d562356a6aaf3b5406e5e6312b3cbf1c86876d198fd9dffb4d` | `0c092bb78d2d552bd06b68dbd0f50cf090fc68ef2bdee685357663ebded9071b` | Not reproducible |
| `RopaOS.iso` | `e627466541c0c60f521bb0e02a8f9b0ea36f851df4595e7b1512a80291b87b9f` | `b333e1e2dcc31430966ce20002f568989e55086368a6fb959a498d55b7ad1b38` | Not reproducible |

Causes found:
- The kernel embeds a build timestamp and build number in `UTS_VERSION` (`#N SMP <date>`).
- The initramfs `cpio` archive stores file mtimes and metadata from the temporary stage directory.
- `BUILD-MANIFEST.txt` contains the build date and artifact hashes.
- ISO and ESP images carry file mtimes and volume creation metadata.

The init binary is reproducible. Kernel, initramfs, ESP and ISO are not bit-for-bit reproducible in Stage 2. Improving this is tracked as future build-system work (fixed `KBUILD_BUILD_TIMESTAMP`, reproducible `cpio`, and fixed ISO volume date).
