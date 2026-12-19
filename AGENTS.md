# AGENTS.md — RopaOS Development Rules

These rules are binding for every human and AI agent that works on RopaOS.
Read this file first, then `ROADMAP.md`, `architecture/ARCHITECTURE.md` and `CHANGELOG.md`.

## 1. Product

- Name: **RopaOS**. Founders: Romeo and Paul. Slogan: **GAMING WITHOUT LIMITS.**
- Target: x86-64, UEFI, GPT, bootable single ISO (`RopaOS.iso`) with a full Live Environment and a graphical installer.
- Primary development host: Windows 11 Pro, Ryzen 5 5600, Radeon RX 6600 8 GB, 32 GB RAM, WSL2 Ubuntu, QEMU, Git, Ollama.
- Before work, read `ROADMAP.md` for the current phase and `CHANGELOG.md` for the last state.

## 2. Hard rules (never break)

1. Never build on top of an existing Linux distribution (no Ubuntu/Debian/Fedora/Arch/... base, repositories, rootfs or release identity). Upstream components built from source are allowed.
2. Never create fake functionality. No mockups presented as working software.
3. Never claim a build, boot or test succeeded without checking the actual output.
4. Never claim hardware compatibility without testing that hardware. List it as untested.
5. Never silently transmit project data, source code or user data externally.
6. Never upload the project to cloud storage, remote build servers or remote repositories unless the user explicitly asks.
7. Never use cloud build infrastructure.
8. Never modify the Windows bootloader or repartition the host's physical disks.
9. Never run destructive commands (disk formatting, `rm -rf`, `dd` to devices) without explicit approval. Only work on disk images and files inside the project.
10. Never execute untrusted scripts without reading them first.
11. Never store passwords or private keys in plaintext. No secrets in Git.
12. Never add a dependency without a reason. Record every upstream component in `architecture/DEPENDENCIES.md` with version, origin, licence and checksum.
13. Never sacrifice stability for visual effects.
14. Never remove the last working build output; keep a known-good artifact in `build/known-good/`.
15. Always keep documentation current: `ROADMAP.md`, `CHANGELOG.md` and relevant `architecture/` files.
16. Always test important changes (at least one focused check that proves the change works).
17. When something is technically impossible or unrealistic, say so and propose the closest reliable alternative.

## 3. Safety on the host

- Only write inside the project directory. Temporary files go in the system temp directory.
- WSL root is used only to install build packages and to run local builds in this repository.
- Disk and ISO tests run on **image files** inside `build/`, never on `/dev/sd*`, `/dev/nvme*` or `\\.\PhysicalDrive*`.
- Do not change Windows settings, services, drivers or boot entries.

## 4. Technology choices (summary; details in `architecture/DECISIONS.md`)

| Area | Choice |
|---|---|
| Kernel | Upstream Linux 6.18.x longterm, built from source with RopaOS config (ADR-0001) |
| Build system | Own scripted pipeline + `ropabuild` (Python) with verified source manifest (ADR-0002) |
| Init | `ropa-init` for initramfs/early boot; systemd from source as service manager on the real root |
| Display | Ropa Compositor in Rust on Smithay (Wayland); desktop shell, dock and apps in Qt 6/QML (ADR-0003) |
| Root filesystem | btrfs (subvolumes, snapshots) + FAT32 ESP + LUKS2 (planned) |
| Updates | A/B image updates, signed, atomic, automatic rollback (ADR-0004) |
| Packaging | Native RopaOS packages + Flatpak; Windows software via Wine/Proton stack (ADR-0005) |
| Security | Secure Boot with RopaOS keys, LUKS2, LSM + sandboxing, ClamAV/YARA integration (ADR-0006) |

## 5. Coding standards

- Languages: C (initramfs init, small system code), Rust (daemons, compositor, installer backend), C++/Qt 6/QML (GUI apps), Python only for build tooling, Bash only for build/test scripts.
- C: C11, compile with `-Wall -Wextra -Werror`, no undefined behaviour, check every syscall result.
- Rust: `cargo fmt`, `cargo clippy -- -D warnings`, no `unsafe` without a written safety comment.
- C++: C++20, Qt style, no exceptions across Qt boundaries.
- Files are UTF-8, LF line endings, 4-space indentation where the tool allows it.
- Code identifiers and comments in English. No secrets, no hard-coded host paths.
- Scripts start with `#!/usr/bin/env bash` and `set -euo pipefail`.
- Comments explain *why*, not *what*. Keep functions short. One module, one job.
- Every external input (user input, file, network, kernel cmdline) is validated.

## 6. Build and test rules

- Source downloads: HTTPS from the official upstream location only. Verify the SHA-256 and/or GPG signature. Store the checksum in the download cache and manifest.
- Builds are reproducible where feasible: fixed versions, fixed `SOURCE_DATE_EPOCH`, recorded toolchain versions.
- Test output is written to `tests/results/` and summarized in `CHANGELOG.md`.
- A milestone counts as done only after: build passes, QEMU test passes, roadmap/changelog updated, Git commit created.
- Commit messages: short subject, imperative, with body explaining what and why. Stage only the files of the change.

## 7. Working with the user

- Write briefly and directly, in the user's language.
- Report only observed results. Say what was not checked or could not be tested.
- Ask only when information cannot be found locally. Otherwise make a reasonable, documented choice and continue.
- Respond in ASD-STE100 style when writing in English: short sentences, simple words, active voice.
