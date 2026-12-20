# RopaOS Dependency Manifest

Every upstream component is recorded here with version, official origin, licence and verification data.
RopaOS never inherits a distribution's repositories or prebuilt root filesystem. Build tools installed from the WSL Ubuntu repositories are **bootstrap-only**; the final RopaOS build system builds its own toolchain from pinned upstream sources.

Status: `pinned` = exact source + checksum recorded and used; `selected` = component chosen, version to pin at integration; `candidate` = under evaluation.

## Prototype (Stage 2, used now)

| Component | Version | Origin | Licence | Verified by | Purpose |
|---|---|---|---|---|---|
| Linux kernel | 6.18.68 (longterm) | https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.18.68.tar.xz | GPL-2.0-only | SHA-256 `9d7f704852de64d324b3583de3c639762895dfb4a00ef788a7109ac6591e340b` matches kernel.org `sha256sums.asc`; GPG signature file downloaded (`linux-6.18.68.tar.sign`) for verification with the kernel.org autosign key | OS kernel |
| BusyBox (static) | BusyBox v1.37.0, Ubuntu package `busybox-static` `1:1.37.0-7ubuntu1`, binary SHA-256 `df12634c17fcdca839ae5dc47d7627b7558511f7645de7c99ccf097a0f28ed5b` | WSL bootstrap repository (prototype only) | GPL-2.0-only | Debian/Ubuntu package signature | Shell and utilities in prototype and desktop test initramfs, including the `udhcpc` DHCP client, `ip`/`ifconfig`/`route`, `nslookup`, `ping` and `wget` used by Stage 3.1.2 network validation; must be replaced by a RopaOS-built BusyBox or own utils for reproducible release builds |

Bootstrap tools in WSL (not shipped in RopaOS): gcc, make, binutils, flex, bison, bc, libssl-dev, libelf-dev, libncurses-dev, cpio, xz-utils, zstd, xorriso, mtools, dosfstools, ovmf, qemu-system-x86, qemu-utils, busybox-static.

## Base system (target)

| Component | Version | Origin | Licence | Purpose | Status |
|---|---|---|---|---|---|
| GCC + binutils + glibc | to pin | gnu.org | GPL-3.0 / GPL-2.0 / LGPL-2.1 | RopaOS toolchain and C runtime (glibc for game/Proton compatibility) | selected |
| Linux firmware | to pin | git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git | mixed permissive + binary firmware licences | GPU/Wi-Fi/Bluetooth firmware | selected |
| systemd, udev, journald | to pin | github.com/systemd/systemd | LGPL-2.1 | Service manager, device management, logging | candidate (ADR-0007) |
| D-Bus | to pin | freedesktop.org | AFL-2.1/GPL-2.0 | IPC | selected |
| NetworkManager + wpa_supplicant | to pin | networkmanager.dev / w1.fi | GPL-2.0 / BSD | Networking, Wi-Fi | selected |
| PipeWire + WirePlumber | to pin | pipewire.org | MIT | Audio/video routing | selected |
| BlueZ | to pin | kernel.org/pub/scm/bluetooth/bluez.git | GPL-2.0 | Bluetooth | selected |
| chrony | to pin | chrony.tuxfamily.org | GPL-2.0 | Time sync | selected |
| btrfs-progs, cryptsetup, util-linux | to pin | kernel.org / gitlab.com/cryptsetup | GPL-2.0 | Filesystems, LUKS2, system tools | selected |
| CUPS + fprintd | to pin | openprinting.github.io / freedesktop.org | Apache-2.0 / MIT | Printing, fingerprint (optional) | candidate |

## Graphics and desktop

| Component | Version | Origin | Licence | Purpose | Status |
|---|---|---|---|---|---|
| Mesa (RADV, RadeonSI, ANV, lavapipe) | to pin | mesa3d.org | MIT | OpenGL/Vulkan drivers (RX 6600 uses RADV) | selected |
| Vulkan loader | to pin | KhronosGroup/Vulkan-Loader | Apache-2.0 | Vulkan API | selected |
| Wayland + wayland-protocols | to pin | gitlab.freedesktop.org/wayland | MIT | Display protocol | selected |
| Smithay | to pin | github.com/Smithay/smithay | MIT | Rust Wayland compositor framework | selected |
| Qt 6 | to pin | qt.io (LGPLv3 sources) | LGPL-3.0 / GPL | Shell, dock, greeter, application UI | selected |
| libinput, libdrm, xkbcommon | to pin | freedesktop.org | MIT | Input, DRM, keyboard | selected |
| XWayland | to pin | x.org | MIT | Legacy X11 and Wine apps | selected |
| Fonts (Inter or similar open font) | to pin | official font source | OFL-1.1 | RopaOS typography | candidate |

## Applications and libraries

| Component | Version | Origin | Licence | Purpose | Status |
|---|---|---|---|---|---|
| FFmpeg | to pin | ffmpeg.org | LGPL/GPL (build config decides) | Media decode/encode for Ropa Player, recorder | selected |
| libmpv (optional) | to pin | mpv.io | GPL/LGPL | Playback backend option | candidate |
| QEMU / KVM | to pin | qemu.org | GPL-2.0 | Ropa Virtual VMs (uses kernel KVM) | selected |
| OpenSSH (keys/protocol reference), libssh2 or russh | to pin | openssh.com / libssh2.org | BSD | Ropa Connect SSH/SFTP (crypto from audited library) | candidate |
| ClamAV | to pin | clamav.net | GPL-2.0 | Signature malware scanning in Ropa Shield | selected |
| YARA | to pin | virustotal.github.io/yara | BSD-3-Clause | Rule-based scanning | selected |
| nftables | to pin | netfilter.org | GPL-2.0 | Firewall | selected |
| Tor | to pin | torproject.org | BSD-3-Clause | Private Mode routing | selected |
| bubblewrap | to pin | github.com/containers/bubblewrap | LGPL-2.1 | App sandboxing | selected |
| AppArmor | to pin | gitlab.com/apparmor/apparmor | GPL-2.0 | Service confinement | candidate |
| libsodium or OpenSSL | to pin | libsodium.org / openssl.org | ISC / Apache-2.0 | Ed25519 signatures, key handling | selected |
| Flatpak + OSTree | to pin | flatpak.org / ostreedev.github.io/ostree | LGPL-2.1 | Ropa Store app sandbox/runtime | selected |
| Wine (staging) / Proton | to pin | winelib.org / ValveSoftware/Proton | LGPL-2.1 / GPL-3.0 | Windows compatibility | selected |
| DXVK / VKD3D-Proton | to pin | github.com/doitsujin/dxvk / HansKristian-Work/vkd3d-proton | zlib / LGPL-2.1 | D3D11/D3D12 over Vulkan | selected |
| gamescope (optional) | to pin | github.com/ValveSoftware/gamescope | MIT | Gaming mode microcompositor | candidate |
| MangoHud (optional) | to pin | github.com/flightlessmango/MangoHud | MIT | FPS/performance overlay | candidate |
| power-profiles-daemon | to pin | gitlab.freedesktop.org/upower/power-profiles-daemon | GPL-3.0 | Power/performance profiles | candidate |
| smartmontools, nvme-cli | to pin | smartmontools.org / nvmexpress.org | GPL / GPL | Disk diagnostics | selected |

## Build/test bootstrap tools (WSL host only, not shipped)

| Tool | Installed version (2026-12-19) |
|---|---|
| Ubuntu WSL | 26.04.1 LTS (resolute) |
| gcc (WSL) | see `docs/ENVIRONMENT.md` |
| QEMU | 10.2.1 (WSL) |
| OVMF | edk2 package (WSL) |
| xorriso | 1.5.6 (WSL) |
| Host Rust | 1.99.1 |
| Host CMake | 4.4.4 |
| Host Python | 3.15.0 |
| Host Git | 2.56.0.windows.2 |
| Ollama | 0.40.19 (server not running at inspection) |

Exact WSL tool versions are recorded in `docs/ENVIRONMENT.md` and appended to the build manifest by the prototype build script.
