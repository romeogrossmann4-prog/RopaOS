# GitHub Milestones and Issues Plan

Status: prepared only. The GitHub CLI (`gh`) is not installed on the current
development host, so nothing was created on GitHub. Use the commands below from
a machine with authenticated `gh` access. Commands create items without
guessing; check for duplicates first as shown.

Repository: `romeogrossmann4-prog/RopaOS`

## 1. Milestones

| Milestone | Title | Description |
|---|---|---|
| Stage 3.2 A | `Stage 3.2 A — Root filesystem handoff` | Complete and verify the desktop root filesystem build: SquashFS + tmpfs overlay, systemd handoff, modules/firmware, networkd/resolved, host and QEMU tests passing. |
| Stage 3.2 B | `Stage 3.2 B — DRM and input access` | Verify unprivileged DRM/KMS and input via logind/udev; DRM and input probes; Mesa GBM/EGL. |
| Stage 3.2 C | `Stage 3.2 C — Smithay compositor` | Rust/Smithay compositor starts as non-root, takes DRM master, renders a frame, handles input. |
| Stage 3.2 D | `Stage 3.2 D — Ropa Shell` | Qt 6/QML layer-shell panel with clock and workspace indicator. |
| Stage 3.2 E | `Stage 3.2 E — Ropa Dock` | Centered layer-shell dock with pinned/running apps and styling fallback. |
| Stage 3.2 F | `Stage 3.2 F — Login and session` | PAM login, greeter, non-root session, logout/lock; remove unauthenticated root shell. |
| Stage 3.2 G | `Stage 3.2 G — First graphical Live ISO` | One ISO boots to a graphical session in QEMU; firewall, time sync, reproducibility pass. |
| Later | `M2 — Alpha: First Boot` | RopaBoot, installer, persistence, hardware validation. |
| Later | `M3 — Beta: Full Desktop` | Core apps, store, packages, updates, gaming compatibility. |
| Later | `M4 — RC: Complete System` | Security, recovery, updates, driver manager, hardware tests. |
| Later | `M5 — 1.0 — Public Release` | Reproducible signed release and documentation. |

## 2. Issues

### Milestone: Stage 3.2 A

1. **Complete Milestone A build** — Finish `scripts/build-rootfs.sh` through
   LLVM, Mesa, BusyBox, initramfs, firmware, kernel, finalize, SquashFS and ISO.
   Produce `rootfs-desktop-a.squashfs` and `RopaOS-Desktop-A.iso`.
2. **Run and pass `scripts/test-rootfs.sh`** — Record the host check output in
   `tests/results/` and update `tests/README.md` and `CHANGELOG.md`.
3. **Run and pass `scripts/test-desktop-rootfs-boot.sh`** — Record the QEMU
   serial evidence and the boot test result.
4. **Verify kernel modules and AMDGPU firmware in the image** — Confirm module
   vermagic, `modprobe` from the root image, udev autoload, and the Navi 23
   firmware checksum list. Hardware load on RX 6600 remains untested.
5. **Verify networkd/resolved DHCP renewal** — Confirm DHCP lease acquisition,
   renewal and DNS from DHCP option 6 in QEMU. No static DNS server.
6. **Update docs after Milestone A passes** — Mark Milestone A done in
   `ROADMAP.md`, `CHANGELOG.md`, `architecture/ARCHITECTURE.md`,
   `docs/DESKTOP-READINESS.md` and `docs/ROOTFS.md` with real results.

### Milestone: Stage 3.2 B

7. **DRM and input probes** — Add non-root probe tools that open DRM and input
   devices through logind/udev, with QEMU graphical output evidence.
8. **Mesa GBM/EGL render check** — Verify buffer allocation and offscreen or
   GBM rendering with llvmpipe in QEMU.

### Milestone: Stage 3.2 C

9. **Rust toolchain and vendored crates** — Pin Rust and crate sources in the
   manifest and build the first Smithay compositor.
10. **Compositor DRM/EGL backend and input seat** — Start as a non-root user,
    render a visible frame and dispatch input.

### Milestone: Stage 3.2 D / E / F

11. **Ropa Shell layer-shell panel** — Qt 6/QML panel with font stack and
    screenshot check.
12. **Ropa Dock layer-shell client** — Centered dock, app launch request, solid
    fallback when blur is unavailable.
13. **Login and session management** — PAM, shadow, greeter, `ropas-session`,
    non-root session, logout and lock.

### Milestone: Stage 3.2 G

14. **Graphical Live ISO test** — Add screenshot/pixel check, input test,
    unchanged disk check, firewall and time sync.
15. **Reproducibility pass** — Fixed timestamps for cpio, SquashFS and ISO;
    rebuild twice and record hashes.

### Cross-cutting / later

16. **Switch to extendable kernel cmdline** — Replace
    `CONFIG_CMDLINE_OVERRIDE=y` before RopaBoot and Private Mode.
17. **Automate kernel source GPG verification** — Add GPG signature check to
    the prototype and desktop build scripts.
18. **RopaBoot UEFI boot manager** — Menu, cmdline passing, boot counting and
    signature checks.
19. **Graphical installer** — GPT, ESP, btrfs, LUKS2, bootloader and user setup
    with QEMU dry-run tests.
20. **Physical hardware validation** — Boot on the reference Ryzen 5 5600 /
    RX 6600 / NVMe machine from USB and record results.
21. **Gaming and Windows compatibility stack** — Wine/Proton, DXVK, VKD3D,
    Vulkan and per-app profiles with honest compatibility notes.
22. **Choose and apply the project licence** — Founders decide; add `LICENSE`
    and update `README.md`, `docs/LICENSING.md` and contributor terms.

## 3. Commands

Run after `gh auth login` from the repository. The commands skip existing
milestones and issues with the same title.

```bash
# Check for existing milestones and issues first
gh api repos/romeogrossmann4-prog/RopaOS/milestones --jq '.[].title'
gh issue list --state all --limit 100 --json title --jq '.[].title'

# Create milestones only if missing
create_ms() {
  title="$1"; desc="$2"
  gh api repos/romeogrossmann4-prog/RopaOS/milestones \
    --jq '.[].title' | grep -qxF "$title" && return 0
  gh api repos/romeogrossmann4-prog/RopaOS/milestones \
    -f title="$title" -f description="$desc" -f state=open >/dev/null
}
create_ms "Stage 3.2 A — Root filesystem handoff" "Complete and verify the desktop root filesystem build and handoff."
create_ms "Stage 3.2 B — DRM and input access" "Unprivileged DRM/KMS and input via logind/udev; DRM and input probes."
create_ms "Stage 3.2 C — Smithay compositor" "Rust/Smithay compositor with DRM/EGL backend and input."
create_ms "Stage 3.2 D — Ropa Shell" "Qt 6/QML layer-shell panel."
create_ms "Stage 3.2 E — Ropa Dock" "Centered layer-shell dock."
create_ms "Stage 3.2 F — Login and session" "PAM login, greeter, non-root session."
create_ms "Stage 3.2 G — First graphical Live ISO" "Graphical QEMU test, firewall, time sync, reproducibility."
create_ms "M2 — Alpha: First Boot" "RopaBoot, installer, persistence, hardware validation."
create_ms "M3 — Beta: Full Desktop" "Core apps, store, packages, updates, gaming compatibility."
create_ms "M4 — RC: Complete System" "Security, recovery, updates, driver manager, hardware tests."
create_ms "M5 — 1.0 — Public Release" "Reproducible signed release and documentation."

# Create one issue without duplicates
create_issue() {
  title="$1"; milestone="$2"; body="$3"
  gh issue list --state all --limit 200 --json title --jq '.[].title' \
    | grep -qxF "$title" && return 0
  gh issue create --title "$title" --milestone "$milestone" --body "$body"
}

create_issue "Complete Milestone A rootfs build" "Stage 3.2 A — Root filesystem handoff" \
  "Finish scripts/build-rootfs.sh through LLVM, Mesa, BusyBox, initramfs, firmware, kernel, finalize, SquashFS and ISO. Produce rootfs-desktop-a.squashfs and RopaOS-Desktop-A.iso."
create_issue "Run and pass scripts/test-rootfs.sh" "Stage 3.2 A — Root filesystem handoff" \
  "Run the host-side rootfs checks. Record output in tests/results/ and update tests/README.md and CHANGELOG.md."
create_issue "Run and pass scripts/test-desktop-rootfs-boot.sh" "Stage 3.2 A — Root filesystem handoff" \
  "Run the QEMU/OVMF boot test and record the serial evidence and result."
create_issue "Verify modules and AMDGPU firmware in the image" "Stage 3.2 A — Root filesystem handoff" \
  "Confirm module vermagic, modprobe from the root image, udev autoload, and Navi 23 firmware checksums. Hardware load on RX 6600 stays untested."
create_issue "Verify networkd/resolved DHCP renewal" "Stage 3.2 A — Root filesystem handoff" \
  "Confirm DHCP lease acquisition, renewal and DNS from DHCP option 6 in QEMU. No static DNS server."
create_issue "Update docs after Milestone A passes" "Stage 3.2 A — Root filesystem handoff" \
  "Mark Milestone A done in ROADMAP.md, CHANGELOG.md, architecture/ARCHITECTURE.md, docs/DESKTOP-READINESS.md and docs/ROOTFS.md with real results."
create_issue "Add DRM and input probes" "Stage 3.2 B — DRM and input access" \
  "Add non-root probe tools that open DRM and input devices through logind/udev, with QEMU graphical output evidence."
create_issue "Verify Mesa GBM/EGL render" "Stage 3.2 B — DRM and input access" \
  "Verify buffer allocation and offscreen or GBM rendering with llvmpipe in QEMU."
create_issue "Pin Rust toolchain and vendored crates" "Stage 3.2 C — Smithay compositor" \
  "Pin Rust and crate sources in the manifest and prepare the first Smithay compositor build."
create_issue "Compositor DRM/EGL backend and input seat" "Stage 3.2 C — Smithay compositor" \
  "Start as a non-root user, render a visible frame and dispatch input."
create_issue "Ropa Shell layer-shell panel" "Stage 3.2 D — Ropa Shell" \
  "Qt 6/QML panel with font stack and screenshot check."
create_issue "Ropa Dock layer-shell client" "Stage 3.2 E — Ropa Dock" \
  "Centered dock, app launch request, solid fallback when blur is unavailable."
create_issue "Login and session management" "Stage 3.2 F — Login and session" \
  "PAM, shadow, greeter, ropas-session, non-root session, logout and lock."
create_issue "Graphical Live ISO test" "Stage 3.2 G — First graphical Live ISO" \
  "Add screenshot/pixel check, input test, unchanged disk check, firewall and time sync."
create_issue "Reproducibility pass" "Stage 3.2 G — First graphical Live ISO" \
  "Fixed timestamps for cpio, SquashFS and ISO; rebuild twice and record hashes."
create_issue "Switch to extendable kernel cmdline" "" \
  "Replace CONFIG_CMDLINE_OVERRIDE=y before RopaBoot and Private Mode."
create_issue "Automate kernel source GPG verification" "" \
  "Add GPG signature check to the prototype and desktop build scripts."
create_issue "RopaBoot UEFI boot manager" "M2 — Alpha: First Boot" \
  "Menu, cmdline passing, boot counting and signature checks."
create_issue "Graphical installer" "M2 — Alpha: First Boot" \
  "GPT, ESP, btrfs, LUKS2, bootloader and user setup with QEMU dry-run tests."
create_issue "Physical hardware validation" "M2 — Alpha: First Boot" \
  "Boot on the reference Ryzen 5 5600 / RX 6600 / NVMe machine from USB and record results."
create_issue "Gaming and Windows compatibility stack" "M3 — Beta: Full Desktop" \
  "Wine/Proton, DXVK, VKD3D, Vulkan and per-app profiles with honest compatibility notes."
create_issue "Choose and apply the project licence" "M5 — 1.0 — Public Release" \
  "Founders decide; add LICENSE and update README.md, docs/LICENSING.md and contributor terms."
```
