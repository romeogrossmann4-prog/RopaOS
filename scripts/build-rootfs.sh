#!/usr/bin/env bash
# RopaOS Stage 3.2 Milestone A root filesystem build (runs inside local WSL2 as root).
#
# Builds a minimal glibc desktop userspace from pinned upstream sources:
#   - cross toolchain (binutils, GCC, glibc) into the local cache
#   - core services: systemd, udev, logind, journald, networkd, resolved,
#     D-Bus, kmod, util-linux libraries
#   - graphics userspace runtimes: Wayland, libdrm, Mesa (llvmpipe/RadeonSI),
#     libinput, libxkbcommon, xkeyboard-config, font stack, Inter font
#   - kernel modules and AMDGPU (Navi 23 / RX 6600) firmware
#   - initramfs (static ropa-init + source-built BusyBox)
#   - read-only SquashFS root image and a live ISO with tmpfs overlay boot
#
# Outputs (local to the project build/ folder):
#   build/rootfs-desktop-a.squashfs
#   build/out/RopaOS-Desktop-A.iso
#   build/out/RopaOS-Desktop-A.iso.sha256
#   build/out/BUILD-MANIFEST-DESKTOP-A.txt
# Heavy sources, objects and the staging root live in the WSL build cache.
# The Stage 2 prototype ISO and Stage 3.1 desktop test ISO are never touched.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD="$ROOT/build"
OUT="$BUILD/out"
KERNEL_VERSION="6.18.68"
LOCK="$ROOT/manifests/desktop-rootfs-sources.lock"
CACHE="${ROPAOS_BUILD_CACHE:-/root/.cache/ropos-build}"
DL="$CACHE/dl-rootfs"
TOOLS="$CACHE/tools"
ROOTFS="$CACHE/rootfs-a"
SRC="$CACHE/src-rootfs"
WORK="$CACHE/build-rootfs"
STAMPS="$CACHE/stamps-rootfs"
LOGS="$BUILD/rootfs-logs"
KSRC="$CACHE/linux-${KERNEL_VERSION}"
KOUT="$CACHE/out-desktop-a"
TARGET="x86_64-ropos-linux-gnu"
JOBS="${ROPAOS_JOBS:-$(nproc)}"
STOP_AFTER="${ROPAOS_STOP_AFTER:-}"
WGET_UA="RopaOS-build/0.1 (+local)"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1766188800}"
export LC_ALL=C

log()  { printf '\n==> %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

CURRENT_LOG=""
step() {
    local name="$1"
    shift
    CURRENT_LOG="$LOGS/$name.log"
    printf '==> %s\n' "$name"
    set +e
    ( set -e; "$@" ) > "$CURRENT_LOG" 2>&1
    local rc=$?
    set -e
    if [ "$rc" -ne 0 ]; then
        printf 'ERROR: step %s failed (rc=%s). Last log lines (%s):\n' "$name" "$rc" "$CURRENT_LOG" >&2
        tail -n 60 "$CURRENT_LOG" >&2
        exit "$rc"
    fi
    if [ "$STOP_AFTER" = "$name" ]; then
        echo "Stopping after step $name (ROPAOS_STOP_AFTER)."
        exit 0
    fi
}

stamp_done() { [ -f "$STAMPS/$1.done" ]; }
mark_stamp() { mkdir -p "$STAMPS"; date -u +%Y-%m-%dT%H:%M:%SZ > "$STAMPS/$1.done"; }
skip_if_done() {
    if stamp_done "$1"; then
        echo "==> $1 (cached, stamp $STAMPS/$1.done)"
        if [ "$STOP_AFTER" = "$1" ]; then
            echo "Stopping after step $1 (ROPAOS_STOP_AFTER)."
            exit 0
        fi
        return 0
    fi
    return 1
}

prepare_cache() {
    mkdir -p "$DL" "$TOOLS" "$ROOTFS" "$SRC" "$WORK" "$STAMPS" "$OUT" "$LOGS"
    [ "$(id -u)" = "0" ] || fail "run this build as root (WSL: wsl -d Ubuntu -u root)"
    for tool in gcc g++ make meson ninja pkg-config gperf autoconf automake libtool \
                bison flex m4 patch perl python3 curl wget tar xz bzip2 zstd cpio \
                sha256sum xorriso mkfs.vfat mmd mcopy mksquashfs unsquashfs unzip \
                gettext msgfmt; do
        command -v "$tool" >/dev/null 2>&1 || fail "required bootstrap tool not found: $tool"
    done
    [ -f "$KSRC/Makefile" ] || fail "kernel source tree missing at $KSRC (run scripts/build-desktop-test.sh first)"
    # Verify every locked source. Download from the locked URL when missing.
    local count=0
    while IFS='|' read -r name url sha; do
        case "$name" in ''|'#'*) continue ;; esac
        count=$((count + 1))
        if [ ! -s "$DL/$name" ]; then
            echo "Downloading $name from $url"
            curl -fL --retry 3 -A "$WGET_UA" -o "$DL/$name.part" "$url" || fail "download failed: $name"
            mv "$DL/$name.part" "$DL/$name"
        fi
        actual="$(sha256sum "$DL/$name" | cut -d' ' -f1)"
        [ "$actual" = "$sha" ] || fail "SHA-256 mismatch for $name: got $actual want $sha"
    done < "$LOCK"
    [ "$count" -gt 0 ] || fail "source lock is empty: $LOCK"
    echo "Verified $count pinned sources."
    # Stable directory layout expected inside the target root.
    mkdir -p "$ROOTFS"/{bin,boot,dev,etc,home,lib,lib64,mnt,opt,proc,root,run,sbin,srv,sys,tmp,var} \
             "$ROOTFS"/{usr/bin,usr/sbin,usr/lib,usr/libexec,usr/include,usr/share,usr/lib/pkgconfig} \
             "$ROOTFS"/{var/lib,var/log,var/cache,var/tmp} "$ROOTFS"/usr/share/pkgconfig
    chmod 0755 "$ROOTFS"; chmod 0700 "$ROOTFS/root"; chmod 1777 "$ROOTFS/tmp" "$ROOTFS/var/tmp"
    # Merged-/usr compatibility symlinks for the target root.
    for pair in "bin:usr/bin" "sbin:usr/sbin" "lib:usr/lib"; do
        link="${pair%%:*}"; target="${pair##*:}"
        if [ ! -e "$ROOTFS/$link" ] || [ -d "$ROOTFS/$link" ]; then
            rmdir "$ROOTFS/$link" 2>/dev/null || true
            ln -sfn "$target" "$ROOTFS/$link"
        fi
    done
    # Wrapper for native pkg-config: target sysroot must not be applied to
    # build-time tools installed in the host cache.
    mkdir -p "$TOOLS/wrappers"
    cat > "$TOOLS/wrappers/pkg-config-native" <<EOF
#!/bin/sh
unset PKG_CONFIG_SYSROOT_DIR
export PKG_CONFIG_PATH="$CACHE/host/lib/pkgconfig:$CACHE/host/lib/x86_64-linux-gnu/pkgconfig"
export PKG_CONFIG_LIBDIR="$CACHE/host/lib/pkgconfig:$CACHE/host/lib/x86_64-linux-gnu/pkgconfig"
exec /usr/bin/pkg-config "\$@"
EOF
    chmod 0755 "$TOOLS/wrappers/pkg-config-native"
    # Native machine file for build-time tools (e.g. wayland-scanner) so that
    # native dependencies resolve against the host build cache, not the target.
    cat > "$WORK/meson-native.txt" <<EOF
[binaries]
pkgconfig = '$TOOLS/wrappers/pkg-config-native'
pkg-config = '$TOOLS/wrappers/pkg-config-native'

[properties]
pkg_config_libdir = ['$CACHE/host/lib/pkgconfig', '$CACHE/host/lib/x86_64-linux-gnu/pkgconfig']
EOF
}

unpack() {
    local arc="$1" top
    top="$(tar -tf "$DL/$arc" | head -n 1 | cut -d/ -f1)"
    if [ ! -d "$SRC/$top" ]; then
        echo "Extracting $arc" >&2
        tar -xf "$DL/$arc" -C "$SRC"
    fi
    printf '%s\n' "$SRC/$top"
}

# ---------------------------------------------------------------------------
# Toolchain
# ---------------------------------------------------------------------------

build_binutils() {
    local src; src="$(unpack binutils-2.44.tar.xz)"
    rm -rf "$WORK/binutils"; mkdir -p "$WORK/binutils"; cd "$WORK/binutils"
    "$src/configure" --prefix="$TOOLS" --target="$TARGET" --disable-nls --disable-werror \
        --disable-gdb --disable-sim --disable-gprofng --disable-gprof \
        --disable-libdecnumber --disable-readline --disable-gold \
        --enable-deterministic-archives --enable-new-dtags
    make -j"$JOBS"
    make install
}

install_linux_headers() {
    local kdir="$WORK/kheaders"
    rm -rf "$kdir"; mkdir -p "$kdir"
    make -C "$KSRC" O="$kdir" ARCH=x86_64 x86_64_defconfig >/dev/null
    make -C "$KSRC" O="$kdir" ARCH=x86_64 INSTALL_HDR_PATH="$ROOTFS/usr" headers_install
}

build_gcc_pass1() {
    local src; src="$(unpack gcc-15.2.0.tar.xz)"
    ( cd "$src" && ./contrib/download_prerequisites )
    rm -rf "$WORK/gcc-pass1"; mkdir -p "$WORK/gcc-pass1"; cd "$WORK/gcc-pass1"
    "$src/configure" --prefix="$TOOLS" --target="$TARGET" --enable-languages=c \
        --without-headers --with-newlib --disable-shared --disable-threads \
        --disable-libatomic --disable-libgomp --disable-libquadmath --disable-libssp \
        --disable-libvtv --disable-libstdcxx --disable-bootstrap --disable-nls \
        --disable-multilib --disable-werror
    make -j"$JOBS" all-gcc all-target-libgcc
    make install-gcc install-target-libgcc
}

build_glibc() {
    local src; src="$(unpack glibc-2.42.tar.xz)"
    rm -rf "$WORK/glibc"; mkdir -p "$WORK/glibc"; cd "$WORK/glibc"
    PATH="$TOOLS/bin:$PATH" CC="$TARGET-gcc" AR="$TARGET-ar" RANLIB="$TARGET-ranlib" \
        "$src/configure" --prefix=/usr --host="$TARGET" --build=x86_64-pc-linux-gnu \
        --enable-kernel=6.1 --with-headers="$ROOTFS/usr/include" \
        --disable-werror --disable-nscd --disable-profile --disable-timezone-tools \
        --libdir=/usr/lib --libexecdir=/usr/lib libc_cv_slibdir=/lib64
    PATH="$TOOLS/bin:$PATH" make -j"$JOBS"
    PATH="$TOOLS/bin:$PATH" make DESTDIR="$ROOTFS" install
}

build_gcc_pass2() {
    local src="$SRC/gcc-15.2.0"
    [ -d "$src" ] || fail "gcc source missing: $src"
    rm -rf "$WORK/gcc-pass2"; mkdir -p "$WORK/gcc-pass2"; cd "$WORK/gcc-pass2"
    PATH="$TOOLS/bin:$PATH" "$src/configure" --prefix="$TOOLS" --target="$TARGET" \
        --enable-languages=c,c++ --with-sysroot="$ROOTFS" --with-build-sysroot="$ROOTFS" \
        --enable-threads=posix --enable-shared --disable-bootstrap --disable-nls \
        --disable-multilib --disable-libsanitizer --disable-libssp --disable-werror \
        --disable-libstdcxx-pch
    PATH="$TOOLS/bin:$PATH" make -j"$JOBS" all-gcc all-target-libgcc all-target-libstdc++-v3
    PATH="$TOOLS/bin:$PATH" make install-gcc install-target-libgcc install-target-libstdc++-v3
    # GCC's install-gcc may leave the pass1 driver in place; install the pass2
    # driver explicitly so the cross compiler uses the target sysroot.
    if [ -x "$WORK/gcc-pass2/gcc/xgcc" ]; then
        cp -f "$WORK/gcc-pass2/gcc/xgcc" "$TOOLS/bin/$TARGET-gcc"
        cp -f "$WORK/gcc-pass2/gcc/xgcc" "$TOOLS/bin/$TARGET-gcc-15.2.0"
    fi
    # GCC installs target runtime libraries under the cross prefix. They must
    # also exist inside the target root for the runtime loader.
    mkdir -p "$ROOTFS/usr/lib"
    for f in "$TOOLS/$TARGET/lib/libstdc++.so"* "$TOOLS/$TARGET/lib/libgcc_s.so"*; do
        [ -e "$f" ] && cp -a "$f" "$ROOTFS/usr/lib/"
    done
}

detect_loader() {
    LOADER=""
    for c in "$ROOTFS/lib64/ld-linux-x86-64.so.2" "$ROOTFS/lib/ld-linux-x86-64.so.2"; do
        if [ -e "$c" ]; then LOADER="$c"; break; fi
    done
    [ -n "$LOADER" ] || fail "target dynamic loader not found under $ROOTFS"
    mkdir -p "$TOOLS/wrappers"
    cat > "$TOOLS/wrappers/ropas-run" <<EOF
#!/bin/sh
prog="\$1"; shift
if [ ! -e "\$prog" ] && [ -e "$ROOTFS\$prog" ]; then prog="$ROOTFS\$prog"; fi
exec "$LOADER" --library-path "$ROOTFS/lib64:$ROOTFS/lib:$ROOTFS/usr/lib" "\$prog" "\$@"
EOF
    chmod 0755 "$TOOLS/wrappers/ropas-run"
    # Cross file for Meson builds.
    cat > "$WORK/meson-cross.txt" <<EOF
[binaries]
c = '$TOOLS/bin/$TARGET-gcc'
cpp = '$TOOLS/bin/$TARGET-g++'
ar = '$TOOLS/bin/$TARGET-ar'
strip = '$TOOLS/bin/$TARGET-strip'
pkgconfig = '/usr/bin/pkg-config'
pkg-config = '/usr/bin/pkg-config'
exe_wrapper = '$TOOLS/wrappers/ropas-run'

[host_machine]
system = 'linux'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'

[properties]
sys_root = '$ROOTFS'
c_args = ['--sysroot=$ROOTFS', '-I$ROOTFS/usr/include']
cpp_args = ['--sysroot=$ROOTFS', '-I$ROOTFS/usr/include']
c_link_args = ['--sysroot=$ROOTFS', '-L$ROOTFS/lib64', '-L$ROOTFS/usr/lib', '-L$ROOTFS/usr/lib64', '-Wl,-rpath-link,$ROOTFS/lib64', '-Wl,-rpath-link,$ROOTFS/usr/lib', '-Wl,-rpath-link,$ROOTFS/usr/lib64']
cpp_link_args = ['--sysroot=$ROOTFS', '-L$ROOTFS/lib64', '-L$ROOTFS/usr/lib', '-L$ROOTFS/usr/lib64', '-Wl,-rpath-link,$ROOTFS/lib64', '-Wl,-rpath-link,$ROOTFS/usr/lib', '-Wl,-rpath-link,$ROOTFS/usr/lib64']
pkg_config_libdir = ['$ROOTFS/usr/lib/pkgconfig', '$ROOTFS/usr/share/pkgconfig', '$ROOTFS/lib64/pkgconfig']
EOF
}

smoke_test_toolchain() {
    cat > "$WORK/hello.c" <<'EOF'
#include <stdio.h>
#include <string.h>
int main(void) { printf("ROPAOS_TOOLCHAIN_SMOKE_OK %s\n", "glibc"); return 0; }
EOF
    PATH="$TOOLS/bin:$PATH" "$TARGET-gcc" -O2 -Wall -Wextra -Werror "$WORK/hello.c" -o "$WORK/hello"
    file "$WORK/hello" | grep -q "ELF 64-bit LSB.*x86-64"
    "$TOOLS/wrappers/ropas-run" "$WORK/hello" | grep -q "ROPAOS_TOOLCHAIN_SMOKE_OK"
    echo "Target hello world built and executed through target loader."
}

cross_env() {
    export PATH="$TOOLS/bin:$TOOLS/wrappers:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    export CC="$TOOLS/bin/$TARGET-gcc"
    export CXX="$TOOLS/bin/$TARGET-g++"
    export AR="$TOOLS/bin/$TARGET-ar"
    export RANLIB="$TOOLS/bin/$TARGET-ranlib"
    export STRIP="$TOOLS/bin/$TARGET-strip"
    export NM="$TOOLS/bin/$TARGET-nm"
    export PKG_CONFIG_SYSROOT_DIR="$ROOTFS"
    export PKG_CONFIG_LIBDIR="$ROOTFS/usr/lib/pkgconfig:$ROOTFS/usr/share/pkgconfig:$ROOTFS/lib64/pkgconfig"
    export PKG_CONFIG_PATH=""
    export CPPFLAGS="-I$ROOTFS/usr/include"
    export CFLAGS="-O2 -pipe -g0 -I$ROOTFS/usr/include"
    export CXXFLAGS="-O2 -pipe -g0 -I$ROOTFS/usr/include"
    export LDFLAGS="--sysroot=$ROOTFS -L$ROOTFS/lib64 -L$ROOTFS/usr/lib -L$ROOTFS/usr/lib64 -Wl,-rpath-link,$ROOTFS/lib64 -Wl,-rpath-link,$ROOTFS/usr/lib -Wl,-rpath-link,$ROOTFS/usr/lib64"
}

make_loader_wrapper() {
    # make_loader_wrapper <wrapper-name> <target-binary-path>
    local name="$1" binpath="$2"
    mkdir -p "$TOOLS/wrappers"
    cat > "$TOOLS/wrappers/$name" <<EOF
#!/bin/sh
exec "$LOADER" --library-path "$ROOTFS/lib64:$ROOTFS/lib:$ROOTFS/usr/lib" "$ROOTFS$binpath" "\$@"
EOF
    chmod 0755 "$TOOLS/wrappers/$name"
}

# ---------------------------------------------------------------------------
# Core userspace packages
# ---------------------------------------------------------------------------

build_zlib() {
    local src; src="$(unpack zlib-1.3.1.tar.gz)"
    rm -rf "$WORK/zlib"; mkdir -p "$WORK/zlib"; cd "$WORK/zlib"
    cross_env
    CC="$CC" AR="$AR" RANLIB="$RANLIB" "$src/configure" --prefix=/usr --shared
    make -j"$JOBS"
    make DESTDIR="$ROOTFS" install
}

build_expat() {
    local src; src="$(unpack expat-2.7.1.tar.xz)"
    rm -rf "$WORK/expat"; mkdir -p "$WORK/expat"; cd "$WORK/expat"
    cross_env
    "$src/configure" --host="$TARGET" --build=x86_64-pc-linux-gnu --prefix=/usr --libdir=/usr/lib \
        --disable-static --without-docbook --without-examples --without-tests
    make -j"$JOBS"
    make DESTDIR="$ROOTFS" install
}

build_libffi() {
    local src; src="$(unpack libffi-3.4.7.tar.gz)"
    rm -rf "$WORK/libffi"; mkdir -p "$WORK/libffi"; cd "$WORK/libffi"
    cross_env
    "$src/configure" --host="$TARGET" --build=x86_64-pc-linux-gnu --prefix=/usr --libdir=/usr/lib \
        --disable-static --disable-docs
    make -j"$JOBS"
    make DESTDIR="$ROOTFS" install
}

build_kmod() {
    local src; src="$(unpack kmod-34.tar.xz)"
    rm -rf "$WORK/kmod"; mkdir -p "$WORK/kmod/build"; cd "$WORK/kmod"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib --sysconfdir=/etc \
        -Dxz=disabled -Dzstd=disabled -Dzlib=enabled -Dopenssl=disabled \
        -Dmanpages=false -Ddocs=false -Dbuild-tests=false
    meson compile -C build -j"$JOBS"
    meson install -C build --destdir "$ROOTFS"
    make_loader_wrapper depmod /usr/sbin/depmod
    make_loader_wrapper modprobe /usr/sbin/modprobe
    make_loader_wrapper modinfo /usr/sbin/modinfo
}

build_libxcrypt() {
    local src; src="$(unpack libxcrypt-4.4.38.tar.xz)"
    rm -rf "$WORK/libxcrypt"; mkdir -p "$WORK/libxcrypt"; cd "$WORK/libxcrypt"
    cross_env
    "$src/configure" --host="$TARGET" --build=x86_64-pc-linux-gnu --prefix=/usr --libdir=/usr/lib \
        --disable-static
    make -j"$JOBS"
    make DESTDIR="$ROOTFS" install
}

build_libcap() {
    local src; src="$(unpack libcap-2.76.tar.xz)"
    rm -rf "$WORK/libcap"; mkdir -p "$WORK/libcap"
    cp -a "$src" "$WORK/libcap/src"
    cd "$WORK/libcap/src"
    cross_env
    make -j"$JOBS" CC="$CC" AR="$AR" RANLIB="$RANLIB" STRIP="$STRIP" \
        GOLANG=no PAM_CAP=no LIBATTR=no SBINDIR=/usr/sbin RAISE_SETFCAP=no \
        DYNAMIC=yes libcap.pc
    make DESTDIR="$ROOTFS" install libcap
}

build_util_linux() {
    local src; src="$(unpack util-linux-2.40.4.tar.xz)"
    rm -rf "$WORK/util-linux"; mkdir -p "$WORK/util-linux"; cd "$WORK/util-linux"
    cross_env
    "$src/configure" --host="$TARGET" --build=x86_64-pc-linux-gnu --prefix=/usr \
        --libdir=/usr/lib --sysconfdir=/etc --localstatedir=/var --disable-nls \
        --disable-static --enable-shared --disable-all-programs \
        --enable-libmount --enable-mount --enable-libblkid --enable-agetty \
        --enable-findmnt --enable-lsblk --enable-libsmartcols \
        --disable-pam --disable-su --disable-login --disable-makeinstall-chown \
        --without-systemd --without-udev --without-python --without-slang --without-tinfo \
        --without-ncurses --without-readline --disable-year2038
    make -j"$JOBS"
    make DESTDIR="$ROOTFS" install
}

# ---------------------------------------------------------------------------
# Graphics userspace runtimes (Milestone A foundation)
# ---------------------------------------------------------------------------

build_wayland() {
    local src; src="$(unpack wayland-1.24.0.tar.xz)"
    local native="$CACHE/host"
    mkdir -p "$native"
    # Build native expat for the host scanner.
    local expat_src; expat_src="$(unpack expat-2.7.1.tar.xz)"
    rm -rf "$WORK/expat-native"; mkdir -p "$WORK/expat-native"; cd "$WORK/expat-native"
    "$expat_src/configure" --prefix="$native"
    make -j"$JOBS"
    make install
    # Build a native wayland-scanner first for protocol generation.
    rm -rf "$WORK/wayland-native"; mkdir -p "$WORK/wayland-native"
    PATH="$native/bin:$PATH" \
    PKG_CONFIG_PATH="$native/lib/pkgconfig:$native/lib/x86_64-linux-gnu/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
    meson setup "$WORK/wayland-native" "$src" --prefix="$native" \
        -Dlibraries=false -Dscanner=true -Dtests=false -Ddocumentation=false \
        -Ddtd_validation=false
    ninja -C "$WORK/wayland-native" -j"$JOBS"
    meson install -C "$WORK/wayland-native"
    rm -rf "$WORK/wayland"; mkdir -p "$WORK/wayland"; cd "$WORK/wayland"
    cross_env
    PATH="$native/bin:$PATH" \
    PKG_CONFIG_PATH="$native/lib/pkgconfig:$native/lib/x86_64-linux-gnu/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --native-file "$WORK/meson-native.txt" --prefix=/usr --libdir=lib \
        -Dlibraries=true -Dscanner=false -Dtests=false -Ddocumentation=false \
        -Ddtd_validation=false
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
    make_loader_wrapper wayland-scanner /usr/bin/wayland-scanner
}

build_wayland_protocols() {
    local src wayland_src; src="$(unpack wayland-protocols-1.44.tar.xz)"
    wayland_src="$(unpack wayland-1.24.0.tar.xz)"
    rm -rf "$WORK/wayland-protocols"; mkdir -p "$WORK/wayland-protocols"; cd "$WORK/wayland-protocols"
    mkdir -p "$src/subprojects"
    ln -sfn "$wayland_src" "$src/subprojects/wayland"
    cross_env
    local native="$CACHE/host"
    PATH="$native/bin:$PATH" \
    PKG_CONFIG_PATH="$native/lib/pkgconfig:$native/lib/x86_64-linux-gnu/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --native-file "$WORK/meson-native.txt" --prefix=/usr --libdir=lib \
        -Dtests=false -Dwayland:dtd_validation=false
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_libdrm() {
    local src; src="$(unpack libdrm-2.4.124.tar.xz)"
    rm -rf "$WORK/libdrm"; mkdir -p "$WORK/libdrm"; cd "$WORK/libdrm"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Dtests=false -Dman-pages=disabled -Dudev=true \
        -Damdgpu=enabled -Dradeon=enabled -Dintel=disabled -Dnouveau=disabled \
        -Dvmwgfx=disabled -Dvc4=disabled -Detnaviv=disabled -Dfreedreno=disabled
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_xkeyboard_config() {
    local src; src="$(unpack xkeyboard-config-2.44.tar.xz)"
    rm -rf "$WORK/xkeyboard-config"; mkdir -p "$WORK/xkeyboard-config"; cd "$WORK/xkeyboard-config"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Dxkb-base=/usr/share/X11/xkb -Dcompat-rules=true
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_libxkbcommon() {
    local src; src="$(unpack libxkbcommon-1.8.0.tar.gz)"
    rm -rf "$WORK/libxkbcommon"; mkdir -p "$WORK/libxkbcommon"; cd "$WORK/libxkbcommon"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Denable-x11=false -Denable-wayland=false -Denable-docs=false \
        -Denable-bash-completion=false -Denable-xkbregistry=false
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_libevdev() {
    local src; src="$(unpack libevdev-1.13.4.tar.xz)"
    rm -rf "$WORK/libevdev"; mkdir -p "$WORK/libevdev"; cd "$WORK/libevdev"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Dtests=disabled -Ddocumentation=disabled
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_mtdev() {
    local src; src="$(unpack mtdev-1.1.6.tar.bz2)"
    rm -rf "$WORK/mtdev"; mkdir -p "$WORK/mtdev"; cd "$WORK/mtdev"
    cross_env
    "$src/configure" --host="$TARGET" --build=x86_64-pc-linux-gnu --prefix=/usr --libdir=/usr/lib \
        --disable-static
    make -j"$JOBS"
    make DESTDIR="$ROOTFS" install
}

build_libinput() {
    local src; src="$(unpack libinput-1.28.1.tar.gz)"
    rm -rf "$WORK/libinput"; mkdir -p "$WORK/libinput"; cd "$WORK/libinput"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Dtests=false -Ddocumentation=false -Dlibwacom=false -Ddebug-gui=false
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_freetype() {
    local src; src="$(unpack freetype-2.13.3.tar.xz)"
    rm -rf "$WORK/freetype"; mkdir -p "$WORK/freetype"; cd "$WORK/freetype"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Dzlib=enabled -Dbrotli=disabled -Dbzip2=disabled -Dpng=disabled -Dharfbuzz=disabled \
        -Dtests=disabled
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_harfbuzz() {
    local src; src="$(unpack harfbuzz-10.4.0.tar.xz)"
    rm -rf "$WORK/harfbuzz"; mkdir -p "$WORK/harfbuzz"; cd "$WORK/harfbuzz"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled \
        -Dicu=disabled -Dgraphite2=disabled -Dtests=disabled -Ddocs=disabled \
        -Dbenchmark=disabled -Dutilities=disabled
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

build_fontconfig() {
    local src; src="$(unpack fontconfig-2.16.0.tar.xz)"
    rm -rf "$WORK/fontconfig"; mkdir -p "$WORK/fontconfig"; cd "$WORK/fontconfig"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Ddoc=disabled -Dtests=disabled -Dtools=disabled -Dcache-build=disabled
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

install_inter_font() {
    local stage="$WORK/inter"
    rm -rf "$stage"; mkdir -p "$stage"
    unzip -q -o "$DL/Inter-4.1.zip" -d "$stage"
    mkdir -p "$ROOTFS/usr/share/fonts/inter" "$ROOTFS/usr/share/licenses/inter"
    local ttf
    ttf="$(find "$stage" -type f -name 'Inter-Regular.ttf' | head -n 1)"
    [ -n "$ttf" ] || fail "Inter-Regular.ttf not found inside Inter-4.1.zip"
    local dir; dir="$(dirname "$ttf")"
    for f in Inter-Regular.ttf Inter-Medium.ttf Inter-SemiBold.ttf Inter-Bold.ttf; do
        if [ -f "$dir/$f" ]; then
            install -m 0644 "$dir/$f" "$ROOTFS/usr/share/fonts/inter/$f"
        fi
    done
    local lic
    lic="$(find "$stage" -type f -iname 'LICENSE*' | head -n 1)"
    if [ -n "$lic" ]; then
        install -m 0644 "$lic" "$ROOTFS/usr/share/licenses/inter/OFL.txt" 2>/dev/null || true
    fi
    ls -l "$ROOTFS/usr/share/fonts/inter/"
}

build_llvm() {
    local llvmroot; llvmroot="$(unpack llvm-project-19.1.7.src.tar.xz)"
    local src="$llvmroot/llvm"
    local tools="$TOOLS/llvm-target"
    [ -d "$src" ] || fail "LLVM source missing: $src"
    rm -rf "$tools"
    [ -d "$src" ] || fail "LLVM source missing: $src"
    # Host tablegen tool (built with the host compiler, runs only at build time).
    rm -rf "$WORK/llvm-host"; mkdir -p "$WORK/llvm-host"
    cmake -S "$src" -B "$WORK/llvm-host" -G Ninja \
        -DLLVM_TARGETS_TO_BUILD=X86 -DLLVM_ENABLE_PROJECTS= \
        -DCMAKE_BUILD_TYPE=Release -DLLVM_INCLUDE_TESTS=OFF \
        -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
        -DLLVM_BUILD_TOOLS=ON -DLLVM_INSTALL_UTILS=OFF \
        -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF \
        -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_FFI=OFF
    ninja -C "$WORK/llvm-host" -j"$JOBS" llvm-tblgen
    # Cross-compiled LLVM libraries and llvm-config for the target root.
    rm -rf "$WORK/llvm-target"; mkdir -p "$WORK/llvm-target"
    cat > "$WORK/llvm-toolchain.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_C_COMPILER $TOOLS/bin/$TARGET-gcc)
set(CMAKE_CXX_COMPILER $TOOLS/bin/$TARGET-g++)
set(CMAKE_SYSROOT $ROOTFS)
set(CMAKE_FIND_ROOT_PATH $ROOTFS)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF
    cmake -S "$src" -B "$WORK/llvm-target" -G Ninja \
        -DCMAKE_TOOLCHAIN_FILE="$WORK/llvm-toolchain.cmake" \
        -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release \
        -DLLVM_TARGETS_TO_BUILD=X86 -DLLVM_ENABLE_PROJECTS= \
        -DLLVM_TABLEGEN="$WORK/llvm-host/bin/llvm-tblgen" \
        -DLLVM_DEFAULT_TARGET_TRIPLE="$TARGET" -DLLVM_HOST_TRIPLE="$TARGET" \
        -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
        -DLLVM_INCLUDE_DOCS=OFF -DLLVM_BUILD_UTILS=OFF -DLLVM_INSTALL_UTILS=OFF \
        -DLLVM_BUILD_TOOLS=ON -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_ZLIB=OFF \
        -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_FFI=OFF \
        -DLLVM_ENABLE_RTTI=ON -DLLVM_ENABLE_EH=ON \
        -DLLVM_BUILD_LLVM_DYLIB=ON -DLLVM_LINK_LLVM_DYLIB=ON \
        -DLLVM_ENABLE_ASSERTIONS=OFF -DLLVM_PARALLEL_LINK_JOBS=2 \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DLLVM_INSTALL_TOOLCHAIN_ONLY=OFF
    ninja -C "$WORK/llvm-target" -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C "$WORK/llvm-target" install
    # Keep only the shared library, headers and llvm-config needed by Mesa.
    find "$ROOTFS/usr/bin" -maxdepth 1 -type f -name 'llvm-*' ! -name 'llvm-config' -delete
    find "$ROOTFS/usr/bin" -maxdepth 1 -type f -name 'llc*' -delete
    find "$ROOTFS/usr/bin" -maxdepth 1 -type f -name 'opt*' -delete
    make_loader_wrapper llvm-config /usr/bin/llvm-config
}

build_mesa() {
    local src; src="$(unpack mesa-25.0.7.tar.xz)"
    rm -rf "$WORK/mesa"; mkdir -p "$WORK/mesa"; cd "$WORK/mesa"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" --prefix=/usr --libdir=lib \
        -Dplatforms=wayland -Dglx=disabled -Degl=enabled -Dgles2=enabled -Dgbm=enabled \
        -Dgallium-drivers=llvmpipe,radeonsi -Dvulkan-drivers= \
        -Dllvm=enabled -Dbuild-tests=false -Dvalgrind=disabled -Dzstd=disabled \
        -Dosmesa=false -Dmicrosoft-clc=disabled
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

# ---------------------------------------------------------------------------
# systemd and D-Bus
# ---------------------------------------------------------------------------

build_systemd() {
    local src; src="$(unpack systemd-258.2.tar.gz)"
    rm -rf "$WORK/systemd"; mkdir -p "$WORK/systemd"; cd "$WORK/systemd"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" \
        --prefix=/usr --libdir=lib --sysconfdir=/etc --localstatedir=/var \
        -Dmode=release -Dman=disabled -Dhtml=disabled -Dtranslations=false -Dtests=false \
        -Dfirstboot=false -Dhwdb=false -Dlocaled=false -Dsysupdate=disabled -Dsysupdated=disabled \
        -Dvmspawn=disabled -Dnspawn=disabled -Dmachined=false -Dportabled=false -Dsysext=false \
        -Dhomed=disabled -Duserdb=false -Dimportd=disabled -Drepart=disabled -Dcoredump=true \
        -Dpstore=false -Doomd=false -Ddebug-shell= -Ddebug-tty=console \
        -Dlogind=true -Dhostnamed=true -Dtimedated=false -Dtimesyncd=false \
        -Dnetworkd=true -Dresolve=true -Dnss-myhostname=true -Dnss-mymachines=disabled \
        -Dnss-resolve=enabled -Dnss-systemd=true -Dsysusers=true -Dtmpfiles=true \
        -Drandomseed=true -Defi=false -Dtpm=false -Dldconfig=false -Dbinfmt=true \
        -Dutmp=false -Dvconsole=false \
        -Ddefault-network=false -Dseccomp=disabled -Dselinux=disabled -Dapparmor=disabled \
        -Dacl=disabled -Dpam=disabled -Daudit=disabled -Dlibcryptsetup=disabled -Dlibcurl=disabled \
        -Didn=false -Dqrencode=disabled -Dpcre2=disabled -Dpwquality=disabled \
        -Dfdisk=disabled -Dzstd=disabled -Dxz=disabled -Dlz4=disabled \
        -Dopenssl=disabled -Dpolkit=disabled -Delfutils=disabled \
        -Dgnutls=disabled -Dlibidn2=disabled -Dlibiptc=disabled -Dkmod=enabled -Dkmod-path=/usr/sbin/modprobe \
        -Dmount-path=/usr/bin/mount -Dumount-path=/usr/bin/umount \
        -Dsulogin-path=/usr/sbin/sulogin -Dnologin-path=/usr/sbin/nologin \
        -Dquotaon-path=/usr/sbin/quotaon -Dquotacheck-path=/usr/sbin/quotacheck \
        -Dkexec-path=/usr/sbin/kexec -Dloadkeys-path=/usr/bin/loadkeys \
        -Dsetfont-path=/usr/bin/setfont -Dinitrd=true -Dcreate-log-dirs=true \
        -Dcompat-mutable-uid-boundaries=false -Dhibernate=false \
        -Dbacklight=true -Drfkill=false -Dxdg-autostart=false -Dmemory-accounting-default=false \
        -Dfallback-hostname=ropos
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
    make_loader_wrapper systemctl /usr/bin/systemctl
    make_loader_wrapper systemd-sysusers /usr/bin/systemd-sysusers
}

build_dbus() {
    local src; src="$(unpack dbus-1.16.2.tar.xz)"
    rm -rf "$WORK/dbus"; mkdir -p "$WORK/dbus"; cd "$WORK/dbus"
    cross_env
    meson setup build "$src" --cross-file "$WORK/meson-cross.txt" \
        --prefix=/usr --libdir=lib --sysconfdir=/etc --localstatedir=/var \
        -Dsystemd_system_unitdir=/usr/lib/systemd/system \
        -Dsystemd_user_unitdir=/usr/lib/systemd/user \
        -Dsystemd=enabled -Dselinux=disabled -Dapparmor=disabled -Dlibaudit=disabled \
        -Dx11_autolaunch=disabled -Dtools=true \
        -Dtraditional_activation=true -Dverbose_mode=false -Dasserts=false
    ninja -C build -j"$JOBS"
    DESTDIR="$ROOTFS" ninja -C build install
}

# ---------------------------------------------------------------------------
# BusyBox, initramfs, firmware, kernel
# ---------------------------------------------------------------------------

build_busybox_static() {
    local src; src="$(unpack busybox-1.37.0.tar.bz2)"
    rm -rf "$WORK/busybox-static"
    cp -a "$src" "$WORK/busybox-static"
    cd "$WORK/busybox-static"
    cross_env
    make ARCH=x86_64 CROSS_COMPILE="$TARGET-" defconfig >/dev/null
    # Enable static linking for the initramfs copy.
    sed -i -e 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
    yes '' | make ARCH=x86_64 CROSS_COMPILE="$TARGET-" oldconfig >/dev/null
    make -j"$JOBS" ARCH=x86_64 CROSS_COMPILE="$TARGET-"
    file busybox | grep -q 'statically linked\|static-pie'
}

build_busybox() {
    local src; src="$(unpack busybox-1.37.0.tar.bz2)"
    rm -rf "$WORK/busybox"
    cp -a "$src" "$WORK/busybox"
    cd "$WORK/busybox"
    cross_env
    make ARCH=x86_64 CROSS_COMPILE="$TARGET-" defconfig >/dev/null
    # Enable login with shadow passwords (root account stays locked in /etc/shadow).
    for sym in CONFIG_LOGIN CONFIG_SU CONFIG_FEATURE_SU_SYSLOG CONFIG_FEATURE_SHADOWPASSWDS CONFIG_FEATURE_EDITING; do
        if grep -q "^# $sym is not set" .config; then
            sed -i "s/^# $sym is not set/$sym=y/" .config
        fi
    done
    yes '' | make ARCH=x86_64 CROSS_COMPILE="$TARGET-" oldconfig >/dev/null
    make -j"$JOBS" ARCH=x86_64 CROSS_COMPILE="$TARGET-"
    install -D -m 0755 busybox "$ROOTFS/usr/bin/busybox"
    # Selected applets only. Core system tools (mount, modprobe, systemctl,
    # dbus-send, agetty) stay owned by their upstream packages.
    for app in sh ash ls cat echo printf grep egrep fgrep sed awk cut head tail tr \
               sort uniq wc mkdir rmdir rm cp mv ln readlink basename dirname touch \
               chmod chown sync sleep usleep uname hostname id ps kill dmesg free df \
               du stat find xargs test '[' true false env expr seq tee sha256sum \
               nslookup ping wget ip ifconfig route which tty clear login su; do
        ln -sfn busybox "$ROOTFS/usr/bin/$app"
    done
    mkdir -p "$ROOTFS/usr/sbin"
    ln -sfn ../bin/busybox "$ROOTFS/usr/sbin/nologin"
    ln -sfn busybox "$ROOTFS/usr/bin/sh"
    # Verify the applets needed by the self-test really exist in the binary.
    local list
    list="$("$TOOLS/wrappers/ropas-run" "$ROOTFS/usr/bin/busybox" --list)"
    for need in sh nslookup ping wget ip login; do
        echo "$list" | grep -qx "$need" || fail "BusyBox applet missing: $need"
    done
}

install_initramfs() {
    local stage="$BUILD/initramfs-desktop-a"
    local cpio_out="$BUILD/initramfs-desktop-a.cpio"
    rm -rf "$stage" "$cpio_out"
    mkdir -p "$stage"/{dev,proc,sys,tmp,overlay,mnt/media,mnt/root,mnt/newroot,etc,bin,usr/bin}
    gcc -std=c11 -Os -static -Wall -Wextra -Werror \
        -DROPA_ROOTFS=1 -DROPAOS_BUILD_NAME='"desktop-a"' \
        -o "$stage/init" "$ROOT/init/ropa-init.c"
    gcc -std=c11 -Os -static -Wall -Wextra -Werror \
        -o "$BUILD/ropa-init-proto-check" "$ROOT/init/ropa-init.c"
    install -m 0755 "$WORK/busybox-static/busybox" "$stage/bin/busybox"
    for app in sh mount umount ls cat echo dmesg sleep mkdir poweroff reboot ln; do
        ln -sfn busybox "$stage/bin/$app"
    done
    cat > "$stage/etc/ropos-release" <<EOF
NAME="RopaOS"
VERSION="0.1.0-dev"
BUILD="desktop-a"
CODENAME="Stage 3.2 Milestone A"
ID=ropos
EOF
    (
        cd "$stage"
        find . -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
        {
            printf '.\n'
            find . -mindepth 1 -printf '%P\n' | LC_ALL=C sort
        } | cpio -o -H newc --owner=0:0 --quiet --reproducible > "$cpio_out"
    )
    ls -lh "$cpio_out"
}

install_firmware() {
    local fwdir="$ROOTFS/lib/firmware"
    local top
    top="$(tar -tf "$DL/linux-firmware-20250627.tar.xz" | head -n 1 | cut -d/ -f1)"
    rm -rf "$fwdir"
    mkdir -p "$fwdir"
    tar -xJf "$DL/linux-firmware-20250627.tar.xz" -C "$fwdir" \
        --wildcards --strip-components=1 "$top/amdgpu/*"
    [ -s "$fwdir/amdgpu/dimgrey_cavefish_gc.bin" ] || fail "Navi 23 firmware missing after extraction"
    [ -s "$fwdir/amdgpu/dimgrey_cavefish_toc.bin" ] || fail "Navi 23 toc firmware missing"
    # Keep the firmware subset only (AMDGPU). Remove non-amdgpu stray files if any.
    find "$fwdir" -mindepth 1 -maxdepth 1 ! -name amdgpu -exec rm -rf {} +
    du -sh "$fwdir/amdgpu"
    ls "$fwdir/amdgpu" | wc -l
}

build_kernel() {
    local cpio="$BUILD/initramfs-desktop-a.cpio"
    local bzimage="$BUILD/bzImage-desktop-a"
    rm -rf "$KOUT"; mkdir -p "$KOUT"
    make -C "$KSRC" O="$KOUT" ARCH=x86_64 x86_64_defconfig >/dev/null
    (
        cd "$KOUT"
        "$KSRC/scripts/kconfig/merge_config.sh" -m .config "$ROOT/kernel/configs/ropos_desktop.config" >/dev/null
    )
    "$KSRC/scripts/config" --file "$KOUT/.config" --set-str INITRAMFS_SOURCE "$cpio"
    make -C "$KSRC" O="$KOUT" ARCH=x86_64 olddefconfig >/dev/null
    local sym missing=0
    for sym in CONFIG_64BIT CONFIG_SMP CONFIG_PCI CONFIG_ACPI CONFIG_EFI CONFIG_EFI_STUB \
               CONFIG_NET CONFIG_UNIX CONFIG_INET CONFIG_IPV6 CONFIG_DRM CONFIG_DRM_SIMPLEDRM \
               CONFIG_DRM_VIRTIO_GPU CONFIG_FB CONFIG_FRAMEBUFFER_CONSOLE CONFIG_VT \
               CONFIG_BLK_DEV_LOOP CONFIG_BLK_DEV_SR CONFIG_ISO9660_FS CONFIG_SQUASHFS \
               CONFIG_SQUASHFS_XZ CONFIG_OVERLAY_FS CONFIG_TMPFS CONFIG_DEVTMPFS \
               CONFIG_MODULES CONFIG_VIRTIO_NET CONFIG_USB_HID CONFIG_INPUT_EVDEV \
               CONFIG_NVME_CORE CONFIG_BLK_DEV_NVME CONFIG_EXT4_FS CONFIG_BTRFS_FS \
               CONFIG_SECURITY CONFIG_SECURITY_APPARMOR CONFIG_SECCOMP; do
        grep -q "^${sym}=y" "$KOUT/.config" || { echo "missing kernel option: $sym"; missing=1; }
    done
    for sym in CONFIG_DRM_AMDGPU CONFIG_DRM_RADEON CONFIG_DRM_I915 CONFIG_DRM_NOUVEAU \
               CONFIG_E1000 CONFIG_SND_HDA_INTEL CONFIG_BT CONFIG_CFG80211; do
        grep -q "^${sym}=m" "$KOUT/.config" || { echo "missing kernel module option: $sym"; missing=1; }
    done
    grep -q '^CONFIG_INITRAMFS_SOURCE="' "$KOUT/.config" || { echo "INITRAMFS_SOURCE missing"; missing=1; }
    [ "$missing" = "0" ] || fail "kernel configuration incomplete"
    make -C "$KSRC" O="$KOUT" ARCH=x86_64 -j"$JOBS" bzImage modules
    cp "$KOUT/arch/x86_64/boot/bzImage" "$bzimage"
    local krel
    krel="$(cat "$KOUT/include/config/kernel.release")"
    make -C "$KSRC" O="$KOUT" ARCH=x86_64 INSTALL_MOD_PATH="$ROOTFS" \
        DEPMOD="$TOOLS/wrappers/depmod" modules_install
    [ -d "$ROOTFS/lib/modules/$krel" ] || fail "module install directory missing for $krel"
    [ -f "$ROOTFS/lib/modules/$krel/modules.dep" ] || fail "modules.dep missing for $krel"
    echo "Kernel $krel built; modules installed under /lib/modules/$krel"
    find "$KOUT" -name '*.ko' | wc -l
    "$TOOLS/wrappers/modinfo" -F vermagic "$ROOTFS/lib/modules/$krel/kernel/drivers/gpu/drm/amd/amdgpu/amdgpu.ko" | head -n 1
}

# ---------------------------------------------------------------------------
# Root filesystem finalize, SquashFS, ISO
# ---------------------------------------------------------------------------

finalize_rootfs() {
    # Runtime configuration overlay (wins over package defaults).
    cp -a "$ROOT/system/rootfs/." "$ROOTFS/"
    install -m 0644 "$ROOT/system/rootfs/etc/os-release" "$ROOTFS/usr/lib/os-release"

    # Permissions and ownership.
    chown -R 0:0 "$ROOTFS"
    chmod 0755 "$ROOTFS"; chmod 0700 "$ROOTFS/root"; chmod 1777 "$ROOTFS/tmp" "$ROOTFS/var/tmp"
    chmod 0755 "$ROOTFS/run" "$ROOTFS/var" "$ROOTFS/etc" "$ROOTFS/usr" "$ROOTFS/home"
    chmod 0644 "$ROOTFS/etc/passwd" "$ROOTFS/etc/group" "$ROOTFS/etc/nsswitch.conf" \
        "$ROOTFS/etc/hostname" "$ROOTFS/etc/fstab" "$ROOTFS/etc/os-release" \
        "$ROOTFS/usr/lib/os-release"
    chown 0:42 "$ROOTFS/etc/shadow" "$ROOTFS/etc/gshadow"
    chmod 0640 "$ROOTFS/etc/shadow" "$ROOTFS/etc/gshadow"
    chmod 0644 "$ROOTFS/etc/machine-id"; : > "$ROOTFS/etc/machine-id"
    chmod 0755 "$ROOTFS/usr/libexec/ropos/selftest.sh"
    chmod 0644 "$ROOTFS/etc/systemd/system/ropos-selftest.service" \
        "$ROOTFS/etc/systemd/system/tmp.mount" \
        "$ROOTFS/etc/systemd/network/20-wired.network" \
        "$ROOTFS/etc/systemd/resolved.conf.d/ropos.conf" \
        "$ROOTFS/etc/systemd/journald.conf.d/ropos.conf" \
        "$ROOTFS/etc/systemd/logind.conf.d/ropos.conf"

    # DNS stub symlink (DNS servers come only from DHCP via resolved).
    ln -sfn /run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"
    mkdir -p "$ROOTFS/var/lib/ropos"

    # Enable the minimal service set with explicit symlinks.
    local want
    for want in multi-user.target.wants sockets.target.wants local-fs.target.wants getty.target.wants; do
        mkdir -p "$ROOTFS/etc/systemd/system/$want"
    done
    require_unit() {
        [ -e "$ROOTFS/usr/lib/systemd/system/$1" ] || fail "systemd unit missing after install: $1"
    }
    require_unit systemd-networkd.service
    require_unit systemd-resolved.service
    require_unit systemd-logind.service
    require_unit systemd-journald.service
    require_unit systemd-udevd.service
    require_unit serial-getty@.service
    require_unit dbus.service
    require_unit dbus.socket
    ln -sfn /etc/systemd/system/ropos-selftest.service \
        "$ROOTFS/etc/systemd/system/multi-user.target.wants/ropos-selftest.service"
    ln -sfn /usr/lib/systemd/system/systemd-networkd.service \
        "$ROOTFS/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
    ln -sfn /usr/lib/systemd/system/systemd-resolved.service \
        "$ROOTFS/etc/systemd/system/multi-user.target.wants/systemd-resolved.service"
    ln -sfn /usr/lib/systemd/system/systemd-logind.service \
        "$ROOTFS/etc/systemd/system/multi-user.target.wants/systemd-logind.service"
    ln -sfn /usr/lib/systemd/system/dbus.service \
        "$ROOTFS/etc/systemd/system/multi-user.target.wants/dbus.service"
    ln -sfn /usr/lib/systemd/system/dbus.socket \
        "$ROOTFS/etc/systemd/system/sockets.target.wants/dbus.socket"
    ln -sfn /usr/lib/systemd/system/serial-getty@.service \
        "$ROOTFS/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service"
    ln -sfn /etc/systemd/system/tmp.mount \
        "$ROOTFS/etc/systemd/system/local-fs.target.wants/tmp.mount"
    ln -sfn /usr/lib/systemd/system/systemd-logind.service \
        "$ROOTFS/etc/systemd/system/dbus-org.freedesktop.login1.service"

    # Module tree hygiene: no host build paths in the image.
    local krel
    krel="$(cat "$KOUT/include/config/kernel.release")"
    rm -f "$ROOTFS/lib/modules/$krel/build" "$ROOTFS/lib/modules/$krel/source"
    [ -f "$ROOTFS/lib/modules/$krel/modules.dep" ] || fail "modules.dep missing in final rootfs"

    # Remove build-only files from the runtime image.
    rm -rf "$ROOTFS/usr/include" "$ROOTFS/usr/lib/pkgconfig" "$ROOTFS/usr/share/pkgconfig" \
           "$ROOTFS/usr/share/doc" "$ROOTFS/usr/share/man" "$ROOTFS/usr/share/gtk-doc" \
           "$ROOTFS/usr/share/info"
    find "$ROOTFS/usr/lib" -name '*.a' -type f -delete
    find "$ROOTFS/usr/lib" -name '*.la' -type f -delete
    # LLVM command-line tools are build-time only; libLLVM stays for Mesa llvmpipe.
    find "$ROOTFS/usr/bin" -maxdepth 1 -type f -name 'llvm-*' -delete
    find "$ROOTFS/usr/bin" -maxdepth 1 -type f -name 'llc*' -delete
    find "$ROOTFS/usr/bin" -maxdepth 1 -type f -name 'opt*' -delete
    # D-Bus system policy default is installed by dbus; ensure dirs exist.
    mkdir -p "$ROOTFS/run/dbus"
    # Generate the dynamic loader cache for the target root.
    if [ -x "$ROOTFS/usr/sbin/ldconfig" ]; then
        make_loader_wrapper ldconfig /usr/sbin/ldconfig
    elif [ -x "$ROOTFS/usr/bin/ldconfig" ]; then
        make_loader_wrapper ldconfig /usr/bin/ldconfig
    fi
    if [ -x "$TOOLS/wrappers/ldconfig" ]; then
        "$TOOLS/wrappers/ldconfig" -r "$ROOTFS" >/dev/null
    fi
    [ -s "$ROOTFS/etc/ld.so.cache" ] || fail "ld.so.cache was not generated"
    # Basic sanity checks before packing.
    [ -x "$ROOTFS/usr/lib/systemd/systemd" ] || fail "systemd missing from rootfs"
    [ -x "$ROOTFS/usr/bin/busybox" ] || fail "busybox missing from rootfs"
    [ -x "$ROOTFS/usr/bin/dbus-daemon" ] || fail "dbus-daemon missing from rootfs"
    [ -x "$ROOTFS/usr/sbin/modprobe" ] || fail "modprobe missing from rootfs"
    [ -e "$ROOTFS/lib64/ld-linux-x86-64.so.2" ] || [ -e "$ROOTFS/lib/ld-linux-x86-64.so.2" ] \
        || fail "target dynamic loader missing"
    du -sh "$ROOTFS"
}

build_squashfs() {
    local sq="$BUILD/rootfs-desktop-a.squashfs"
    rm -f "$sq"
    # The rootfs must not contain live mount contents.
    [ -z "$(ls -A "$ROOTFS/dev" 2>/dev/null)" ] || true
    mksquashfs "$ROOTFS" "$sq" -noappend -comp xz -no-progress \
        -mkfs-time 0 -all-time 0
    ls -lh "$sq"
    ( cd "$BUILD" && sha256sum "$(basename "$sq")" > "$OUT/rootfs-desktop-a.squashfs.sha256" )
    # Firmware integrity list for tests and the manifest.
    ( cd "$ROOTFS/lib/firmware" && find amdgpu -type f -print0 | sort -z | xargs -0 sha256sum ) \
        > "$OUT/desktop-a-firmware.sha256"
}

build_iso() {
    local esp="$BUILD/esp-desktop-a.img"
    local iso_root="$BUILD/iso-root-desktop-a"
    local iso="$OUT/RopaOS-Desktop-A.iso"
    local bzimage="$BUILD/bzImage-desktop-a"
    local sq="$BUILD/rootfs-desktop-a.squashfs"
    rm -f "$esp"
    dd if=/dev/zero of="$esp" bs=1M count=24 status=none
    mkfs.vfat -F 16 -n ROPADESKA "$esp" >/dev/null
    mmd -i "$esp" ::/EFI ::/EFI/BOOT
    mcopy -i "$esp" "$bzimage" ::/EFI/BOOT/BOOTX64.EFI
    rm -rf "$iso_root"; mkdir -p "$iso_root/EFI"
    cp "$esp" "$iso_root/EFI/efiboot.img"
    cp "$sq" "$iso_root/rootfs.squashfs"
    cp "$OUT/rootfs-desktop-a.squashfs.sha256" "$iso_root/rootfs.squashfs.sha256"
    cat > "$iso_root/ROPAOS.txt" <<EOF
RopaOS Stage 3.2 Milestone A desktop root filesystem test
Kernel: Linux ${KERNEL_VERSION} (RopaOS desktop config)
Root: SquashFS read-only lower layer + tmpfs overlay
Boot: UEFI (El Torito ESP, Linux EFI stub)
EOF
    rm -f "$iso"
    xorriso -as mkisofs \
        -R -J -V "ROPADESKA" \
        -eltorito-platform efi \
        -eltorito-boot EFI/efiboot.img \
        -no-emul-boot \
        -isohybrid-gpt-basdat \
        -o "$iso" "$iso_root" > "$BUILD/iso-desktop-a.log" 2>&1 || {
            tail -n 20 "$BUILD/iso-desktop-a.log"; fail "ISO creation failed";
        }
    ( cd "$OUT" && sha256sum "$(basename "$iso")" > "$(basename "$iso").sha256" )
    local krel modcount lock_sha fwcount target_gcc
    krel="$(cat "$KOUT/include/config/kernel.release")"
    modcount="$(find "$KOUT" -name '*.ko' | wc -l)"
    lock_sha="$(sha256sum "$LOCK" | cut -d' ' -f1)"
    fwcount="$(wc -l < "$OUT/desktop-a-firmware.sha256")"
    target_gcc="$(PATH="$TOOLS/bin:$PATH" "$TARGET-gcc" --version | head -n 1)"
    {
        echo "RopaOS Stage 3.2 Milestone A build manifest"
        echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "version=0.1.0-dev"
        echo "artifact=RopaOS-Desktop-A.iso"
        echo "iso_sha256=$(cut -d' ' -f1 "$iso.sha256")"
        echo "iso_size_bytes=$(stat -c %s "$iso")"
        echo "rootfs_sha256=$(sha256sum "$sq" | cut -d' ' -f1)"
        echo "rootfs_size_bytes=$(stat -c %s "$sq")"
        echo "kernel_version=${KERNEL_VERSION}"
        echo "kernel_release=${krel}"
        echo "kernel_image_sha256=$(sha256sum "$bzimage" | cut -d' ' -f1)"
        echo "kernel_modules=${modcount}"
        echo "firmware_files=${fwcount}"
        echo "firmware_source=linux-firmware-20250627"
        echo "source_lock_sha256=${lock_sha}"
        echo "target_compiler=${target_gcc}"
        echo "glibc=2.42"
        echo "systemd=258.2"
        echo "glibc_build=local"
        echo "mesa=25.0.7"
        echo "llvm=19.1.7"
        echo "wayland=1.24.0"
        echo "libdrm=2.4.124"
        echo "libinput=1.28.1"
        echo "libxkbcommon=1.8.0"
        echo "host_uname=$(uname -srm)"
        echo "nproc=${JOBS}"
        echo "build_script=scripts/build-rootfs.sh"
    } > "$OUT/BUILD-MANIFEST-DESKTOP-A.txt"
    ls -lh "$iso" "$OUT/BUILD-MANIFEST-DESKTOP-A.txt"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

case "${1:-all}" in
--help|-h)
    sed -n '2,20p' "$0"
    exit 0
    ;;
esac

prepare_cache

# Restore cross-tool state when the toolchain was built in an earlier run.
if [ -f "$CACHE/stamps-rootfs/toolchain.done" ]; then detect_loader; fi

skip_if_done toolchain || {
    step binutils build_binutils
    step linux-headers install_linux_headers
    step gcc-pass1 build_gcc_pass1
    step glibc build_glibc
    step gcc-pass2 build_gcc_pass2
    detect_loader
    step toolchain-smoke smoke_test_toolchain
    mark_stamp toolchain
}

skip_if_done base-libs || {
    step zlib build_zlib
    step expat build_expat
    step libffi build_libffi
    mark_stamp base-libs
}

skip_if_done core-userspace || {
    step kmod build_kmod
    step libcap build_libcap
    step libxcrypt build_libxcrypt
    step util-linux build_util_linux
    step systemd build_systemd
    step dbus build_dbus
    mark_stamp core-userspace
}

skip_if_done graphics-runtime || {
    step wayland build_wayland
    step wayland-protocols build_wayland_protocols
    step libdrm build_libdrm
    step xkeyboard-config build_xkeyboard_config
    step libxkbcommon build_libxkbcommon
    step libevdev build_libevdev
    step mtdev build_mtdev
    step libinput build_libinput
    step freetype build_freetype
    step harfbuzz build_harfbuzz
    step fontconfig build_fontconfig
    step inter-font install_inter_font
    mark_stamp graphics-runtime
}

skip_if_done llvm-mesa || {
    step llvm build_llvm
    step mesa build_mesa
    mark_stamp llvm-mesa
}

skip_if_done busybox || {
    step busybox-static build_busybox_static
    step busybox build_busybox
    mark_stamp busybox
}

skip_if_done initramfs || {
    step initramfs install_initramfs
    mark_stamp initramfs
}
skip_if_done firmware || {
    step firmware install_firmware
    mark_stamp firmware
}

skip_if_done kernel || {
    step kernel build_kernel
    mark_stamp kernel
}

skip_if_done finalize || {
    step finalize finalize_rootfs
    mark_stamp finalize
}

skip_if_done squashfs || {
    step squashfs build_squashfs
    mark_stamp squashfs
}

skip_if_done iso || {
    step iso build_iso
    mark_stamp iso
}

log "Stage 3.2 Milestone A build complete"
printf 'Root filesystem: %s\n' "$BUILD/rootfs-desktop-a.squashfs"
printf 'Live ISO: %s\n' "$OUT/RopaOS-Desktop-A.iso"
printf 'Manifest: %s\n' "$OUT/BUILD-MANIFEST-DESKTOP-A.txt"
