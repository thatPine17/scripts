#!/usr/bin/env bash

commands=(
    "aria2c -s16 -x16 -c"
    "kquitapp6 spectacle || killall spectacle ; spectacle --dbus &"
    "systemctl --user restart plasma-plasmashell.service"
    "systemctl --user restart pipewire wireplumber"
    "sudo chronyc makestep"
)

echo "═══════════════════════════════════════════════"
echo "  COMMAND SNIPPETS (copy to clipboard)"
echo "═══════════════════════════════════════════════"

for i in "${!commands[@]}"; do
    printf "  %d. %s\n" $((i+1)) "${commands[$i]}"
done

echo "  0. Exit"
echo ""

read -p "Enter number: " n

if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -gt 0 ] && [ "$n" -le "${#commands[@]}" ]; then
    idx=$((n-1))
    printf "%s" "${commands[$idx]}" | wl-copy
    echo "Copied to clipboard: ${commands[$idx]}"
else
    echo "Exiting."
fi
