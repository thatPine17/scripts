// Archives an OpenCode session each time a run ends (after a reply), 20 s after the last such
// event so rapid back-and-forth runs it once. (`session.idle` is never emitted in v2; the
// `session.execution.*` events are.) Delete the symlink
// ~/.config/opencode/plugins/oc-archive to turn it off; the 30-minute timer still catches up.
import { spawn } from "node:child_process"
import { homedir } from "node:os"

const EVENTS = ["session.execution.succeeded", "session.execution.failed", "session.execution.interrupted"]
const DEBOUNCE_MS = 20_000
const SCRIPT = `${homedir()}/scripts/oc-archive`

export default {
  id: "oc-archive",
  setup(ctx: any) {
    const timers = new Map<string, ReturnType<typeof setTimeout>>()
    const controller = new AbortController()

    void (async () => {
      for await (const event of ctx.event.subscribe({ types: EVENTS, signal: controller.signal })) {
        const id: string | undefined = event?.data?.sessionID
        if (!id) continue
        clearTimeout(timers.get(id))
        timers.set(
          id,
          setTimeout(() => {
            timers.delete(id)
            spawn(SCRIPT, ["one", id], { detached: true, stdio: "ignore" }).unref()
          }, DEBOUNCE_MS),
        )
      }
    })().catch(() => {})

    return () => {
      controller.abort()
      for (const t of timers.values()) clearTimeout(t)
    }
  },
}
