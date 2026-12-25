# Security Policy

RopaOS is in early development. No release has been published. Security
features described in the architecture documents are plans or work in progress
unless the roadmap marks them as done and verified.

## Reporting a vulnerability

Please report security vulnerabilities privately. Do not open a public issue
for a vulnerability.

**Preferred method:** use GitHub private vulnerability reporting for the
RopaOS repository:

<https://github.com/romeogrossmann4-prog/RopaOS/security/advisories/new>

This feature is provided by GitHub for public repositories. The project
maintainers have not yet confirmed that private vulnerability reporting is
enabled in the repository settings. If the link does not work, open a minimal
public issue that says only that you want to report a security issue privately,
and a maintainer will provide a private channel.

Do not put vulnerability details, exploit code or personal data in a public
issue.

## What to include

- A description of the issue and its impact.
- The affected commit or version.
- Steps to reproduce, or a small proof of concept if it is safe.
- The environment you used (QEMU version, host, configuration).
- Any suggested fix or mitigation, if you have one.

## Scope

In scope:

- The build scripts in `scripts/` and the pinned source manifest.
- `init/ropa-init.c` and the network boot scripts in `init/`.
- The runtime configuration in `system/rootfs/`.
- Any code in this repository that is part of RopaOS.

Out of scope for this repository:

- Vulnerabilities in upstream components (Linux kernel, systemd, Mesa, BusyBox,
  glibc, Wayland, etc.). Report those to the upstream project. You may also
  inform us so we can update the pinned version.
- QEMU, OVMF or WSL host issues.
- Attacks that need physical access to the development computer.

## Our process

- We aim to acknowledge a report within a reasonable time, but the project is
  maintained by a small team in early development, so no response time is
  guaranteed.
- We will investigate, confirm the issue, and agree on a disclosure plan with
  you.
- We will credit reporters unless you prefer to stay anonymous.
- Please give us time to fix the issue before public disclosure.

## Current security state (honest summary)

- There is no Secure Boot, no image signing and no encryption in the current
  artifacts.
- Kernel source is verified by SHA-256; GPG signature verification is not yet
  automated.
- The prototype boots to an unauthenticated root console shell.
- The Stage 3.2 Milestone A root filesystem source locks the root account and
  replaces the console shell with a serial login, but that build and its tests
  are not yet verified.
- Do not use current RopaOS images for sensitive data or production use.
