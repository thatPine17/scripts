# oc-prune

OpenCode plugin that adds `/prune`: old tool outputs are dropped from what the model receives,
without summarising anything. The stored chat does not change.

## Running it

| Command | Effect |
|---|---|
| `/prune` | prune tool outputs older than your last 3 messages |
| `/prune N` | keep the last N messages' outputs instead (`0` prunes all) |

Install: `ln -s ~/scripts/oc-prune.d/plugin ~/.config/opencode/plugins/oc-prune`, and add an
`external_directory` allow rule for `~/.local/share/oc-prune/**` in `opencode.json`.

## How it works

- Saves each output to `~/.local/share/oc-prune/<session>/<call>.txt` (images and PDFs as their
  own files), mode 0600 in 0700 folders.
- Sends a placeholder instead: size, first line and path. The model reads the file if it needs it.
- Leaves alone: your messages, replies, tool inputs, `skill`, `question` and `subagent` results,
  and text outputs under 1000 characters.
- A fork inherits its parent's pruning.
- Undo: remove the plugin link. There is no per-chat undo command.

## Structure

```
plugin/index.ts   the command and the request hooks
```

## Known drawbacks

- With `claude-agent`, the first request after a prune resends the history as one tagged
  transcript and rewrites the prompt cache. Earlier thinking is dropped.
- That rebuilt form costs slightly more per kept character (about 1k tokens on a 34k test chat),
  so pruning only a little can leave the total unchanged or higher.
- The confirmation note is delivered with your next message.
- Saved outputs contain whatever was printed, secrets included. Nothing deletes them.
- Attachments you add to a message are not pruned.
- Tested on Haiku chats: 33.5k to 18.5k tokens after pruning a 31k-character read.
