import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { describe, expect, it } from "vitest"
import { FindFolder, FormatReport, ListPending, ParseIssueUrl, ReadReport } from "../src/reports.js"

function MakeStore(): string {
  const dir = mkdtempSync(join(tmpdir(), "ur-reports-"))
  const report = join(dir, "pending", "2026-12-10T19-43-02-196Z-8ceedb31")
  mkdirSync(report, { recursive: true })
  writeFileSync(join(report, "summary.json"), JSON.stringify({
    title: "Soldier stuck", description: "The soldier does not move\nafter the reload", version: "2.2", build: "e8eea3e",
    role: "client", slot: "1", where: "mission Plot_X", screen: "UITacticalHUD", players: "Host: ready", ping: "45 ms", mode: "Steam",
    after_crash: "no", picture: "1920x1021", time: "2026-12-10 20:43:02",
  }))
  writeFileSync(join(report, "picture.png"), "png")
  writeFileSync(join(report, "log.txt"), "line\n")
  mkdirSync(join(dir, "approved", "old-one"), { recursive: true })
  return dir
}

describe("reports", () => {
  it("lists the pending reports and finds where a report is", () => {
    const dir = MakeStore()
    expect(ListPending(dir)).toEqual(["2026-12-10T19-43-02-196Z-8ceedb31"])
    expect(FindFolder(dir, "old-one")).toBe("approved")
    expect(FindFolder(dir, "missing")).toBeUndefined()
  })

  it("reads a report and formats it for Discord", () => {
    const dir = MakeStore()
    const report = ReadReport(dir, "2026-12-10T19-43-02-196Z-8ceedb31")
    expect(report.picturePath).toContain("picture.png")
    expect(report.hasHistory).toBe(false)
    const text = FormatReport(report)
    expect(text.startsWith("**Soldier stuck**\n> The soldier does not move\n> after the reload\n")).toBe(true)
    expect(text).toContain("**Picture**: 1920x1021")
    expect(text).toContain("**Ping**: 45 ms")
    expect(text.length).toBeLessThanOrEqual(1850)
  })

  it("keeps a long description under Discord's limit", () => {
    const dir = MakeStore()
    const report = { ...ReadReport(dir, "2026-12-10T19-43-02-196Z-8ceedb31"), description: "x".repeat(5000) }
    expect(FormatReport(report).length).toBeLessThanOrEqual(1850)
  })

  it("reads the issue URL printed by gh", () => {
    expect(ParseIssueUrl("Creating issue in VorpalFox/XCOM2-United-Resistance\n\nhttps://github.com/VorpalFox/XCOM2-United-Resistance/issues/89\n2026 -> approved"))
      .toBe("https://github.com/VorpalFox/XCOM2-United-Resistance/issues/89")
    expect(ParseIssueUrl("error")).toBeUndefined()
  })
})
