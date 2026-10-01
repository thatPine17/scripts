#!/bin/bash

# Infinite loop to monitor device connect/disconnect
while true; do
    echo "⏳ Waiting for Android USB device..."
    adb wait-for-usb-device

    echo "✅ Phone connected! Launching scrcpy..."
    scrcpy -d -b 24M --turn-screen-off --stay-awake --keyboard=uhid

    echo "📴 Waiting for phone to disconnect..."
    adb wait-for-usb-disconnect

    echo "🔁 Phone disconnected. Restarting loop."
done
