import { existsSync, readdirSync, readFileSync, statSync } from "node:fs"
import { join } from "node:path"

//#region Constants
export const PICTURE_MAX_BYTES = 10 * 1024 * 1024 // (Discord's upload limit without boost)
const DESCRIPTION_MAX_CHARS = 1200
const TITLE_MAX_CHARS = 100
const MESSAGE_MAX_CHARS = 1850 // (Discord: 2000, room left for the outcome line)
//#endregion

export type ReportFolder = "pending" | "approved" | "rejected"

export type ReportDto = {
  id: string
  summary: Partial<Record<string, string>>
  description: string
  picturePath: string | undefined
  logPath: string | undefined
  hasHistory: boolean
}

/** The reports waiting for a decision (ur_reports.py fetch puts them in pending/), oldest first. */
export function ListPending(reportsDir: string): string[] {
  const pending = join(reportsDir, "pending")
  if (!existsSync(pending))
    return []
  return readdirSync(pending).filter(name => statSync(join(pending, name)).isDirectory()).sort()
}

/** Where a report is now, or undefined if it is gone. */
export function FindFolder(reportsDir: string, id: string): ReportFolder | undefined {
  const folders: ReportFolder[] = ["pending", "approved", "rejected"]
  return folders.find(folder => existsSync(join(reportsDir, folder, id)))
}

export function ReadReport(reportsDir: string, id: string): ReportDto {
  const folder = join(reportsDir, "pending", id)
  const summaryPath = join(folder, "summary.json")
  const picturePath = join(folder, "picture.png")
  const logPath = join(folder, "log.txt")
  let summary: Partial<Record<string, string>> = {}
  if (existsSync(summaryPath)) {
    try {
      summary = JSON.parse(readFileSync(summaryPath, "utf-8"))
    } catch {
      summary = {}
    }
  }
  return {
    id,
    summary,
    description: summary.description ?? "",
    picturePath: existsSync(picturePath) && statSync(picturePath).size <= PICTURE_MAX_BYTES ? picturePath : undefined,
    logPath: existsSync(logPath) ? logPath : undefined,
    hasHistory: existsSync(join(folder, "history.urh")),
  }
}

/** The report as Discord message text (title line, description, the session's main facts). */
export function FormatReport(report: ReportDto): string {
  const s = report.summary
  const title = s.title || report.description.split("\n")[0] || "(no description)"
  const description = report.description.length > DESCRIPTION_MAX_CHARS
    ? report.description.slice(0, DESCRIPTION_MAX_CHARS) + "…"
    : report.description
  const facts = [
    ["Version", `${s.version ?? "?"} (build ${s.build ?? "?"})`],
    ["Role", `${s.role ?? "?"}, slot ${s.slot ?? "?"}`],
    ["Where", `${s.where ?? "?"} (${s.screen ?? "?"})`],
    ["Players", s.players || "?"],
    ["Ping", s.ping ?? "?"],
    ["Connection", s.mode ?? "?"],
    ["After a crash", s.after_crash ?? "no"],
    ["Game history", report.hasHistory ? "yes" : "no"],
    ["Picture", s.picture ?? "no"],
    ["Time", s.time ?? "?"],
  ]
  return Truncate([
    `**${Truncate(title, TITLE_MAX_CHARS)}**`,
    description !== "" ? description.split("\n").map(line => "> " + line).join("\n") : "_(no description)_",
    "",
    ...facts.map(([key, value]) => `**${key}**: ${value}`),
    `-# Report \`${report.id}\``,
  ].join("\n"), MESSAGE_MAX_CHARS)
}

/** The issue URL that `gh issue create` prints, or undefined. */
export function ParseIssueUrl(output: string): string | undefined {
  return output.match(/https:\/\/github\.com\/[^\s/]+\/[^\s/]+\/issues\/\d+/)?.[0]
}

function Truncate(text: string, max: number): string {
  return text.length > max ? text.slice(0, max - 1) + "…" : text
}
