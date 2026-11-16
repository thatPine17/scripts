#!/bin/bash
# Mirror the phone with scrcpy over Wi-Fi / Tailscale (no USB).
# Requires: Wireless debugging enabled + paired once, `phone` in /etc/hosts.
# Android picks a new random connect port each time Wireless debugging is
# toggled, and mDNS doesn't cross Tailscale, so the port is found by scanning.
#
# Usage: scrcpy-wifi.sh [extra scrcpy args]
# Env:   PHONE_HOST (default: phone)   BITRATE (default: 8M)
#        FIXED_PORT (default: 5555, set up by phone/adb-5555.sh at boot)

HOST="${PHONE_HOST:-phone}"
FIXED_PORT="${FIXED_PORT:-5555}"
BITRATE="${BITRATE:-8M}"

# Echo the serial of an already-connected, usable device for $HOST.
connected_serial() {
    adb devices | awk -v h="$HOST:" 'index($1, h) == 1 && $2 == "device" {print $1; exit}'
}

find_and_connect() {
    echo "🔍 Scanning $HOST for the Wireless debugging port..."
    local ports port
    ports=$(nmap -Pn -p 30000-50000 --open -T4 "$HOST" 2>/dev/null \
        | awk -F/ '/^[0-9]+\/tcp +open/ {print $1}')
    for port in $ports; do
        timeout 8 adb connect "$HOST:$port" >/dev/null 2>&1
        if [ -n "$(connected_serial)" ]; then
            return 0
        fi
        adb disconnect "$HOST:$port" >/dev/null 2>&1   # not the right port
    done
    return 1
}

# Drop stale entries (offline/unauthorized) from earlier runs.
adb devices | awk -v h="$HOST:" 'index($1, h) == 1 && $2 != "device" {print $1}' \
    | xargs -r -n1 adb disconnect >/dev/null 2>&1

serial=$(connected_serial)
if [ -z "$serial" ]; then
    # Fast path: phone/adb-5555.sh switches adbd to a fixed port after boot.
    timeout 5 adb connect "$HOST:$FIXED_PORT" >/dev/null 2>&1
    serial=$(connected_serial)
fi
if [ -z "$serial" ]; then
    echo "ℹ️  $HOST:$FIXED_PORT not available, falling back to port scan."
    if ! find_and_connect; then
        echo "❌ Couldn't connect to $HOST."
        echo "   Check: phone online in Tailscale, Wireless debugging ON, phone paired."
        exit 1
    fi
    serial=$(connected_serial)
fi

echo "✅ Connected to $serial. Launching scrcpy..."
exec scrcpy -s "$serial" -b "$BITRATE" --turn-screen-off --stay-awake --keyboard=uhid "$@"
