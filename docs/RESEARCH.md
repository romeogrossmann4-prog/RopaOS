# Technical Research Notes

Date: 2026-12-19. These notes summarize established practice and the RopaOS direction for each area.
"Established" = production-proven components and standards. "Experimental" = not ready to base a product release on.

## 1. Kernel architecture

- **Established:** Upstream Linux longterm branches (6.18.x, 6.12.x, 6.6.x; kernel.org lists 6.18.68 as longterm and 7.3.9 as current stable on 2026-12-19). Longterm branches receive security and bug fixes. Building from source with a custom config is normal practice.
- **Experimental for a product:** a new general-purpose kernel (no GPU/network/storage driver ecosystem, no Wine/Proton compatibility).
- **RopaOS:** upstream Linux 6.18.x LTS, own config/patch/signing process. Custom kernel = research only.

## 2. Boot chain: UEFI and bootloaders

- **Established:** UEFI with GPT and an EFI System Partition (FAT32). UEFI applications are PE32+ executables stored at `\EFI\BOOT\BOOTX64.EFI` (removable media path) or registered with `LoadImage`/boot variables.
- **Established:** The Linux kernel's EFI stub (`CONFIG_EFI_STUB=y`) lets the kernel itself be a valid UEFI executable (`bzImage` copied as `BOOTX64.EFI`). This is used by the Stage 2 prototype.
- **Established:** Unified Kernel Images (UKI) combine kernel, initramfs and cmdline into one signed PE file. systemd-stub implements this; RopaOS can implement an own stub/boot manager in Rust (`uefi` crate).
- **Established:** UEFI Secure Boot verifies PE signatures against `db`; `KEK` manages `db`; `PK` manages `KEK`. Custom-key enrollment (Setup Mode / `KeyTool` / OVMF secboot vars) is required for an independent OS.
- **Established:** Boot counting in UEFI variables or on the ESP for automatic rollback (systemd-boot boot counting is the reference design).
- **RopaOS:** own `RopaBoot` UEFI boot manager (menu, signature verification, cmdline, A/B slot selection, boot counting). Prototype uses the Linux EFI stub directly; no GRUB or distribution bootloader is used.

## 3. ISO generation and USB boot

- **Established:** `xorriso -as mkisofs` creates ISO 9660 images with Rock Ridge/Joliet and El Torito boot entries. For UEFI boot, the boot image is a FAT image (ESP image) containing `EFI/BOOT/BOOTX64.EFI`, marked with El Torito platform EFI.
- **Established:** `-isohybrid-gpt-basdat` adds a GPT partition table and protective/hybrid entries so that the same ISO can be written to USB with tools like Rufus or `dd` and booted via UEFI.
- **RopaOS:** takes this route for `RopaOS.iso`. The ISO is tested in QEMU with OVMF before release. Real USB tests on the reference PC follow later.

## 4. Filesystems and storage

- **Established:** FAT32 ESP (UEFI requirement), ext4 (mature, simple), btrfs (subvolumes, snapshots, compression, checksums, scrub), XFS (large filesystems).
- **Established:** zram swap for memory pressure without disk wear.
- **RopaOS:** FAT32 ESP + btrfs root/state/home with subvolumes, zram swap, LUKS2 full-disk encryption. btrfs snapshots support rollback and A/B slots (ADR-0004, ADR-0008).

## 5. Init and services

- **Established:** Linux initramfs (cpio newc archive, built into the kernel or loaded as initrd), `switch_root`, systemd as service manager with cgroups, socket activation, sandboxing directives and journald.
- **Established:** D-Bus for system/user IPC; portals for sandboxed applications.
- **RopaOS:** own `ropa-init` for early boot/initramfs (control, unlock, verify, recovery). Upstream systemd from source on the real root, configured with hardened RopaOS units (ADR-0007 proposed).

## 6. Graphics, Wayland and desktop

- **Established:** Wayland compositor protocols (`wlr-layer-shell`, `xdg-shell`, `xdg-decoration`, `ext-output`/`wlr-output-management`, screen copy, fractional scale, idle notify, input method). Smithay (Rust) and wlroots (C) are the two main compositor frameworks. libinput/xkbcommon handle input.
- **Established:** Mesa RADV for AMD Vulkan (RX 6600 is RDNA2, well supported), RadeonSI for OpenGL, ANV for Intel, lavapipe as software Vulkan. amdgpu kernel driver.
- **Established:** XWayland keeps X11 applications and Wine working.
- **Established:** Qt 6 / QML is a mature toolkit for styled, animated desktop UIs (LGPLv3/GPL or commercial licence; RopaOS uses the open-source licence terms).
- **Design research (to be done at Stage 3 start):** study Apple's Liquid Glass / macOS Dock conventions, Windows 11 Fluent conventions, KDE/GNOME Wayland shells and current translucent UI practice to write the original RopaOS design system. Do not copy assets.
- **RopaOS:** Ropa Compositor (Rust/Smithay) with own window management; Ropa Shell and Ropa Dock in Qt 6/QML using layer-shell; original Liquid Glass black/red design tokens (ADR-0003).

## 7. Virtualization

- **Established:** KVM (kernel) + QEMU (device emulation) + QMP (management protocol) for VM lifecycle, snapshots (qcow2 internal/external), virtio devices, SPICE/VNC display, USB passthrough. KVM requires virtualization extensions; WSL2 exposes `/dev/kvm` on this machine.
- **Established:** bubblewrap/Landlock/seccomp for lightweight application sandboxing without a full VM.
- **RopaOS:** Ropa Virtual uses QEMU/KVM managed by an own backend (no libvirt dependency needed). Ropa Virtual includes a lightweight sandbox mode for untrusted apps.

## 8. Windows compatibility

- **Established:** Wine translates Windows API calls to POSIX; Proton is Valve's Wine-based runtime for Steam with DXVK (D3D9-11 to Vulkan), VKD3D-Proton (D3D12 to Vulkan), FSync/NTSync, Esync. Winetricks installs runtime dependencies. Bottles-style prefix managers isolate apps.
- **Limits (established):** kernel-level anti-cheat, some DRM and kernel drivers do not work. Compatibility must be rated per app and tested.
- **RopaOS:** Wine (staging)/Proton stack built and integrated; RopaCompat manager creates isolated prefixes; Ropa Store and the compatibility manager show honest ratings (Fully tested / Mostly compatible / Partially compatible / Not compatible / Untested). Proton requires Steam; the Steam client and Proton runtime come from the user's official Steam installation/Valve distribution, not bundled by RopaOS.

## 9. Media playback

- **Established:** FFmpeg for decoding/encoding (H.264, HEVC, AV1, VP9 ...), VA-API for hardware decode on AMD/Intel, Vulkan/OpenGL video output, libmpv as a playback engine option. Patent-licensed codecs (H.264/HEVC) legal notes apply depending on jurisdiction.
- **RopaOS:** Ropa Player built on FFmpeg (and optionally libmpv), PipeWire audio, VA-API hardware acceleration, Qt 6 UI.

## 10. Security primitives

- **Established:** Secure Boot (custom keys), LUKS2 with Argon2id, dm-verity, TPM 2.0 sealing (optional), Linux Security Modules (AppArmor/SELinux), Landlock, seccomp-bpf, capabilities, namespaces (bubblewrap), nftables, DNS-over-TLS, Tor, Ed25519 signatures (libsodium/OpenSSL), ClamAV signatures, YARA rules.
- **Experimental/limited:** eBPF-based behavioural detection is powerful but complex and kernel-version sensitive; RopaOS starts with fanotify/audit/journal + ClamAV/YARA and treats eBPF as a later enhancement.
- **RopaOS:** defence in depth; never claim 100% malware detection or anonymity. See `ARCHITECTURE.md` §3.5 and `RISKS.md`.

## 11. Packaging and updates

- **Established:** A/B (dual-slot) image-based updates with atomic switch and boot-count rollback; signed update metadata; Flatpak + OSTree for sandboxed desktop apps; Ed25519 (`minisign` style) signatures.
- **RopaOS:** immutable system image, A/B slots, signed manifests, Ropa Update daemon; native `.rpk` packages and Flatpak (ADR-0004, ADR-0005).

## 12. Build systems and reproducibility

- **Established:** Buildroot/LFS-style cross-builds from source; deterministic archives (`SOURCE_DATE_EPOCH`, sorted file lists, fixed ownership/timestamps); source manifests with checksums and GPG verification; reproducible-builds.org practices.
- **RopaOS:** own local build pipeline and manifest; reproducible artifacts recorded in `BUILD-MANIFEST.txt`; bootstrap toolchain replaced by a RopaOS-built GCC/binutils/glibc toolchain in later stages.

## 13. Official references

- kernel.org releases: https://www.kernel.org/releases.json
- Linux kernel admin guide (initramfs, EFI stub, cmdline): https://docs.kernel.org/admin-guide/
- UEFI specification: https://uefi.org/specifications
- systemd (stub/UKI, boot counting, sandboxing): https://www.freedesktop.org/software/systemd/man/latest/
- Wayland protocols: https://wayland.freedesktop.org/
- Smithay: https://github.com/Smithay/smithay
- Mesa: https://docs.mesa3d.org/
- Wine: https://www.winehq.org/ ; Proton: https://github.com/ValveSoftware/Proton
- DXVK: https://github.com/doitsujin/dxvk ; VKD3D-Proton: https://github.com/HansKristian-Work/vkd3d-proton
- QEMU: https://www.qemu.org/docs/master/
- Flatpak: https://docs.flatpak.org/
- Tor: https://community.torproject.org/
- ClamAV: https://docs.clamav.net/ ; YARA: https://yara.readthedocs.io/
- reproducible-builds: https://reproducible-builds.org/docs/
