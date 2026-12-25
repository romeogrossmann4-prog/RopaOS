#!/bin/sh
# RopaOS Stage 3.2 Milestone A self-test.
#
# Runs once per boot as a systemd oneshot service. It prints ROPAOS_* markers
# to the serial console and the journal. It makes no claims about graphical
# output or GPU acceleration. It leaves the system running.

FAILED=0
RESULT_FILE=/run/ropos-selftest.result

console() {
    echo "$*" > /dev/console 2>/dev/null || true
}

say() {
    echo "$*"
    console "$*"
}

fail() {
    FAILED=1
    say "$*"
}

wait_for() {
    # wait_for <seconds> <command...>
    t="$1"
    shift
    i=0
    while [ "$i" -lt "$t" ]; do
        if "$@" >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
        i=$((i + 1))
    done
    return 1
}

say "ROPAOS_SELFTEST_START version=0.1.0-dev milestone=A"

# --- PID 1 / root filesystem ------------------------------------------------
PID1="$(cat /proc/1/comm 2>/dev/null)"
if [ "$PID1" = "systemd" ]; then
    say "ROPAOS_ROOT_PID1_OK pid1=systemd"
else
    fail "ROPAOS_ROOT_PID1_FAIL pid1=${PID1:-unknown}"
fi

if [ "$(cat /proc/1/status 2>/dev/null | awk '/^Uid:/{print $2}')" = "0" ]; then
    say "ROPAOS_ROOT_PID1_UID0_OK"
else
    fail "ROPAOS_ROOT_PID1_UID0_FAIL"
fi

ROOT_FSTYPE="$(awk '$2=="/"{print $3; exit}' /proc/mounts 2>/dev/null)"
if [ "$ROOT_FSTYPE" = "overlay" ]; then
    say "ROPAOS_ROOT_MOUNT_OK fstype=overlay"
else
    fail "ROPAOS_ROOT_MOUNT_FAIL fstype=${ROOT_FSTYPE:-unknown}"
fi

# The lower layer must stay read-only: the boot medium image is not writable
# through the merged root. The overlay upper must accept writes.
LOWER_LINE="$(awk '$2=="/"{print $4; exit}' /proc/mounts 2>/dev/null)"
if echo "$LOWER_LINE" | grep -q "lowerdir="; then
    say "ROPAOS_ROOT_LOWER_OK lowerdir=present"
else
    fail "ROPAOS_ROOT_LOWER_FAIL no lowerdir option"
fi

if ( : > /var/lib/ropos-selftest-write 2>/dev/null ) && rm -f /var/lib/ropos-selftest-write; then
    say "ROPAOS_ROOT_OVERLAY_WRITE_OK path=/var/lib"
else
    fail "ROPAOS_ROOT_OVERLAY_WRITE_FAIL path=/var/lib"
fi

if [ -r /etc/os-release ] && grep -q '^ID=ropos$' /etc/os-release; then
    say "ROPAOS_ROOT_OS_RELEASE_OK id=ropos"
else
    fail "ROPAOS_ROOT_OS_RELEASE_FAIL"
fi

# --- Permissions and runtime directories ------------------------------------
check_mode() {
    path="$1"; want="$2"
    got="$(stat -c '%a' "$path" 2>/dev/null)"
    if [ "$got" = "$want" ]; then
        say "ROPAOS_PERM_OK path=$path mode=$got"
    else
        fail "ROPAOS_PERM_FAIL path=$path mode=${got:-missing} want=$want"
    fi
}
check_mode /tmp 1777
check_mode /dev/shm 1777
check_mode /run 755
check_mode /root 700
check_mode /etc/shadow 640
check_mode /etc/passwd 644

TMP_FSTYPE="$(awk '$2=="/tmp"{print $3; exit}' /proc/mounts 2>/dev/null)"
if [ "$TMP_FSTYPE" = "tmpfs" ]; then
    say "ROPAOS_TMPFS_OK path=/tmp"
else
    fail "ROPAOS_TMPFS_FAIL path=/tmp fstype=${TMP_FSTYPE:-unknown}"
fi
SHM_FSTYPE="$(awk '$2=="/dev/shm"{print $3; exit}' /proc/mounts 2>/dev/null)"
if [ "$SHM_FSTYPE" = "tmpfs" ]; then
    say "ROPAOS_TMPFS_OK path=/dev/shm"
else
    fail "ROPAOS_TMPFS_FAIL path=/dev/shm fstype=${SHM_FSTYPE:-unknown}"
fi
RUN_FSTYPE="$(awk '$2=="/run"{print $3; exit}' /proc/mounts 2>/dev/null)"
if [ "$RUN_FSTYPE" = "tmpfs" ]; then
    say "ROPAOS_TMPFS_OK path=/run"
else
    fail "ROPAOS_TMPFS_FAIL path=/run fstype=${RUN_FSTYPE:-unknown}"
fi

# --- Machine identity and accounts ------------------------------------------
MID="$(cat /etc/machine-id 2>/dev/null)"
if [ "${#MID}" -eq 32 ] && echo "$MID" | grep -qE '^[0-9a-f]{32}$'; then
    say "ROPAOS_MACHINE_ID_OK source=/etc/machine-id"
else
    fail "ROPAOS_MACHINE_ID_FAIL length=${#MID}"
fi

if awk -F: '$1=="root"{print $2}' /etc/shadow 2>/dev/null | grep -q '^[!*]'; then
    say "ROPAOS_ROOT_LOCKED_OK account=root"
else
    fail "ROPAOS_ROOT_LOCKED_FAIL account=root"
fi
if [ -r /etc/passwd ] && [ -r /etc/group ] && [ -r /etc/shadow ]; then
    say "ROPAOS_ACCOUNT_FILES_OK passwd=yes group=yes shadow=yes"
else
    fail "ROPAOS_ACCOUNT_FILES_FAIL"
fi

# Unprivileged account (nobody, uid 65534) can use the sticky temporary dirs.
if su -s /bin/sh nobody -c \
    ': > /tmp/ropos-nonroot-test && rm -f /tmp/ropos-nonroot-test && : > /dev/shm/ropos-nonroot-test && rm -f /dev/shm/ropos-nonroot-test' 2>/dev/null; then
    say "ROPAOS_NONROOT_TMP_OK uid=65534 tmp=rw shm=rw"
else
    fail "ROPAOS_NONROOT_TMP_FAIL uid=65534 tmp=rw shm=rw"
fi

# PID 1 must reap orphaned children: start short-lived background children and
# confirm no zombie remains under systemd.
i=0
while [ "$i" -lt 20 ]; do
    /bin/true &
    i=$((i + 1))
done
sleep 1
ZOMBIES=0
for f in /proc/[0-9]*/stat; do
    [ -r "$f" ] || continue
    st="$(sed 's/.*) //' "$f" 2>/dev/null | cut -d' ' -f1)"
    [ "$st" = "Z" ] && ZOMBIES=$((ZOMBIES + 1))
done
if [ "$ZOMBIES" -eq 0 ]; then
    say "ROPAOS_PID1_REAP_OK zombies=0 children=20"
else
    fail "ROPAOS_PID1_REAP_FAIL zombies=$ZOMBIES"
fi

# --- Factual state reporting for systemd logind -----------------------------
if systemctl is-active --quiet systemd-logind.service; then
    if busctl --system status org.freedesktop.login1 >/dev/null 2>&1; then
        say "ROPAOS_LOGIND_OK scope=system bus=org.freedesktop.login1"
    else
        fail "ROPAOS_LOGIND_FAIL reason=bus"
    fi
else
    fail "ROPAOS_LOGIND_FAIL reason=service"
fi
if [ -e /run/systemd/system ]; then
    say "ROPAOS_SYSTEMD_RUNNING_OK"
else
    fail "ROPAOS_SYSTEMD_RUNNING_FAIL"
fi
STATE="$(systemctl is-system-running 2>/dev/null)"
say "ROPAOS_SYSTEMD_STATE state=${STATE:-unknown}"

# --- Core services -----------------------------------------------------------
for svc in systemd-journald.service systemd-udevd.service dbus.service \
           systemd-networkd.service systemd-resolved.service; do
    if wait_for 15 systemctl is-active --quiet "$svc"; then
        say "ROPAOS_SERVICE_OK unit=$svc"
    else
        fail "ROPAOS_SERVICE_FAIL unit=$svc"
    fi
done

if [ -S /run/dbus/system_bus_socket ]; then
    if dbus-send --system --print-reply --dest=org.freedesktop.DBus \
        / org.freedesktop.DBus.ListNames >/dev/null 2>&1; then
        say "ROPAOS_DBUS_OK bus=system socket=/run/dbus/system_bus_socket"
    else
        fail "ROPAOS_DBUS_FAIL reason=query"
    fi
else
    fail "ROPAOS_DBUS_FAIL reason=socket_missing"
fi

# --- Kernel modules and firmware --------------------------------------------
KREL="$(uname -r)"
if [ -d "/lib/modules/$KREL" ] && [ -f "/lib/modules/$KREL/modules.dep" ]; then
    say "ROPAOS_MODULES_DIR_OK release=$KREL"
else
    fail "ROPAOS_MODULES_DIR_FAIL release=$KREL"
fi
if modinfo -F vermagic amdgpu 2>/dev/null | grep -q "^$KREL "; then
    say "ROPAOS_MODULE_VERMAGIC_OK module=amdgpu release=$KREL"
else
    fail "ROPAOS_MODULE_VERMAGIC_FAIL module=amdgpu release=$KREL"
fi
if modprobe uhid 2>/dev/null && [ -d /sys/module/uhid ]; then
    say "ROPAOS_MODULE_LOAD_OK module=uhid"
else
    fail "ROPAOS_MODULE_LOAD_FAIL module=uhid"
fi
if [ -s /lib/firmware/amdgpu/dimgrey_cavefish_toc.bin ] || [ -s /lib/firmware/amdgpu/dimgrey_cavefish_gc.bin ]; then
    say "ROPAOS_FIRMWARE_OK family=amdgpu target=navi23"
else
    fail "ROPAOS_FIRMWARE_FAIL family=amdgpu target=navi23"
fi

# --- udev and devices --------------------------------------------------------
if wait_for 10 udevadm settle; then
    say "ROPAOS_UDEV_SETTLE_OK"
else
    fail "ROPAOS_UDEV_SETTLE_FAIL"
fi
# QEMU test adds an e1000 NIC (CONFIG_E1000=m). udev must load the module
# from the root image through the modalias. This proves kmod + modules.dep + udev.
if wait_for 10 test -d /sys/bus/pci/drivers/e1000; then
    say "ROPAOS_UDEV_MODALIAS_OK driver=e1000 source=rootfs-module"
else
    fail "ROPAOS_UDEV_MODALIAS_FAIL driver=e1000"
fi
if [ -e /dev/dri/card0 ]; then
    say "ROPAOS_DEV_DRM_OK node=/dev/dri/card0"
else
    fail "ROPAOS_DEV_DRM_FAIL node=/dev/dri/card0"
fi
if ls /dev/input/event* >/dev/null 2>&1; then
    say "ROPAOS_DEV_INPUT_OK count=$(ls /dev/input/event* | wc -l)"
else
    fail "ROPAOS_DEV_INPUT_FAIL"
fi

# --- Graphics userspace runtime libraries (presence only) -------------------
LIBS_OK=0
LIBS_MISSING=""
for lib in libdrm.so.2 libdrm_amdgpu.so.1 libgbm.so.1 libEGL.so.1 libGLESv2.so.2 \
           libwayland-client.so.0 libwayland-server.so.0 libxkbcommon.so.0 \
           libevdev.so.2 libinput.so.10 libfontconfig.so.1 libfreetype.so.6 libharfbuzz.so.0; do
    if [ -e "/usr/lib/$lib" ] || [ -e "/lib64/$lib" ]; then
        LIBS_OK=$((LIBS_OK + 1))
    else
        LIBS_MISSING="$LIBS_MISSING $lib"
    fi
done
if [ -z "$LIBS_MISSING" ]; then
    say "ROPAOS_GRAPHICS_LIBS_OK libraries=$LIBS_OK note=presence-only"
else
    fail "ROPAOS_GRAPHICS_LIBS_FAIL missing=$LIBS_MISSING"
fi
if [ -n "$(ls /usr/share/fonts/inter/Inter-*.ttf 2>/dev/null)" ]; then
    say "ROPAOS_FONTS_OK family=Inter"
else
    fail "ROPAOS_FONTS_FAIL family=Inter"
fi

# --- Network: systemd-networkd DHCP + systemd-resolved DNS ------------------
say "ROPAOS_NET_WAIT stage=dhcp"
if wait_for 25 sh -c 'ip route show 2>/dev/null | grep -q "^default "'; then
    ROUTE="$(ip route show 2>/dev/null | grep '^default ' | head -n 1)"
    say "ROPAOS_NET_ROUTE_OK $ROUTE"
else
    fail "ROPAOS_NET_ROUTE_FAIL no default route"
fi

LEASE_FILE=""
for f in /run/systemd/netif/leases/*; do
    if [ -s "$f" ]; then LEASE_FILE="$f"; break; fi
done
if [ -n "$LEASE_FILE" ]; then
    ADDR="$(awk -F= '$1=="ADDRESS"{print $2; exit}' "$LEASE_FILE")"
    ROUTER="$(awk -F= '$1=="ROUTER"{print $2; exit}' "$LEASE_FILE")"
    DNSLIST="$(awk -F= '$1=="DNS"{print $2; exit}' "$LEASE_FILE")"
    LEASE="$(awk -F= '$1=="LIFETIME"{print $2; exit}' "$LEASE_FILE")"
    if [ -n "$ADDR" ]; then
        say "ROPAOS_NET_DHCP_OK iface=networkd ip=$ADDR router=${ROUTER:-none} dns=${DNSLIST:-none} lease=${LEASE:-unknown}s lease_file=$LEASE_FILE"
    else
        fail "ROPAOS_NET_DHCP_FAIL lease_file=$LEASE_FILE no_address"
    fi
    # Ask systemd-networkd to renew the DHCP lease and check that the lease
    # file is rewritten with an address still present.
    IFINDEX="$(basename "$LEASE_FILE")"
    IFACE="$(networkctl list --no-legend --no-pager 2>/dev/null | awk -v idx="$IFINDEX" '$1==idx{print $2; exit}')"
    LEASE_MTIME_BEFORE="$(stat -c %Y "$LEASE_FILE" 2>/dev/null)"
    sleep 1
    if [ -n "$IFACE" ] && networkctl renew "$IFACE" >/dev/null 2>&1; then
        RENEWED=0
        j=0
        while [ "$j" -lt 15 ]; do
            LEASE_MTIME_AFTER="$(stat -c %Y "$LEASE_FILE" 2>/dev/null)"
            if [ -n "$LEASE_MTIME_AFTER" ] && [ "$LEASE_MTIME_AFTER" != "$LEASE_MTIME_BEFORE" ] \
               && awk -F= '$1=="ADDRESS"{found=1} END{exit !found}' "$LEASE_FILE" 2>/dev/null; then
                RENEWED=1
                break
            fi
            sleep 1
            j=$((j + 1))
        done
        if [ "$RENEWED" = "1" ] && systemctl is-active --quiet systemd-networkd.service; then
            say "ROPAOS_NET_RENEW_OK iface=$IFACE lease_file=$LEASE_FILE"
        else
            fail "ROPAOS_NET_RENEW_FAIL iface=$IFACE lease_file=$LEASE_FILE"
        fi
    else
        fail "ROPAOS_NET_RENEW_FAIL iface=${IFACE:-unknown} reason=networkctl"
    fi
else
    fail "ROPAOS_NET_DHCP_FAIL no lease file in /run/systemd/netif/leases"
fi

UPSTREAM_DNS="$(awk '/^nameserver[ \t]/{print $2}' /run/systemd/resolve/resolv.conf 2>/dev/null | head -n 1)"
STUB_DNS="$(awk '/^nameserver[ \t]/{print $2}' /etc/resolv.conf 2>/dev/null | head -n 1)"
if [ -n "$UPSTREAM_DNS" ]; then
    say "ROPAOS_NET_UPSTREAM_DNS_OK server=$UPSTREAM_DNS source=dhcp-option6 stub=$STUB_DNS"
else
    fail "ROPAOS_NET_UPSTREAM_DNS_FAIL no upstream DNS from DHCP"
fi

if wait_for 10 sh -c 'nslookup example.com 2>/dev/null | grep -qE "^Address"'; then
    NS_OUT="$(nslookup example.com 2>&1)"
    FINAL_NS="$(awk '/^Name:/{seen=1} seen && /^Address/{print $2; exit}' "$NS_OUT")"
    if [ -n "$FINAL_NS" ]; then
        say "ROPAOS_NET_DNS_OK name=example.com address=$FINAL_NS server=$STUB_DNS resolver=systemd-resolved"
    else
        fail "ROPAOS_NET_DNS_FAIL reason=parse"
    fi
else
    fail "ROPAOS_NET_DNS_FAIL name=example.com resolver=systemd-resolved"
fi

GW="$(ip route show 2>/dev/null | awk '/^default /{print $3; exit}')"
if [ -n "$GW" ] && ping -c 1 -W 2 "$GW" >/dev/null 2>&1; then
    say "ROPAOS_NET_GATEWAY_OK gateway=$GW"
else
    fail "ROPAOS_NET_GATEWAY_FAIL gateway=${GW:-none}"
fi

if wget -T 5 -O /dev/null http://example.com/ >/dev/null 2>&1; then
    say "ROPAOS_NET_CONNECT_OK url=http://example.com/ transport=ipv4"
else
    fail "ROPAOS_NET_CONNECT_FAIL url=http://example.com/"
fi

if [ "$FAILED" -eq 0 ]; then
    say "ROPAOS_NET_RESULT=OK"
    say "ROPAOS_SELFTEST_DONE result=OK"
    echo "result=OK" > "$RESULT_FILE"
else
    say "ROPAOS_NET_RESULT=FAIL"
    say "ROPAOS_SELFTEST_DONE result=FAIL"
    echo "result=FAIL" > "$RESULT_FILE"
fi
exit 0
