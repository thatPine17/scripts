#!/bin/bash

# Read the current focus policy
CURRENT_POLICY=$(kreadconfig6 --file kwinrc --group Windows --key FocusPolicy)

# Toggle the policy and send a notification
if [ "$CURRENT_POLICY" = "FocusFollowsMouse" ]; then
    kwriteconfig6 --file kwinrc --group Windows --key FocusPolicy "ClickToFocus"
    notify-send "Window Focus" "Mode: Click to Focus"
else
    kwriteconfig6 --file kwinrc --group Windows --key FocusPolicy "FocusFollowsMouse"
    notify-send "Window Focus" "Mode: Focus Follows Mouse"
fi

# Tell KWin (the window manager) to reload its configuration
qdbus org.kde.KWin /KWin reconfigure
