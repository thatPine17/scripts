#!/bin/bash

# Define the theme directory
THEME_DIR="/boot/grub2/themes"

# Check if the directory exists
if [ ! -d "$THEME_DIR" ]; then
    echo "Error: $THEME_DIR does not exist."
    exit 1
fi

# List directories in themes folder
options=($(ls "$THEME_DIR"))

echo "Select a GRUB theme:"
select opt in "${options[@]}"; do
    if [ -n "$opt" ]; then
        # Define the path to the chosen theme
        THEME_PATH="$THEME_DIR/$opt/theme.txt"
        
        # Check if theme.txt exists
        if [ -f "$THEME_PATH" ]; then
            echo "Switching to $opt..."
            
            # Update the grub config file
            # This looks for GRUB_THEME and replaces/adds it
            if grep -q "GRUB_THEME" /etc/default/grub; then
                sudo sed -i "s|GRUB_THEME=.*|GRUB_THEME=\"$THEME_PATH\"|" /etc/default/grub
            else
                echo "GRUB_THEME=\"$THEME_PATH\"" | sudo tee -a /etc/default/grub
            fi
            
            # Update grub config
            echo "Updating GRUB configuration..."
            sudo grub2-mkconfig -o /boot/grub2/grub.cfg

            # Toggle double menu
            if [[ "$opt" == "minegrub-world-selection" ]]; then
                sudo grub2-editenv - set config_file=mainmenu.cfg
                echo "Double menu enabled: Main Menu → World Selection"
            else
                sudo grub2-editenv - unset config_file 2>/dev/null
            fi

            echo "Successfully switched to $opt. Reboot to see changes!"
            break
        else
            echo "Error: $opt/theme.txt not found!"
        fi
    else
        echo "Invalid selection."
    fi
done
