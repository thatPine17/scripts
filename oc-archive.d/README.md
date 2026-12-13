# oc-archive

Archives OpenCode sessions so they can be deleted from the TUI without losing the transcripts.

## What it does
`oc-archive run` (user timer `oc-archive.timer`, every 30 min) finds new or changed sessions in
the OpenCode DB (all projects, subagent sessions included, and old pre-v2 sessions that
`opencode session export` cannot read), and writes, under `~/.local/share/oc-archive/` (mode 0700):

- `sessions/<project>/<date>_<id8>.md` readable transcript (no reasoning, tool output truncated)
- `sessions/<project>/<date>_<id8>.json.gz` full raw export
- `INDEX.md` one line per session (date, status tag, title, project, first prompt, file)
- `state.json` change-detection fingerprints and the last run

An OpenCode plugin (`plugin/`, linked as `~/.config/opencode/plugins/oc-archive`) also runs
`oc-archive one <id>` 20 s after each run of a session ends (`session.execution.succeeded/failed/interrupted`; the
`session.idle` event is never emitted in v2), so each reply is captured. Nothing in the
archive is ever deleted, and it is kept on victus only (borg backs it up as part of `/home/Yehia`).

## Commands
`oc-archive run | one <id> | index | status`

## Reading the archive
Start with `INDEX.md`, then read the Markdown files with `rg`/`read`. The `.json.gz` files hold
everything, including reasoning and full tool output.

## Install
`./install.sh` links the units and the plugin and reloads systemd; it does not enable the timer.
After one manual `oc-archive run`: `systemctl --user enable --now oc-archive.timer`.
Plugin changes apply after `opencode reload`.

## Known limits
- Raw transcripts include everything printed in tool output, secrets included. `--sanitize`
  redacts all message text, so it is not used. Keep the archive out of git and shared folders;
  revoke any secret that ever shows up in a chat.
- Change detection uses `(time_updated, title)`; `chat-tag` edits the title, so tag changes are picked up.
- A session deleted before its next idle event or timer run is missed from that point on
  (what was archived earlier stays).
- `opencode session export` needs the OpenCode background service; v2 sessions fail without it.
- No alert on failure: check `oc-archive status` or `systemctl --user status oc-archive`.
