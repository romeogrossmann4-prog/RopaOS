# RopaOS Diagrams

## Boot chain (target 1.0)

```mermaid
flowchart TD
    F[UEFI firmware<br/>Secure Boot db/KEK/PK] -->|verifies signature| B[RopaBoot<br/>own UEFI boot manager]
    B -->|menu: RopaOS / Private Mode / Recovery / previous| S{Select A/B slot<br/>boot counter}
    S -->|signature OK| U[UKI: kernel + initramfs + cmdline]
    S -->|boot counter exceeded| P[Previous working slot]
    U --> K[Linux 6.18 LTS<br/>RopaOS config]
    K --> I[ropa-init<br/>initramfs PID 1]
    I --> M[Mounts, LUKS2 unlock,<br/>dm-verity check, switch_root]
    M --> D[systemd + RopaOS units]
    D --> G[Ropa Greeter<br/>login screen]
    G --> SE[ropa-session]
    SE --> C[Ropa Compositor]
    C --> SH[Ropa Shell + Ropa Dock]
    SH --> A[Applications]
```

## Prototype boot chain (Stage 2, implemented)

```mermaid
flowchart LR
    O[OVMF UEFI firmware] --> E[El Torito ESP<br/>EFI/BOOT/BOOTX64.EFI = bzImage]
    E --> K[Linux 6.18.68<br/>prototype config]
    K --> R[Built-in initramfs]
    R --> I[ropa-init PID 1]
    I --> B[BusyBox sh on ttyS0]
```

## Stage 3.2 Milestone A boot chain (implemented in source, not verified)

```mermaid
flowchart LR
    O[OVMF UEFI firmware] --> E[El Torito ESP<br/>EFI/BOOT/BOOTX64.EFI = bzImage]
    E --> K[Linux 6.18.68<br/>desktop config]
    K --> R[Built-in initramfs<br/>static ropa-init + BusyBox]
    R --> I[ropa-init PID 1]
    I --> M[Mount rootfs.squashfs read-only<br/>lower layer]
    M --> T[tmpfs overlay upper/work<br/>under /overlay]
    T --> P[Move /dev /proc /sys<br/>pivot root]
    P --> S[systemd as PID 1]
    S --> SV[udev, journald, logind,<br/>D-Bus, networkd, resolved]
    SV --> G[serial getty + selftest<br/>no graphical session]
```

## A/B update with automatic rollback

```mermaid
sequenceDiagram
    participant U as Ropa Update
    participant B as RopaBoot
    participant A as Slot A (active)
    participant N as Slot B (inactive)
    U->>U: fetch signed manifest + image
    U->>U: verify Ed25519 signature (release key)
    U->>N: write image + fsync
    U->>N: verify SHA-256
    U->>B: mark Slot B bootable, reset boot counter
    Note over B: reboot
    B->>N: boot Slot B (counter = 1)
    alt boot succeeds
        N->>B: mark good
        Note over A,N: Slot A stays as fallback
    else boot fails N times
        B->>A: boot previous known-good Slot A
    end
```

## Application sandbox and permissions

```mermaid
flowchart TB
    APP[Application] -->|launch request| P[Permissions portal]
    P -->|file, network, device grants| S[bubblewrap + Landlock + seccomp]
    S --> FS[Only granted paths]
    S --> NET[Network allowed or denied]
    S --> DEV[Only granted devices]
    APP -->|UI| W[Wayland socket + portals]
    APP -->|audio/video| PW[PipeWire]
```

## Security layers (Private Mode vs Security Mode)

```mermaid
flowchart LR
    subgraph SM[Security Mode - persistent]
      L1[LUKS2 encrypted root] --> L2[Firewall default-deny inbound]
      L2 --> L3[Sandboxed apps + portals]
      L3 --> L4[Ropa Shield: ClamAV + YARA + monitoring]
    end
    subgraph PM[Private Mode - amnesia session]
      M1[RAM-only root and home] --> M2[Tor-first network + kill switch]
      M2 --> M3[Strict app permissions]
      M3 --> M4[Wipe session data at shutdown]
    end
    SELECT{Boot menu choice} --> SM
    SELECT --> PM
```

## Build pipeline

```mermaid
flowchart LR
    M[Pinned source manifest<br/>URL + SHA-256 + GPG] --> V[Verify sources]
    V --> TB[Bootstrap toolchain]
    TB --> RT[RopaOS toolchain<br/>GCC/binutils/glibc]
    RT --> BS[Base system + systemd + services]
    RT --> KE[Kernel + ropa-init + initramfs]
    RT --> DE[Desktop: compositor, shell, apps]
    BS --> IMG[Rootfs image<br/>btrfs + dm-verity]
    KE --> IMG
    DE --> IMG
    IMG --> UKI[Signed UKI + RopaBoot]
    UKI --> ISO[Live/installer ISO]
    ISO --> T[QEMU/OVMF test matrix]
    T --> REL[RopaOS.iso + SHA-256 + signature + manifest]
    REL --> USB[Rufus / dd to USB]
```

## Repository build flow for the Stage 2 prototype

```mermaid
flowchart LR
    TAR[linux-6.18.68.tar.xz<br/>verified SHA-256] --> K[make tinyconfig + ropos_proto.config<br/>bzImage]
    C[init/ropa-init.c] --> RI[static ropa-init]
    BB[static BusyBox] --> CP[initramfs.cpio]
    RI --> CP
    CP -->|CONFIG_INITRAMFS_SOURCE| K
    K --> ESP[esp.img FAT32<br/>EFI/BOOT/BOOTX64.EFI]
    ESP --> ISO[RopaOS.iso]
    ISO --> Q[QEMU + OVMF boot test]
```
