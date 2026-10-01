#!/bin/bash

# 1. Wake up the old laptop via its Ethernet MAC address
wol -i 192.168.50.255 9c:5a:44:30:d6:c4

# 2. Wait for the SSH daemon on 'moon' to become responsive
echo "Waiting for moon to boot up..."
until ssh -o ConnectTimeout=2 moon 'true' 2>/dev/null; do
    printf "."
    sleep 2
done
echo " Moon is awake! Launching Moonlight..."

# 3. Fire up the Moonlight stream onto the laptop's display
ssh moon 'export XDG_RUNTIME_DIR=/run/user/$(id -u) && export DISPLAY=:0 && export XAUTHORITY=$(ls /run/user/$(id -u)/xauth_* 2>/dev/null | head -n 1) && export QT_QPA_PLATFORM=xcb && /home/moon/Downloads/Moonlight-6.1.0-x86_64.AppImage stream 192.168.50.1 "Desktop" --display-mode borderless' >/dev/null 2>&1 &
