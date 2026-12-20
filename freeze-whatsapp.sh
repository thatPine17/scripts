#!/bin/bash
# Toggle "frozen" WhatsApp: closes the WhatsApp Web PWA on this PC and cuts the
# phone's WhatsApp off the network over wireless adb. Run it again to undo.
# Meant to be run from the phone through KDE Connect (Run Command).
#
# Usage: freeze-whatsapp.sh [freeze|unfreeze]   (no argument = toggle)
# Env:   PHONE_HOST (default: phone)   FIXED_PORT (default: 5555)
# Phone connection logic is the same as scrcpy-wifi.sh.

export PATH="/usr/bin:/bin:$PATH"   # KDE Connect may start us with a minimal PATH

HOST="${PHONE_HOST:-phone}"
FIXED_PORT="${FIXED_PORT:-5555}"
PKG="com.whatsapp"
# WhatsApp Web PWA (Helium). This is the real Wayland window class; the
# StartupWMClass in the .desktop file (crx_...) does not match any window.
PWA_CLASS="chrome-hnpfjngllnobngcgfapefoaidbinmjnm-Default"

say() {
    echo "$*"
    notify-send -a "Freeze WhatsApp" "Freeze WhatsApp" "$*" 2>/dev/null
}

connected_serial() {
    adb devices | awk -v h="$HOST:" 'index($1, h) == 1 && $2 == "device" {print $1; exit}'
}

find_and_connect() {
    local ports port
    ports=$(nmap -Pn -p 30000-50000 --open -T4 "$HOST" 2>/dev/null \
        | awk -F/ '/^[0-9]+\/tcp +open/ {print $1}')
    for port in $ports; do
        timeout 8 adb connect "$HOST:$port" >/dev/null 2>&1
        [ -n "$(connected_serial)" ] && return 0
        adb disconnect "$HOST:$port" >/dev/null 2>&1
    done
    return 1
}

# Close only the WhatsApp PWA window(s). Never kill the process: it is the main
# Helium browser process, so that would take every other browser window with it.
close_pwa() {
    local win i
    for i in 1 2 3 4 5; do   # a close request is sometimes ignored: retry
        [ -z "$(kdotool search --class "$PWA_CLASS" 2>/dev/null)" ] && return 0
        for win in $(kdotool search --class "$PWA_CLASS" 2>/dev/null); do
            kdotool windowclose "$win" 2>/dev/null
        done
        sleep 2
    done
    [ -z "$(kdotool search --class "$PWA_CLASS" 2>/dev/null)" ]
}

# --- connect to the phone ---------------------------------------------------
adb devices | awk -v h="$HOST:" 'index($1, h) == 1 && $2 != "device" {print $1}' \
    | xargs -r -n1 adb disconnect >/dev/null 2>&1

serial=$(connected_serial)
if [ -z "$serial" ]; then
    timeout 5 adb connect "$HOST:$FIXED_PORT" >/dev/null 2>&1
    serial=$(connected_serial)
fi
if [ -z "$serial" ]; then
    find_and_connect && serial=$(connected_serial)
fi
if [ -z "$serial" ]; then
    say "❌ Couldn't connect to $HOST. WhatsApp left unchanged."
    exit 1
fi

# --- decide the action ------------------------------------------------------
get_state() {   # prints allow | deny
    adb -s "$serial" shell cmd connectivity get-package-networking-enabled "$PKG" 2>/dev/null \
        | tr -d '\r' | sed -n 's/^.*:\(allow\|deny\)$/\1/p'
}

action="$1"
if [ -z "$action" ]; then
    case "$(get_state)" in
        allow) action=freeze ;;
        deny)  action=unfreeze ;;
        *) say "❌ Couldn't read WhatsApp's network state from the phone."; exit 1 ;;
    esac
fi

case "$action" in
    freeze)
        close_pwa || pwa_warn=" (WhatsApp window would NOT close!)"
        # The deny bit does nothing while the OEM_DENY_3 chain is disabled
        # (it is off by default and may reset on reboot), so always enable it.
        adb -s "$serial" shell cmd connectivity set-chain3-enabled true >/dev/null 2>&1
        adb -s "$serial" shell cmd connectivity set-package-networking-enabled false "$PKG" >/dev/null 2>&1
        want=deny; msg="🧊 WhatsApp frozen (PWA closed, phone network cut)$pwa_warn" ;;
    unfreeze)
        adb -s "$serial" shell cmd connectivity set-package-networking-enabled true "$PKG" >/dev/null 2>&1
        want=allow; msg="🔥 WhatsApp unfrozen" ;;
    *)
        echo "Usage: $0 [freeze|unfreeze]" >&2; exit 2 ;;
esac

if [ "$(get_state)" = "$want" ]; then
    say "$msg"
else
    say "❌ Phone didn't switch to '$want'."
    exit 1
fi
