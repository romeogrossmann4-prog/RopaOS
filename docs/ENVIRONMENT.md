# Development Environment Report

Inspected: 2026-12-19. No host settings were changed during inspection.
All builds and tests run locally.

## Host machine

| Item | Finding |
|---|---|
| OS | Windows 11 Pro, version 10.0.26200.9457 |
| CPU | AMD Ryzen 5 5600, 6 cores / 12 logical processors |
| RAM | 31.9 GB |
| GPU | AMD Radeon RX 6600 (WMI reports 4 GB in the 32-bit field; product specification is 8 GB VRAM) |
| Virtualization | Firmware virtualization enabled, hypervisor present |
| C: drive | 930 GB total, 150 GB free (84% used) at inspection |
| Project folder | `C:\Users\germa\.config\freebuff-desktop\local-projects\e84484f5-a6f3-46c0-8b41-a66316dbeac6` |
| Git | 2.56.0.windows.2, user configured (Romeo Grossmann) |
| Node.js | v26.13.1 |
| Python | 3.15.0 |
| CMake | 4.4.4 |
| Rust (host) | rustc 1.99.1, cargo 1.99.1 |
| Ollama | Client 0.40.19 installed at `C:\Users\germa\AppData\Local\Programs\Ollama`; server not running at inspection (`127.0.0.1:11434` refused); model store directory exists |
| Host C/C++ compilers, make, clang, nasm | not installed |
| Host QEMU | not installed |
| Host ISO tools (xorriso etc.) | not installed |

## WSL2

| Item | Finding |
|---|---|
| Distribution | Ubuntu 26.04.1 LTS (resolute), WSL version 2, state at inspection: stopped |
| WSL kernel | 6.18.58.1-microsoft-standard-WSL2 |
| User | `germa` (uid 1000); passwordless root works with `wsl -d Ubuntu -u root` |
| KVM | `/dev/kvm` present (character device 10:232) |
| CPU/RAM in WSL | 12 CPUs, 15 GiB RAM allocated to the WSL VM |
| WSL disk | 1007 GB virtual disk, 955 GB free (dynamic VHDX stored on C:) |
| Network | HTTPS to kernel.org works |
| sudo | requires a password for the default user; root via `wsl -u root` is used for builds |

Build tools installed in WSL on 2026-12-19 (bootstrap only, not RopaOS components):

| Tool | Version |
|---|---|
| gcc | 15.2.0 (Ubuntu 15.2.0-16ubuntu1) |
| GNU ld / binutils | 2.46 |
| GNU Make | 4.4.1 |
| QEMU | 10.2.1 (qemu-system-x86_64, qemu-img) |
| OVMF (edk2) | files in `/usr/share/OVMF`: `OVMF_CODE_4M.fd`, `OVMF_CODE_4M.secboot.fd`, `OVMF_VARS_4M.fd`, ... |
| xorriso | 1.5.6 |
| BusyBox (static) | 1.37.0 (`busybox-static`, Ubuntu `1:1.37.0-7ubuntu1`) |
| mkfs.vfat / mtools / sgdisk / file / cpio | installed |

Kernel source downloaded and verified:

| Item | Value |
|---|---|
| File | `build/dl/linux-6.18.68.tar.xz` (149 MB) |
| Official URL | `https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.18.68.tar.xz` |
| SHA-256 (computed) | `9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b` |
| kernel.org `sha256sums.asc` entry | `9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b` — match |
| GPG | `linux-6.18.68.tar.sign` downloaded; automated GPG verification with the kernel.org key is still to be added |

## Local AI infrastructure

- Ollama is installed on the host. The server was not running at inspection.
- RopaOS development prefers local inference on `http://127.0.0.1:11434`.
- Freebuff (this coding agent) may use remote model inference. Project data may leave the machine when it is processed by a remote model. Do not put passwords, private keys or personal data into prompts. This limitation is disclosed as required by the project rules.

## What was not available / limits

- No physical USB or hardware tests were run.
- No C/C++/Qt/Rust/Linux toolchain exists on Windows itself; Linux builds run in WSL2.
- Host C: has about 150 GB free; WSL's virtual disk grows on C:. The kernel build tree and build cache use a significant part of it.
- The WSL Ubuntu installation is only a bootstrap build environment. RopaOS does not ship any Ubuntu root filesystem, packages or defaults.
