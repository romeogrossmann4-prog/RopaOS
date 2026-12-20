# RopaOS Risk Assessment

Scale: likelihood (L) and impact (I): low / medium / high.

| # | Risk | L | I | Mitigation |
|---|---|---|---|---|
| R1 | Project scope is far larger than one session or one small team; features arrive late or incomplete | high | high | Staged roadmap, milestone releases, working prototype early, honest roadmaps; do not claim undone features |
| R2 | Kernel/GPU driver regressions on new hardware (RX 6600 target) | medium | high | Pin LTS kernel, test on reference RX 6600 machine early, keep known-good builds, regression test matrix |
| R3 | Long kernel/toolchain build times slow down iteration | medium | medium | Fast prototype kernel config; ccache/toolchain caching; incremental builds; local NVMe |
| R4 | Secure Boot key management errors or leaked private keys | medium | high | Offline key ceremony, separate dev/release keys, keys never in Git, documented rotation and recovery |
| R5 | Update or installer destroys user data | low | high | Explicit confirmation, A/B slots, never overwrite last good slot, dry-run in QEMU, installer verification step |
| R6 | Wine/Proton compatibility gaps, anti-cheat/DRM failures | high | medium | Honest compatibility ratings in Store; document unsupported classes; per-app profiles; no false promises |
| R7 | Security claims exceed actual evidence | medium | high | Tests for every control, independent review before release, clear "known limits" section |
| R8 | Network leak in Private Mode (Tor kill switch failure) | medium | high | Default-deny nftables rules, leak tests in CI/QEMU, kill-switch design review, no claim of guaranteed anonymity |
| R9 | Malware scanning false sense of security | medium | medium | ClamAV+YARA + behaviour rules, clear wording, no "100% protection" claims |
| R10 | Vision/performance conflict in Liquid Glass animations | medium | medium | Design tokens with reduced blur/opacity options; automatic performance mode during games; measure frame times |
| R11 | Build not reproducible due to varying timestamps/versions/paths | medium | medium | Fixed versions, SOURCE_DATE_EPOCH, clean build environments, manifest with checksums, verify twice |
| R12 | Dependency licences conflict with RopaOS distribution | medium | medium | Licence field in manifest, legal review of bundled components, no proprietary bundling without licence |
| R13 | Hardware compatibility tested only in QEMU | high | medium | QEMU first, then controlled physical tests on reference machine, publish supported/untested lists |
| R14 | WSL2 bootstrap environment mistaken for RopaOS base | low | medium | Documented clearly; final builds use RopaOS toolchain; no Ubuntu packages in shipped rootfs |
| R15 | Local AI or coding tools send project data to cloud | medium | medium | Disclose remote inference; prefer local Ollama; no secrets in prompts |
| R16 | Disk space exhaustion (host C: has ~150 GB free, WSL VHD grows) | medium | medium | Keep build cache small, prune unnecessary outputs, monitor disk, keep kernel source clean |
| R17 | Critical system process killed by Task Manager | low | medium | Protect PID 1, kernel threads and critical services; confirmation dialogs |
| R18 | Clipboard/notification daemon leaks sensitive data | low | high | Privacy mode, sensitive-app exclusion, expiry, no network access for clipboard daemon, opt-in encrypted persistence |
| R19 | Initramfs-only PID 1 lacks general child reaping and service supervision; orphaned processes become zombies | high | high | Stage 3.2 A: `SIGCHLD` reaping, systemd as PID 1 on the real root (ADR-0007) |
| R20 | Shutdown powers off without stopping children or unmounting (data loss on writable root) | medium | high | Stage 3.2 A: ordered shutdown, SIGTERM children, sync, unmount; systemd shutdown once root image exists |
| R21 | Kernel modules and GPU firmware are not shipped in the ISO; amdgpu cannot load | high | high | Stage 3.2 A: `modules_install` + linux-firmware amdgpu subset in the root image; test RX 6600 on hardware |
| R22 | Boot-once DHCP has no lease renewal or hotplug, so the network can stop after lease expiry | medium | high | Stage 3.2 A: systemd-networkd/resolved with DHCP renewal; link-change handling; keep DNS from DHCP only |
| R23 | Untrusted DHCP lease data is written to `resolv.conf` and the info file with partial validation | low | medium | Validate IP, subnet, router, DNS, and domain characters; cap list lengths; write managed resolver config (Stage 3.2 A) |
| R24 | Unauthenticated root console shell; no user model | high | high | Stage 3.2 F: PAM login, non-root session, greeter; keep a documented recovery path |
| R25 | `CONFIG_CMDLINE_OVERRIDE=y` blocks RopaBoot/UKI parameters and Private Mode | medium | high | Switch to extendable or built-in cmdline before RopaBoot and Private Mode |
| R26 | Graphics tests use `-display none` and cannot see visible output; graphics userspace is absent | high | medium | Stage 3.2 B/G: DRM/input probes, graphical display backend, screenshot/pixel checks |
| R27 | No recovery shell if initramfs or `/bin/sh` is broken; mount failures only warn | medium | medium | Stage 3.2 A: checked console, minimal diagnostic path, documented recovery |
| R28 | No firewall, time sync, or entropy seed; HTTPS/certificates and network isolation are not ready | medium | medium | Stage 3.2 G: nftables default-deny inbound, chrony, seed file; explicit untested security claims |

## Assumptions

- The Windows host keeps virtualization enabled so WSL2 `/dev/kvm` and QEMU acceleration work.
- Official upstream download servers remain reachable for verified source downloads.
- Founders choose the project licence and own signing keys before any public release.
- Hardware availability for physical testing (reference machine and USB stick) is under user control; no destructive host operations are performed.
