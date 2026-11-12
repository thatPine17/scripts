# scripts

A collection of personal Linux scripts (KDE Plasma + Wayland). Run
`./list_scripts` for an interactive menu, or see the table below.

> Note: `ssh_phone.sh` sources a gitignored `~/.secrets` file for its MacroDroid
> webhook. Create that file locally (see `.secrets.example`-style values) before
> using it.

## Command-line utilities

| Script | Description |
|---|---|
| `list_scripts` | Interactive menu listing all scripts and what they do. |
| `commands.sh` | Menu of handy shell command snippets (copy to clipboard). |
| `transcribe_videos` | Generate `.srt` subtitles via `faster_whisper` (AI). |
| `video-compress.sh` | Batch H.265 video compression with resize/audio options. |
| `migrate.sh` | Migrate Minecraft mods/saves/configs between Prism Launcher instances. |
| `grub_switcher.sh` | Switch between installed GRUB themes. |
| `grub-fake-os` | Populate the GRUB menu with fictional OS entries that all boot Fedora. |
| `toggle_focus.sh` | Toggle KWin focus policy (ClickToFocus ↔ FocusFollowsMouse). |
| `ssh_phone.sh` | Wake phone, toggle SSH via MacroDroid webhook, then connect. |
| `moonlight.sh` | Wake the old laptop via WoL and launch Moonlight streaming. |
| `auto-scrcpy.sh` | Auto-launch `scrcpy` when an Android device connects via USB. |
| `scrcpy-wifi.sh` | Mirror the phone with `scrcpy` over Wi-Fi/Tailscale (no USB). Finds the Wireless debugging port by scanning host `phone`. Needs Wireless debugging on and paired once; if the phone is off Tailscale/Wi-Fi it just fails with a hint. Default bitrate 8M (`BITRATE=24M scrcpy-wifi.sh` to override). |
| `todo-open` | Open the to-do list. |

## Background daemons

| Script | Description |
|---|---|
| `second_cursor.py` | Dual-mouse daemon — two independent mice, virtual cursor overlay, gaming toggle. |
| `cursor_overlay.py` | Qt overlay rendering the second cursor. |
| `vs-backup.py` | Vintage Story auto-backup daemon (compressed, periodic, retention). |
| `review_sessions.sh` | Query the local OpenCode DB and resume active project sessions. |

## Todo (TUI)

| Path | Description |
|---|---|
| `todo/todo` | Launcher for the TUI. |
| `todo/todo.py` | Fast terminal to-do list app (plain-text, sync-friendly data). |

## `bin/` wrappers

| Script | Description |
|---|---|
| `hexecute-dispatch` | Route Hexecute action IDs to command/flatpak/key/script/app execution. |
| `sendkey` | `ydotool` key sender used by `hexecute-dispatch`. |
| `localsend` | Flatpak launcher for LocalSend. |
| `slack` | Flatpak launcher for Slack (fixes Wayland env). |
