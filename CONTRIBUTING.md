# Contributing to RopaOS

Thank you for your interest in RopaOS. This document explains how to develop,
build, test and contribute. Read [AGENTS.md](AGENTS.md) first: its rules are
binding for everyone.

By contributing, you agree that your contributions are your own work and may be
used under the project's final licence once selected. The project licence for
original code is still pending founder approval; see
[docs/LICENSING.md](docs/LICENSING.md).

## Local development

- Use the repository's own scripts. Do not introduce a new build system or a
  new dependency without a reason.
- All builds run locally on your computer. Do not use cloud build services,
  remote build servers or CI to build images.
- Heavy build caches stay in WSL local storage (`/root/.cache/ropos-build`).
  Project outputs go to `build/` and are not committed.
- Keep temporary files in the system temp directory, not in the repository.
- Do not modify the Windows bootloader, host disks or host settings.
- Never commit secrets, passwords, private keys, ISO images or logs with
  personal data.

## Branch naming

Use short, descriptive branches from `main`:

| Type | Pattern | Example |
|---|---|---|
| Feature | `feature/<short-name>` | `feature/rootfs-selftest` |
| Fix | `fix/<short-name>` | `fix/network-lease-validation` |
| Documentation | `docs/<short-name>` | `docs/contributing-guide` |
| Build or tooling | `build/<short-name>` | `build/pin-mesa-version` |

One topic per branch. Keep branches small and focused.

## Commit conventions

- Write a short imperative subject line, 72 characters or less.
- Add a body that explains **what** changed and **why**.
- Use one commit for one logical change. Do not mix documentation with
  functional code unless the change requires both.
- Stage only the files of your change.
- Do not rewrite history or force-push branches that others use.
- Reference the stage or milestone, for example:
  `Stage 3.2 A: fix rootfs signal handling`.

Example:

```text
Stage 3.2 A: fix rootfs overlay mount order

Mount the SquashFS lower layer before creating the tmpfs upper directory.
The previous order failed when /overlay was not yet available.
```

## Pull request process

1. Open an issue first for large changes, new features or architectural
   changes.
2. Create a branch from the current `main`.
3. Make the change and run the relevant checks locally.
4. Open a pull request and fill in the pull request template.
5. Describe what you changed, how you tested it, and what you did **not** test.
6. Keep the pull request focused. One topic per pull request.
7. A maintainer reviews the change. Address review comments in new commits.
8. The change merges only after the build and test requirements below are met,
   or the maintainer accepts a clear reason why a check could not run.

## Build and test requirements

Every pull request must state which checks were run and show the actual result.

- Shell scripts: `bash -n <script>` must pass for every changed script.
- C code: must compile with `-Wall -Wextra -Werror`.
- Documentation-only changes: check Markdown links and referenced paths.
- Functional changes: run the focused test that covers the change.
  - Prototype boot: `./scripts/test-boot.sh`
  - Stage 3.1 desktop kernel and network: `./scripts/test-desktop-boot.sh`
  - Stage 3.2 Milestone A host checks: `./scripts/test-rootfs.sh`
  - Stage 3.2 Milestone A QEMU boot: `./scripts/test-desktop-rootfs-boot.sh`
- Do not claim a build, boot or test passed without checking the actual output.
- If you could not run a test, say so. Do not weaken a test or hide an error.
- Do not upload build artifacts, ISO images or private data.

A milestone is done only after: the build passes, the QEMU test passes,
`ROADMAP.md` and `CHANGELOG.md` are updated, and a Git commit exists.

## Documentation expectations

- Keep documentation current in the same change as the code.
- Update `ROADMAP.md` for status and milestone changes.
- Update `CHANGELOG.md` for every notable change.
- Update the relevant `architecture/` file for design or dependency changes.
- Record every new upstream component in `architecture/DEPENDENCIES.md` (or the
  pinned manifest, where one exists) with version, origin, licence and SHA-256.
- Separate current implementation from future design. Mark unimplemented work
  as planned.
- Write in clear English, short sentences, active voice. Use UTF-8 and LF line
  endings.
- Do not invent benchmarks, test results or hardware support.

## Coding standards

See [AGENTS.md](AGENTS.md) section 5 for the full rules. The main points:

- C11 for initramfs and small system code; Rust for daemons and the compositor;
  C++20/Qt 6/QML for GUI apps; Python only for build tooling; Bash only for
  build and test scripts.
- Scripts start with `#!/usr/bin/env bash` and `set -euo pipefail`.
- Comments explain *why*, not *what*.
- Check every external input and every syscall result.
- No hard-coded host paths in shipped files.

## Reporting bugs and requesting features

Use the GitHub issue templates in `.github/ISSUE_TEMPLATE/`. For security
issues, follow [SECURITY.md](SECURITY.md) and do not open a public issue.
