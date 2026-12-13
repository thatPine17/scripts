#!/usr/bin/env bash
# Links the oc-archive units and the idle plugin into place. Does not enable the timer.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p ~/.config/systemd/user ~/.config/opencode/plugins
ln -sfn "$here/oc-archive.service" ~/.config/systemd/user/oc-archive.service
ln -sfn "$here/oc-archive.timer" ~/.config/systemd/user/oc-archive.timer
ln -sfn "$here/plugin" ~/.config/opencode/plugins/oc-archive
systemctl --user daemon-reload
echo "linked units and plugin. Run 'oc-archive run' once, then:"
echo "  systemctl --user enable --now oc-archive.timer"
