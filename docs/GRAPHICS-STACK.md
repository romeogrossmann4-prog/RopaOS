# RopaOS AMD Graphics Stack

Date: 2026-12-19. Status: planning. Nothing here is tested on hardware yet.

## 1. Goal

Provide a working graphical session on the reference machine (AMD Ryzen 5 5600 + AMD Radeon RX 6600, RDNA2) and in QEMU. The RX 6600 is the first GPU target. Claims about hardware compatibility remain "untested" until a real boot test exists.

## 2. Kernel components (run in kernel space)

| Component | Config symbol | Built-in or module | Role |
|---|---|---|---|
| DRM core | `CONFIG_DRM` | built-in | Direct Rendering Manager framework |
| KMS helper | `CONFIG_DRM_KMS_HELPER` | built-in | Kernel mode setting helpers |
| SimpleDRM | `CONFIG_DRM_SIMPLEDRM` | built-in | Early framebuffer from firmware/UEFI |
| System framebuffer marker | `CONFIG_SYSFB_SIMPLEFB` | built-in | Marks EFI/VESA framebuffer as generic |
| Framebuffer console | `CONFIG_FRAMEBUFFER_CONSOLE` | built-in | Text console on the framebuffer |
| AMDGPU driver | `CONFIG_DRM_AMDGPU` | module (`amdgpu.ko`) | Kernel driver for RDNA2 (RX 6600) |
| Radeon driver | `CONFIG_DRM_RADEON` | module (`radeon.ko`) | Older AMD GPUs (fallback) |
| Firmware loader | `CONFIG_FW_LOADER` | built-in | Loads firmware blobs at module load |
| PCI | `CONFIG_PCI` | built-in | Device discovery |
| ACPI | `CONFIG_ACPI` | built-in | Power management, ACPI video |

Notes:
- amdgpu is a module so the kernel can boot to a usable simpledrm console before the GPU driver and firmware load.
- amdgpu needs firmware from `linux-firmware` (files under `/lib/firmware/amdgpu/`). These must be present on the root filesystem when the module loads. They are not built into the kernel.
- amdgpu also needs `CONFIG_DRM_SCHED`, `CONFIG_DRM_TTM`, and the other helpers it selects; these are pulled in automatically by `select` statements.

## 3. Userspace components (run in user space)

| Component | Role | Why it is needed |
|---|---|---|
| `linux-firmware` | Firmware blobs for amdgpu and other devices | amdgpu cannot initialize the RX 6600 without its firmware |
| Mesa (RADV) | Vulkan driver for AMD | Games and the compositor need Vulkan; RADV is the mature AMD Vulkan driver |
| Mesa (RadeonSI) | OpenGL driver for AMD | Legacy OpenGL apps and some compositors |
| libdrm | Userspace DRM API | Mesa and the compositor talk to the kernel DRM via libdrm |
| Vulkan loader (`libvulkan`) | Dispatches Vulkan calls to RADV | Standard Vulkan entry point |
| EGL | OpenGL ES / OpenGL binding API | Used by the compositor and toolkit rendering |
| GBM | Buffer allocation for Wayland compositors | The compositor allocates scanout buffers through GBM |
| Wayland + wayland-protocols | Display protocol | Ropa Compositor and clients use Wayland |
| XWayland | X11 compatibility | Legacy X11 apps and Wine need an X server |
| Qt 6 / QML | Shell, dock, and application UI | Renders through OpenGL/Vulkan via Qt's RHI |

## 4. Kernel vs userspace boundary

- The kernel provides: mode setting, memory management (TTM), command submission, interrupt handling, power management, and the DRM/KMS UAPI.
- Userspace provides: OpenGL/Vulkan/EGL/GBM implementations, shader compilation, window system protocol, and the compositor.
- Enabling `CONFIG_DRM_AMDGPU` alone gives kernel-side support only. It does not provide OpenGL, Vulkan, EGL, GBM, or a compositor. Mesa and the other userspace components are still required.

## 5. Startup order for graphics

1. Firmware provides an EFI framebuffer (or VESA framebuffer).
2. Kernel boots; SimpleDRM attaches to the EFI framebuffer and provides `/dev/dri/card0` plus a framebuffer console.
3. Root filesystem mounts; udev loads `amdgpu.ko`.
4. amdgpu initializes the RX 6600, loads firmware from `/lib/firmware/amdgpu/`, and registers a new DRM device (usually `/dev/dri/card1` or replaces card0).
5. Ropa Compositor starts, opens the DRM device, and uses GBM + EGL/Vulkan to render.
6. Ropa Shell and Ropa Dock start as Wayland clients.

## 6. QEMU testing note

QEMU's default virtual GPU (std/vga) does not use amdgpu. For QEMU testing of the desktop kernel, use `virtio-gpu` or `qxl` and test SimpleDRM plus the virtio GPU driver. AMDGPU hardware support is tested only on real hardware.

## 7. Risks

- Firmware files must be present in the root filesystem or amdgpu fails to load. The build system must include `linux-firmware` filtered to the AMDGPU set.
- amdgpu module load order and firmware availability can delay compositor start; the compositor must wait for the DRM device.
- Mesa version must match the kernel DRM UAPI; pin both and update together.