import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs"
import { dirname } from "node:path"

/** The reports already posted: report id -> Discord message id (state/posted.json), so a restart posts nothing twice. */
export class PostedStore {
  private posted: Partial<Record<string, string>> = {}

  constructor(private readonly path: string) {
    if (existsSync(path))
      this.posted = JSON.parse(readFileSync(path, "utf-8"))
  }

  Get(reportId: string): string | undefined {
    return this.posted[reportId]
  }

  Ids(): string[] {
    return Object.keys(this.posted)
  }

  Set(reportId: string, messageId: string) {
    this.posted[reportId] = messageId
    this.Save()
  }

  Remove(reportId: string) {
    delete this.posted[reportId]
    this.Save()
  }

  private Save() {
    mkdirSync(dirname(this.path), { recursive: true })
    writeFileSync(this.path, JSON.stringify(this.posted, null, 2))
  }
}
