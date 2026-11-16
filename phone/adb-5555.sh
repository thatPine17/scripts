#!/data/data/com.termux/files/usr/bin/bash
# Runs on the PHONE inside Termux. Copy to ~/.termux/tasker/adb-5555.sh
# (chmod +x) and call it from MacroDroid via the Termux:Tasker plugin,
# AFTER Wireless debugging is turned on and BEFORE Shizuku is started.
#
# Wireless debugging listens on a random port that changes every time it is
# toggled. This script finds that port locally, connects to the phone's own
# adbd as a paired client, and runs `adb tcpip 5555` so the desktop can use a
# fixed port (phone:5555) with no scanning. Needs Termux's adb paired once
# with the phone (adb pair localhost:<pairport> <code>).
#
# Log: ~/adb-5555.log (overwritten each run)

LOG="$HOME/adb-5555.log"
exec >"$LOG" 2>&1
echo "$(date) start"

TARGET=5555
WAIT=90   # seconds to wait for Wireless debugging to come up

port_open() { nmap -Pn -n -p "$1" --open 127.0.0.1 2>/dev/null | grep -q "^$1/tcp open"; }

# Already switched (e.g. script re-run)? Nothing to do.
if port_open "$TARGET"; then
    echo "port $TARGET already open"
    exit 0
fi

# Scan loopback for open high ports (this adb build has no mDNS support).
# More than one can be open (e.g. the pairing service while its dialog is
# showing), so try each until one accepts an authorised adb connection.
open_ports() {
    nmap -Pn -n -p 30000-50000 --open 127.0.0.1 2>/dev/null \
        | awk -F/ '/^[0-9]+\/tcp +open/ {print $1}'
}

port=""
saw_ports=0
for _ in $(seq 1 $((WAIT / 5))); do
    for p in $(open_ports); do
        saw_ports=1
        adb connect "localhost:$p" >/dev/null 2>&1
        if adb devices | grep -q "localhost:$p[[:space:]]*device"; then
            port=$p
            break 2
        fi
        adb disconnect "localhost:$p" >/dev/null 2>&1
    done
    sleep 2
done

if [ -z "$port" ]; then
    if [ "$saw_ports" = 1 ]; then
        echo "ports open but none accepted: pair first with: adb pair localhost:<pairport> <code>"
    else
        echo "no Wireless debugging port found after ${WAIT}s (is it on, and is Wi-Fi connected?)"
    fi
    adb kill-server
    exit 2
fi
echo "wireless debugging port: $port"

adb -s "localhost:$port" tcpip "$TARGET"

# adbd restarts on the new port; give it a moment, then verify.
for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 1
    port_open "$TARGET" && { echo "OK: adb now listening on $TARGET"; adb kill-server; exit 0; }
done

echo "FAILED: $TARGET not open after tcpip"
adb kill-server
exit 3
