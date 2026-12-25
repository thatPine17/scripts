// /prune [N]: replace tool outputs older than the last N user turns (default 3) with a pointer to
// a saved copy, in what is sent to the model only. The stored chat is untouched. See ../README.md.
import { mkdir, writeFile } from "node:fs/promises"
import { homedir } from "node:os"
import { join } from "node:path"

const DIR = join(homedir(), ".local", "share", "oc-prune")
const KEEP_TURNS = 3
const MIN_CHARS = 1000 // smaller text outputs cost about as much as their placeholder
const PROTECTED = new Set(["skill", "question", "subagent"])
const EXT: Record<string, string> = { "image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp", "application/pdf": "pdf" }

const safe = (s: string) => s.replace(/[^A-Za-z0-9_-]/g, "_")
const key = (sessionID: string) => `pruned/${sessionID}`

async function save(path: string, data: string | Buffer) {
  await writeFile(path, data, { mode: 0o600 })
}

// Saves one call's output and returns the text that stands in for it.
async function stash(dir: string, part: any) {
  const content: any[] = part.state?.content ?? []
  const text = content.filter((c) => c.type === "text").map((c) => c.text).join("\n")
  const files = content.filter((c) => c.type === "file")
  if (!files.length && text.length < MIN_CHARS) return

  const lines: string[] = []
  if (text) {
    const path = join(dir, `${safe(part.id)}.txt`)
    await save(path, text)
    const first = text.trim().split("\n")[0].slice(0, 120)
    lines.push(`Text (${text.length} characters, starts "${first}"): ${path}`)
  }
  for (const [i, file] of files.entries()) {
    const data = /^data:[^,]*;base64,(.*)$/s.exec(file.uri ?? "")?.[1]
    let where = file.uri
    if (data) {
      where = join(dir, `${safe(part.id)}-${i + 1}.${EXT[file.mime] ?? "bin"}`)
      await save(where, Buffer.from(data, "base64"))
    }
    lines.push(`File (${file.mime}): ${where}`)
  }
  return {
    text: `[Output pruned to save context. Read the saved copy if you need it; don't quote exact values from memory.\n${lines.join("\n")}]`,
    chars: text.length,
    files: files.length,
  }
}

export default {
  id: "oc-prune",
  async setup(ctx: any) {
    const load = async (sessionID: string): Promise<Record<string, string>> => ((await ctx.storage.get(key(sessionID))) as any) ?? {}

    async function prune(sessionID: string, keep: number) {
      const messages: any[] = await ctx.session.context({ sessionID })
      const users = messages.flatMap((m, i) => (m.type === "user" ? [i] : []))
      const cut = keep === 0 ? messages.length : (users[users.length - keep] ?? 0)
      const record = await load(sessionID)
      const dir = join(DIR, safe(sessionID))
      await mkdir(dir, { recursive: true, mode: 0o700 })

      let outputs = 0, files = 0, chars = 0
      for (const message of messages.slice(0, cut)) {
        if (message.type !== "assistant") continue
        for (const part of message.content) {
          if (part.type !== "tool" || PROTECTED.has(part.name) || record[part.id]) continue
          if (part.state?.status !== "completed" && part.state?.status !== "error") continue
          const result = await stash(dir, part)
          if (!result) continue
          record[part.id] = result.text
          outputs++
          chars += result.chars
          files += result.files
        }
      }
      if (outputs) await ctx.storage.set(key(sessionID), record)
      return outputs
        ? `Pruned ${outputs} tool outputs (${Math.round(chars / 1000)}k characters of text, ${files} files), keeping the last ${keep} turns. Takes effect on the next request.`
        : `Nothing to prune older than the last ${keep} turns.`
    }

    await ctx.command.transform((editor: any) => {
      editor.add({
        name: "prune",
        description: `Drop old tool outputs from context (keeps the last ${KEEP_TURNS} turns, or /prune N)`,
        execute: async ({ sessionID, prompt }: any) => {
          const arg = String(prompt?.text ?? "").trim()
          const report = /^\d*$/.test(arg)
            ? await prune(sessionID, arg === "" ? KEEP_TURNS : Number(arg))
            : `/prune takes a number of turns to keep, not "${arg}". Nothing was pruned.`
          // resume: false shows the note without starting a model turn.
          await ctx.session.synthetic({ sessionID, text: report, description: report, resume: false })
        },
      })
    })

    const apply = async (event: any) => {
      const record = await load(event.sessionID)
      if (!Object.keys(record).length) return
      event.messages = event.messages.map((message: any) => {
        if (!message.content.some((p: any) => p.type === "tool-result" && record[p.id])) return message
        const content = message.content.map((p: any) =>
          p.type === "tool-result" && record[p.id]
            ? { ...p, result: { type: p.result.type === "error" ? "error" : "text", value: record[p.id] } }
            : p,
        )
        return Object.assign(Object.create(Object.getPrototypeOf(message)), message, { content })
      })
    }
    for (const kind of ["context", "compaction", "generate"]) await ctx.session.hook(kind, apply)

    // A fork copies the history, so it keeps what was pruned in its parent.
    await ctx.session.hook("fork", async ({ sessionID }: any) => {
      const parent = (await ctx.session.get({ sessionID }))?.fork?.sessionID
      if (!parent) return
      const record = await load(parent)
      if (Object.keys(record).length) await ctx.storage.set(key(sessionID), record)
    })
  },
}
