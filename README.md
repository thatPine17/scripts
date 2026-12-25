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
| `transcribe_videos` | Generate `.srt` subtitles via `faster_whisper` (AI) from video or audio files. `transcribe_videos [FILE...] [--out-dir DIR] [--model small] [--device cuda] [--lang xx]`; with no files it processes every media file in the current directory. Skips files that already have an `.srt`. |
| `ytmedia` | Text and images from a YouTube video for AI agents. See [ytmedia](#ytmedia). |
| `rule-lookup` | D&D rules lookup at the table: house rulings, then 2024 rules, then 2014, from the local 5etools data. See [rule-lookup](#rule-lookup). |
| `anki-cards` | Shim for the anki-cards flashcard pipeline (DB, review UI, Anki sync). Code and docs in `~/repos/services/victus/anki-cards`. |
| `bin/5etools-save` | Homebrew save sidecar for the 5etools site on moon (Python, `127.0.0.1:13004`). It runs on moon as `5etools-save.service`, not on victus: copy it to `moon:~/apps/5etools/5etools-save` after changes and restart the unit. Details in SYSTEM.md, "5etools". |
| `5etools-homebrew-mirror.user.js` | Tampermonkey userscript: posts the 5etools editor's homebrew to `https://5etools.moon.thatpine.dev/save-brew` on every save. Paste it into Tampermonkey by hand after changes. |
| `apk-adstub` | Patches an Android app's APK so rewarded ads reward instantly with no video and interstitials/banners are disabled, then installs a re-signed clone beside the original: `apk-adstub scan\|patch\|profiles <package\|apk>`. Code and docs in `~/repos/system/infra/apk-adstub`. |
| `adib-sync` | Shim for the finance app's ADIB online banking sync: `adib-sync sync` (you log in with the phone 2FA; it reads the covered card and account transaction tables and sends them to finance), `remind`, `record`. Code and docs in `~/repos/services/moon/finance` (`tools/adib_sync`). |
| `hc` | Manage healthchecks.io checks: status, add, pause, delete, ping history, and `apply` from a file. See [hc](#hc). |
| `save-secret` | Save one secret into a file (here or on moon) from a KDE password popup, so the value never touches an agent, the command line or shell history. See [save-secret](#save-secret). |
| `chat-tag` | Set the `[RESOLVED]` / `[PENDING]` status tag on an OpenCode chat title: `chat-tag resolved`, `pending` or `clear` (`--session ID` for another chat). Defaults to the current chat (`$OPENCODE_SESSION_ID`). Edits the title column in `~/.local/share/opencode/opencode.db` directly and keeps the rest of the title. Agents run it as their last step. |
| `oc-archive` | Archive OpenCode sessions as Markdown + gzipped JSON in `~/.local/share/oc-archive/`: `oc-archive run\|one <id>\|index\|status`. Runs from a user timer (every 30 min) and an OpenCode plugin (20 s after a run ends). Units, plugin, installer and docs in `oc-archive.d/`. |
| `oc-prune.d/` | OpenCode plugin adding `/prune [N]`: drops old tool outputs from a chat's context and saves them to `~/.local/share/oc-prune/`. Docs in `oc-prune.d/README.md`. |
| `video-compress.sh` | Batch H.265 video compression with resize/audio options. |
| `migrate.sh` | Migrate Minecraft mods/saves/configs between Prism Launcher instances. |
| `grub_switcher.sh` | Switch between installed GRUB themes. |
| `grub-fake-os` | Populate the GRUB menu with fictional OS entries that all boot Fedora. |
| `toggle_focus.sh` | Toggle KWin focus policy (ClickToFocus ↔ FocusFollowsMouse). |
| `ssh_phone.sh` | Wake phone, toggle SSH via MacroDroid webhook, then connect. |
| `moonlight.sh` | Wake the old laptop via WoL and launch Moonlight streaming. |
| `auto-scrcpy.sh` | Auto-launch `scrcpy` when an Android device connects via USB. |
| `scrcpy-wifi.sh` | Mirror the phone with `scrcpy` over Wi-Fi/Tailscale (no USB). Tries the fixed port `phone:5555` first (set up at phone boot by `phone/adb-5555.sh`, see [Phone adb on port 5555](#phone-adb-on-port-5555)); if that fails it falls back to scanning `phone` for the random Wireless debugging port. Default bitrate 8M (`BITRATE=24M scrcpy-wifi.sh` to override). |
| `freeze-whatsapp.sh` | Toggle "frozen" WhatsApp: closes the WhatsApp Web PWA window on the PC (never kills the Helium process, it is the main browser) and enables the phone firewall chain and runs `cmd connectivity set-package-networking-enabled false com.whatsapp` on the phone over wireless adb (same connection logic as `scrcpy-wifi.sh`). Running it again reads the phone's state and flips it back to `true`. Optional `freeze`/`unfreeze` argument forces a direction. Meant for a KDE Connect Run Command; sends a desktop notification. |
| `voxtype-record.sh` | Crash-safe voice-to-text bound to Alt+D. Records to `/tmp`, transcribes with `voxtype transcribe`, pastes, deletes the audio only on success. See [Voice-to-text](#voice-to-text-voxtype-recordsh). |
| `review_sessions.sh` | Interactive fzf browser for OpenCode 2.x sessions. See [Session reviewer](#session-reviewer-review_sessionssh). |
| `focus.py` (`bin/focus`) | Focus mode. `focus start 90m` blocks distracting sites and kills distracting apps until the timer ends; `focus stop` ends it immediately. See [Focus mode](#focus-mode). |

## Background daemons

| Script | Description |
|---|---|
| `second_cursor.py` | Dual-mouse daemon — two independent mice, virtual cursor overlay, gaming toggle. |
| `cursor_overlay.py` | Qt overlay rendering the second cursor. |
| `vs-backup.py` | Vintage Story auto-backup daemon (compressed, periodic, retention). |

## Session reviewer (review_sessions.sh)

Browse, tidy and reopen OpenCode sessions from one searchable fzf list. Run
`review_sessions.sh`, or `review_sessions.sh --stale` to start with only empty
sessions and sessions whose directory no longer exists.

| Key | Action |
|---|---|
| type | filter the list |
| `Tab` | mark several sessions (delete and archive apply to all marked) |
| `Enter` | open in a new kitty window (`kitty --class opencode`); the list stays open |
| `Ctrl-r` | rename (edit the title in the search box, `Enter` saves, `Esc` cancels) |
| `Ctrl-v` | move to another directory (must exist; `Enter` saves, `Esc` cancels) |
| `Ctrl-d` | delete, after a `y/N` confirmation in the footer |
| `Ctrl-a` | archive, after a `y/N` confirmation (reversible) |
| `Ctrl-s` | sort by recent or by directory |
| `Ctrl-f` | show only empty sessions and sessions with a missing directory |
| `Esc` / `Ctrl-c` | quit |

The right pane shows the session's details and its first user message.
Dim rows are empty sessions; `[dir missing]` marks sessions whose directory is gone.

How it works and things to know:

- Needs `opencode` (2.x), `jq` and `fzf`. Everything goes through `opencode api`
  (`session.list`, `session.update`, `session.move`, `session.remove`); the
  SQLite database is never read or written directly.
- Lists root sessions only (no sub-agent sessions), up to 2000, and warns if it
  hits that limit. Archived sessions are hidden and there is no key to
  unarchive them. Restore one with
  `opencode api session.update --param sessionID=<id> -d '{"archived":false}'`.
- Rename, move and archive bump a session's "last updated" time, so it jumps to
  the top of the "recent" sort.
- No tab-completion when typing a directory for a move. In a confirmation, any
  key other than `y` cancels.
- Scratch state lives in `/tmp/opencode/review-XXXXXX` and is removed on exit.
- Opening a session `cd`s into its directory and sets
  `WAYLAND_DISPLAY=wayland-0`, like the `opk` alias in `~/.config/bash/aliases`.

## Phone adb on port 5555

Wireless debugging picks a new random port every time it is toggled, and the
port can't be found reliably by scanning over Tailscale (the scan drops the
reply). So the phone switches adbd to the fixed port 5555 itself after every boot,
and `scrcpy-wifi.sh` just connects to `phone:5555`.

How it works:

1. MacroDroid boot macro: turn on Wireless debugging, then run the
   Termux:Tasker action `adb-5555.sh`, then start Shizuku (in that order, because
   `adb tcpip` restarts adbd).
2. `phone/adb-5555.sh` (copy to `~/.termux/tasker/` on the phone, `chmod +x`)
   scans loopback for the Wireless debugging port, connects to the phone's own
   adbd with Termux's adb, runs `adb tcpip 5555`, and exits. Log:
   `~/adb-5555.log` on the phone.

One-time phone setup: Termux:Tasker (same source as Termux), `pkg install
android-tools nmap`, `allow-external-apps=true` in `~/.termux/termux.properties`,
and pair Termux's adb once (`adb pair localhost:<pairport> <code>` from the
"Pair device with pairing code" dialog). Deploy script updates with:
`ssh phone 'cat > ~/.termux/tasker/adb-5555.sh' < ~/scripts/phone/adb-5555.sh`
(`scp` doesn't work, Termux has no sftp server).

Known issues and drawbacks:

- Port 5555 stays open on every network the phone joins until the next reboot.
  Any computer already authorised has full control, and anyone can trigger an
  "Allow USB debugging?" prompt: never accept one you didn't start.
- Wireless debugging only starts on Wi-Fi, so after a reboot the phone needs Wi-Fi
  once before 5555 appears. Until then `scrcpy-wifi.sh` falls back to the (slow,
  unreliable) port scan.
- Termux's adb has no mDNS support, so the script finds the port by scanning
  loopback and tries each open port (the pairing service is also open while the
  pairing dialog is showing).
- If `adb` in Termux fails with a protobuf "cannot locate symbol" error, the
  Termux packages are partially upgraded: run `pkg update && pkg upgrade`.
- The Termux package upgrade restarts/kills `sshd`; restart it from MacroDroid
  (`ssh_phone.sh` toggle).
- Whether Shizuku survives the adbd restart is only guaranteed by the macro order
  above; if it breaks, add a "restart Shizuku" step after the Termux action.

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

## save-secret

```
save-secret FILE VAR [--host moon] [--label TEXT] [--timeout S]   # writes VAR=value into FILE
save-secret FILE --raw [...]                                      # FILE holds only the value
save-secret FILE VAR --gen [--bytes N]                            # random hex token, no prompt
... | save-secret FILE VAR --stdin                                # value from stdin
```

- Value source: `--gen`, else `--stdin`, else a `kdialog` password popup (plus a `notify-send`), else a silent
  terminal prompt when there is no desktop session. The value is never in argv, env or shell history.
- Writes `0600` (new parent directories `0700`) through a temp file, replaces only the `VAR=` line, keeps the
  other lines, follows a symlinked FILE. Values are written raw (no quotes) for systemd/docker env files.
- `--host HOST` writes over ssh (value on stdin); the popup still opens here. On a remote host `~/` is that
  host's home: quote it (`'~/secrets/x/.env'`) or pass `$HOME/...`, which is rewritten to `~/...`.
- Prints only `saved|added|replaced VAR (N chars) -> host:file`. Exit 1 = cancelled or empty, 124 = popup timed out.
- Agents run it themselves; it blocks until you answer the popup, so run it with a long timeout.

Known limitations:
- Paths are limited to `A-Za-z0-9_./~@%+=:,-`, and values must be a single line.
- It does not know which variables a service expects; the caller names the file and variable.
- No clipboard clearing after you paste.

## hc

| Command | What it does |
|---|---|
| `hc list` | Every check with status, period, grace and last ping. |
| `hc add NAME --every 5m [--grace 1h] [--channels a,b]` | Create a check (default: all integrations). |
| `hc pause NAME` / `hc resume NAME` / `hc rm NAME` | `rm` asks first (`--yes` skips). |
| `hc log NAME` | Recent pings. |
| `hc url NAME` | Print the ping URL. It is a secret. |
| `hc channels` | Notification integrations. |
| `hc apply [--dry-run]` | Create or update checks from `~/.config/hc/checks.toml`. |
| `hc export` | Print the existing checks in that format. |

The key is `HC_API_KEY` in `~/.config/hc/env` (mode 600), a **read-write** key from the project
settings. `checks.toml` is tracked in the private dotfiles repo; never add `env` to it.

```toml
[[check]]
name = "moon-alive"
slug = "moon-alive"
every = "5m"          # or: schedule = "30 4 * * *" and tz = "Asia/Dubai"
grace = "15m"
channels = ["name"]   # optional; omitted = all integrations for a new check
```

Known limitations:
- Integrations (email, ntfy, ...) can only be added on the website. `channels` needs them to be named.
- `apply` matches checks by name and never deletes, so renaming an entry creates a second check.
- Fields left out of an entry are not touched.
- Free accounts are limited to 20 checks. One key covers one project.

## `bin/` wrappers

| Script | Description |
|---|---|
| `hexecute-dispatch` | Route Hexecute action IDs to command/flatpak/key/script/app execution. |
| `sendkey` | `ydotool` key sender used by `hexecute-dispatch`. |
| `localsend` | Flatpak launcher for LocalSend. |
| `slack` | Flatpak launcher for Slack (fixes Wayland env). |

## Voice-to-text (voxtype-record.sh)

Replacement for `voxtype record toggle` on **Alt+D** (KDE shortcut tied to
`~/.local/share/applications/net.local.voxtype.desktop`, which now launches
`voxtype-record.sh toggle`).

Why it exists: the voxtype daemon holds a recording only in RAM, so if it
crashed mid-transcription the whole recording was lost. This script writes
audio to disk first.

Flow: Alt+D starts `pw-record` (16 kHz mono WAV) into
`/tmp/voxtype-recordings/rec-<timestamp>.wav`. Alt+D again (or the 5 minute
limit, `MAX_SECS` in the script) stops it, runs `voxtype -q transcribe`, copies
the text to the clipboard and pastes with Ctrl+V via `ydotool`. If
transcription exited 0 and produced text, the WAV moves to
`/tmp/voxtype-recordings/done/` and is deleted after 24 hours (`KEEP_HOURS`),
in case the transcript was garbage. Otherwise the WAV stays in
`/tmp/voxtype-recordings/` and a notification names the file.

Commands: `voxtype-record.sh [toggle|start|stop|retry|status]`. `retry`
re-transcribes any leftover recordings; `status` lists them.
To redo a bad transcript from the last 24 hours, run
`voxtype transcribe /tmp/voxtype-recordings/done/<file>.wav`.

Files in `/tmp/voxtype-recordings/`: `last-transcript.txt` (most recent text),
`failures.log` (why a recording was kept).

Known limitations:
- `/tmp` is a tmpfs: leftover and `done/` recordings are lost on reboot. Run
  `retry` first.
- Whisper can return plausible-looking garbage (for example on silence or
  noise). The script cannot detect this: any non-empty text counts as success,
  so check the pasted text and use `done/` to redo it. Pruning of `done/` only
  happens when a later recording succeeds.
- The clipboard is synced to the phone if KDE Connect clipboard sharing is on.
- Paste uses Ctrl+V; terminals that need Ctrl+Shift+V will not paste (the text
  is still on the clipboard and in `last-transcript.txt`).
- The transcript is left on the clipboard, replacing whatever was there.
- Transcription starts only after you stop (the script does not stream), and
  `voxtype transcribe` reloads the model each time (a few seconds of overhead).
- The voxtype daemon is no longer used for Alt+D. The tray icon
  (`~/.local/bin/voxtype-tray`, not in git) reads
  `$XDG_RUNTIME_DIR/voxtype/state`, so the script writes
  `recording` / `transcribing` / `idle` to that same file. The tray's
  left-click and "Toggle Recording" menu entry were changed to call this script
  instead of `voxtype record toggle`. If the daemon is also used to record, the
  two will overwrite each other's state.
- Speed: `voxtype transcribe` must run on the NVIDIA GPU (Vulkan). If
  `VOXTYPE_VULKAN_DEVICE=nvidia` is set in the environment together with
  `gpu_device = 1` in `~/.config/voxtype/config.toml`, it silently falls back
  to the CPU and is roughly 6x slower (about real-time). The systemd service
  `voxtype.service` currently sets that variable; this script runs in the
  desktop session, where it is unset.

## ytmedia

Agents cannot watch video, so `ytmedia` turns a YouTube URL (or 11-character id) into files
on disk and prints only a short summary. Used by the `youtube-media` skill.

| Command | What it does |
|---|---|
| `ytmedia info URL` | Title, duration, chapters, subtitle availability, and which path `transcript` will take. |
| `ytmedia transcript URL [--lang xx] [--whisper] [--model small] [--device cuda] [--yes-long] [--force]` | Writes a timestamped transcript. Uses manual subtitles, else auto-captions, else downloads audio and runs `transcribe_videos`. |
| `ytmedia frames URL --at TIME [--count N] [--every S] [--height 480] [--sheet]` | JPEG frames at timestamps (only those moments are fetched). `--sheet` tiles them into one contact sheet. Max 24 frames. |
| `ytmedia download URL --out DIR [--height 720] [--lang xx] [--whisper] [--yes-long] [--no-transcript] [--clean]` | Saves the mp4 and a cleaned `.transcript.txt` into `DIR` (outside `/tmp`). Fetches only one subtitle language. |
| `ytmedia clean URL\|ID` | Deletes the working directory. |

Set `YTDLP_BIN=/path/to/yt-dlp` to use a different yt-dlp, e.g. the nightly build.

Working files are in `/tmp/opencode/youtube-<videoId>/` (deterministic): `transcript.txt`
(`[HH:MM:SS] paragraph`, one per ~30 s, `## Chapter` headings), `chapters/NN-title.txt`,
`frames/*.jpg`, `raw.srt`, `info.json`. Results are cached; `--force` regenerates.

Known limits:
- Auto-captions are error-prone on names and jargon; whisper `small` is better but imperfect.
  The transcript header says which source was used.
- Rolling auto-captions are deduplicated, which can also drop a genuinely repeated short phrase
  within a few lines.
- Whisper on videos over 60 minutes is refused unless `--yes-long` is given (it is slow).
- Silent or music-only videos give a "no speech found" error.
- Age-gated, private or members-only videos fail in yt-dlp. Playlists are ignored (one video per call).
- Depends on `yt-dlp` and `ffmpeg`; yt-dlp needs updating when YouTube changes. When every
  video fails with "This video is not available" and the output mentions a challenge solver,
  the system yt-dlp is too old for YouTube's current player: use the nightly build via
  `YTDLP_BIN` (download `yt_dlp_linux` from github.com/yt-dlp/yt-dlp-nightly-builds).
  `ytmedia` prints this hint itself.

## rule-lookup

Looks up a D&D rule for the `rules-judge` skill in the D&D vault (`~/dnd/dnd/.opencode/skills/rules-judge/`).
One command searches, in order: house rulings (`~/dnd/dnd/Rulings/*.md`), the local 5etools data
(`~/dnd/5e-Tools/data`: rules, actions, conditions, skills, senses, spells, feats, items, then the
PHB/DMG book text if nothing matches by name), and 5etools homebrew. Python standard library only.

| Command | What it does |
|---|---|
| `rule-lookup QUERY` | House rulings, then the 2024 entry. A note says whether the 2014 version differs. |
| `rule-lookup -e both QUERY` | Print the 2014 and 2024 versions. |
| `rule-lookup -n 5 QUERY` | Print up to 5 results in full (default 3); the rest are listed by name. |
| `rule-lookup --text "phrase" ` | Force a full-text search of rules and books. |
| `rule-lookup --rulings-only QUERY` / `--no-rulings` | Only search house rulings / skip them. |

Environment: `FIVETOOLS_DIR` (default `~/dnd/5e-Tools`), `RULINGS_DIR` (default `~/dnd/dnd/Rulings`).

Known limits:
- 2024 sources are a fixed list in the script (`SOURCES_2024`: XPHB, XDMG, XMM, XSAC, EFA, FRHoF and
  other 2024 books). Add new 2024 books there.
- The data is 5etools JSON, so some 2024 rules are missing or live only in book prose (for example,
  there is no 2024 "Falling" entry; the lookup shows the 2014 one and says so).
- Name matching is plain substring/token matching. A rule filed under a different name needs a
  second keyword or `--text`.
