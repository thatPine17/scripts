#!/bin/bash

source "$HOME/scripts/.secrets"

echo "Waking up ZeroTier routing..."
ping -c 3 10.130.95.123> /dev/null
echo "Asking phone to start SSH..."
RESPONSE=$(curl -s "$MACRODROID_TOGGLE_SSH")
echo "MacroDroid says: $RESPONSE"
echo "Waiting 5 seconds for the daemon to start..."
sleep 5

echo "Connecting..."
ssh -p 8022 phone

echo "SSH session closed. Asking phone to stop SSH..."
RESPONSE=$(curl -s "$MACRODROID_TOGGLE_SSH")
echo "MacroDroid says: $RESPONSE"
echo "Done."
