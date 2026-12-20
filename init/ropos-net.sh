#!/bin/sh
# RopaOS Stage 3.1.2 boot network setup and validation.
#
# Runs from ropa-init before the console shell. Each network layer prints its
# own ROPAOS_NET_* marker to the console (serial) so driver binding, interface
# creation, DHCP, routing, DNS and outbound connectivity stay distinguishable.
# The script has bounded waits and always returns to the boot process.

UDHCPC_SCRIPT="/usr/share/udhcpc/default.script"
DHCP_ATTEMPTS=5
DHCP_TIMEOUT=2
DNS_TEST_NAME="example.com"
CONNECT_URL="http://example.com/"

FAILED=0

fail() {
    FAILED=1
}

find_iface() {
    if [ -e /sys/class/net/eth0 ]; then
        echo eth0
        return 0
    fi
    for d in /sys/class/net/*; do
        [ -e "$d" ] || continue
        n="${d##*/}"
        case "$n" in
        lo|sit*|ip6tnl*|tunl*|erspan*|gre*|gretap*|ip6gre*|ip_vti*|ip6_vti*) continue ;;
        esac
        echo "$n"
        return 0
    done
    return 1
}

IFACE="$(find_iface)" || {
    echo "ROPAOS_NET_IFACE_FAIL no network interface in /sys/class/net"
    echo "ROPAOS_NET_RESULT=FAIL"
    exit 1
}

MAC="$(cat "/sys/class/net/$IFACE/address" 2>/dev/null)"
echo "ROPAOS_NET_IFACE_OK iface=$IFACE mac=${MAC:-unknown}"

# Layer 1: driver binding. The netdev must have a bound device driver.
DRV=""
if [ -e "/sys/class/net/$IFACE/device/driver" ]; then
    DRV="$(basename "$(readlink "/sys/class/net/$IFACE/device/driver")")"
fi
if [ -n "$DRV" ]; then
    echo "ROPAOS_NET_DRIVER_BOUND iface=$IFACE driver=$DRV"
else
    echo "ROPAOS_NET_DRIVER_FAIL iface=$IFACE no bound driver in sysfs"
    fail
fi

# Layer 2: DHCP. Bring the link up, then try a bounded DHCP exchange.
ip link set "$IFACE" up 2>/dev/null || ifconfig "$IFACE" up 2>/dev/null || true
LOG="/run/udhcpc.$IFACE.log"
INFO="/run/udhcpc.$IFACE.info"
rm -f "$INFO" "$LOG"

echo "ROPAOS_NET_DHCP_START iface=$IFACE attempts=$DHCP_ATTEMPTS timeout=${DHCP_TIMEOUT}s"
udhcpc -i "$IFACE" -n -q -t "$DHCP_ATTEMPTS" -T "$DHCP_TIMEOUT" \
    -s "$UDHCPC_SCRIPT" -p "/run/udhcpc.$IFACE.pid" \
    -x hostname:ropos > "$LOG" 2>&1
RC=$?

IP=""
SUBNET=""
ROUTER=""
DNS=""
DOMAIN=""
LEASE=""
if [ "$RC" -eq 0 ] && [ -s "$INFO" ]; then
    while IFS='=' read -r key value; do
        case "$key" in
        ip) IP="$value" ;;
        subnet) SUBNET="$value" ;;
        router) ROUTER="$value" ;;
        dns) DNS="$value" ;;
        domain) DOMAIN="$value" ;;
        lease) LEASE="$value" ;;
        esac
    done < "$INFO"
fi

# The lease values are external input: accept only a dotted numeric IPv4 address.
case "$IP" in
""|*[!0-9.]*) IP="" ;;
esac

if [ -z "$IP" ]; then
    echo "ROPAOS_NET_DHCP_FAIL iface=$IFACE rc=$RC"
    if [ -s "$LOG" ]; then
        while IFS= read -r line; do echo "udhcpc: $line"; done < "$LOG"
    fi
    echo "ROPAOS_NET_ROUTE_SKIPPED no DHCP lease"
    echo "ROPAOS_NET_DNS_SKIPPED no DHCP lease"
    echo "ROPAOS_NET_CONNECT_SKIPPED no DHCP lease"
    echo "ROPAOS_NET_RESULT=FAIL"
    exit 1
fi

echo "ROPAOS_NET_DHCP_OK iface=$IFACE ip=$IP netmask=${SUBNET:-unknown} router=${ROUTER:-none} dns=${DNS:-none} domain=${DOMAIN:-none} lease=${LEASE:-unknown}s"

# Layer 3: routing table and default gateway.
ROUTE_LINE="$(ip route list 2>/dev/null | grep '^default' | head -n 1)"
if [ -n "$ROUTE_LINE" ]; then
    echo "ROPAOS_NET_ROUTE_OK $ROUTE_LINE"
else
    echo "ROPAOS_NET_ROUTE_FAIL no default route for $IFACE"
    fail
fi

# Layer 4: DNS resolution through the DHCP-provided resolver.
NS="$(awk '/^nameserver[ \t]/{print $2; exit}' /etc/resolv.conf 2>/dev/null)"
if [ -z "$NS" ]; then
    echo "ROPAOS_NET_DNS_FAIL no nameserver in /etc/resolv.conf (DHCP option 6 empty)"
    fail
else
    NS_OUT="$(nslookup "$DNS_TEST_NAME" 2>&1)"
    NS_RC=$?
    ADDR="$(printf '%s\n' "$NS_OUT" | awk '/^Address/ && $NF !~ /:53$/ { sub(/^Address[^:]*:[ \t]*/, ""); print $1; exit }')"
    if [ "$NS_RC" -eq 0 ] && [ -n "$ADDR" ]; then
        echo "ROPAOS_NET_DNS_OK server=$NS name=$DNS_TEST_NAME address=$ADDR"
    else
        echo "ROPAOS_NET_DNS_FAIL server=$NS name=$DNS_TEST_NAME rc=$NS_RC"
        printf '%s\n' "$NS_OUT" | while IFS= read -r line; do echo "nslookup: $line"; done
        fail
    fi
fi

# Layer 5a: gateway reachability (local link, via ICMP echo).
GW="$(printf '%s\n' "$ROUTER" | awk '{print $1}')"
if [ -n "$GW" ]; then
    if ping -c 1 -W 2 "$GW" >/dev/null 2>&1; then
        echo "ROPAOS_NET_GATEWAY_OK gateway=$GW"
    else
        echo "ROPAOS_NET_GATEWAY_FAIL gateway=$GW"
        fail
    fi
else
    echo "ROPAOS_NET_GATEWAY_FAIL no DHCP router"
    fail
fi

# Layer 5b: outbound connectivity (HTTP GET over the QEMU user-mode network).
WGET_LOG="/run/wget-test.log"
if wget -q -T 5 -O /dev/null "$CONNECT_URL" > "$WGET_LOG" 2>&1; then
    echo "ROPAOS_NET_CONNECT_OK url=$CONNECT_URL"
else
    WGET_RC=$?
    echo "ROPAOS_NET_CONNECT_FAIL url=$CONNECT_URL rc=$WGET_RC"
    if [ -s "$WGET_LOG" ]; then
        while IFS= read -r line; do echo "wget: $line"; done < "$WGET_LOG"
    fi
    fail
fi

if [ "$FAILED" -eq 0 ]; then
    echo "ROPAOS_NET_RESULT=OK"
    exit 0
fi
echo "ROPAOS_NET_RESULT=FAIL"
exit 1
