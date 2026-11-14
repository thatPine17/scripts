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
| `focus.py` (`bin/focus`) | Focus mode. `focus start 90m` blocks distracting sites and kills distracting apps until the timer ends; `focus stop` ends it immediately. See [Focus mode](#focus-mode). |

## Background daemons

| Script | Description |
|---|---|
| `second_cursor.py` | Dual-mouse daemon — two independent mice, virtual cursor overlay, gaming toggle. |
| `cursor_overlay.py` | Qt overlay rendering the second cursor. |
| `vs-backup.py` | Vintage Story auto-backup daemon (compressed, periodic, retention). |
| `review_sessions.sh` | Query the local OpenCode DB and resume active project sessions. |

## Focus mode

`focus.py` + `focus.service` + `bin/focus` (the `focus` command).

```
focus start 90m   # 90m, 2h, 1h30m, or bare minutes (max 12h)
focus status
focus stop        # ends the session immediately
focus install     # once: copies focus.service to /etc/systemd/system and enables it
```

`start`, `stop` and `install` re-run themselves through `sudo`.

**How it works.** A root systemd service (`focus.service`, runs
`focus.py daemon`) owns the session state in `/var/lib/focus/state.json`.
Closing the terminal that ran `focus start` does not end a session. Once a
second, while a session is active, the daemon:

- keeps a `# BEGIN focus` / `# END focus` block in `/etc/hosts` that points the
  blocked sites at `0.0.0.0` / `::` (the rest of the file is never touched; the
  write is atomic and the SELinux label is restored);
- sends SIGTERM to blocked processes, then SIGKILL after 3 s if they survive;
- when the timer ends (or on `focus stop`) removes the block and clears state.

**Blocklist** (edit `SITES`, `APP_NAMES`, `APP_SUBSTRINGS` at the top of `focus.py`):

- Sites: Discord, TETR.IO, Steam store/community. `/etc/hosts` has no wildcards,
  so every subdomain must be listed explicitly.
- Apps: Steam, `steamwebhelper`, WebCord, TETR.IO desktop, r2modman, and any
  process that is a Steam game (has `SteamAppId`/`SteamGameId` in its
  environment, or runs from a `steamapps/` path, which also covers Proton/wine).

**Known limitations**

- You are root on this machine, so `sudo systemctl stop focus` bypasses it.
  `focus stop` is the sanctioned early exit; nothing else is meant to end a session.
- Killing a game can lose unsaved progress (3 s SIGTERM grace only).
- If Steam or r2modman is already open, `focus start` closes it within a second.
- Browsers with DNS-over-HTTPS can ignore `/etc/hosts`; already-open tabs may
  keep working until reloaded.
- If the daemon is stopped mid-session the hosts block stays until the daemon
  starts again and sees the session has expired.
- Matching is by process name and Steam markers, so a renamed binary or a web
  version of an app is only caught by the hosts block.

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
