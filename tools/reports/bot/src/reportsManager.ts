import { execFile } from "node:child_process"
import { promisify } from "node:util"
import {
  ActionRowBuilder, AttachmentBuilder, ButtonBuilder, ButtonInteraction, ButtonStyle, Client, Message, MessageFlags, TextChannel,
} from "discord.js"
import type { BotConfig } from "./config.js"
import { PostedStore } from "./postedStore.js"
import { FindFolder, FormatReport, ListPending, ParseIssueUrl, ReadReport } from "./reports.js"

const run = promisify(execFile)

//#region Constants
const BUTTON_PREFIX = "ur"
const SCRIPT_TIMEOUT_MS = 120_000
//#endregion

/**
 * Posts each new report of ~/ur-reports/pending (fetched by `ur_reports.py fetch`) in the channel, with Publish and
 * Reject buttons. Publish runs `ur_reports.py approve` (the public GitHub issue, with the picture), Reject runs
 * `ur_reports.py reject`. A report decided elsewhere (over SSH) gets its message updated too.
 */
export class ReportsManager {
  private channel: TextChannel | undefined
  private polling = false
  private readonly busy = new Set<string>()

  constructor(private readonly client: Client, private readonly config: BotConfig, private readonly store: PostedStore) {}

  async Start() {
    const channel = await this.client.channels.fetch(this.config.channelId)
    if (!(channel instanceof TextChannel))
      throw new Error(`channel ${this.config.channelId} is not a text channel the bot can see`)
    this.channel = channel
    console.log(`Watching ${this.config.reportsDir}/pending, posting in #${channel.name}, every ${this.config.pollSeconds} s`)
    await this.Poll()
    setInterval(() => void this.Poll(), this.config.pollSeconds * 1000)
  }

  //#region Polling
  private async Poll() {
    if (this.polling || this.channel === undefined)
      return
    this.polling = true
    try {
      for (const id of ListPending(this.config.reportsDir)) {
        if (this.store.Get(id) === undefined)
          await this.Post(this.channel, id)
      }
      await this.SyncDecidedElsewhere()
    } catch (error) {
      console.error("Poll failed:", error)
    } finally {
      this.polling = false
    }
  }

  private async Post(channel: TextChannel, id: string) {
    const report = ReadReport(this.config.reportsDir, id)
    const files: AttachmentBuilder[] = []
    if (report.picturePath !== undefined)
      files.push(new AttachmentBuilder(report.picturePath, { name: "picture.png" }))
    if (report.logPath !== undefined)
      files.push(new AttachmentBuilder(report.logPath, { name: `log-${id}.txt` }))
    const pings = this.config.pingUserIds.map(userId => `<@${userId}>`).join(" ")
    const message = await channel.send({
      content: (pings !== "" ? pings + " " : "") + FormatReport(report),
      files,
      components: [Buttons(id, false)],
      allowedMentions: { users: this.config.pingUserIds },
    })
    this.store.Set(id, message.id)
    console.log(`Posted report ${id}`)
  }

  /** Reports approved or rejected over SSH: their message says so, without buttons. */
  private async SyncDecidedElsewhere() {
    for (const id of this.store.Ids()) {
      if (this.busy.has(id))
        continue
      const folder = FindFolder(this.config.reportsDir, id)
      if (folder === "pending")
        continue
      const message = await this.FetchMessage(id)
      if (message !== undefined)
        await message.edit({ content: message.content + `\n${Outcome(folder)}`, components: [] })
      this.store.Remove(id)
    }
  }
  //#endregion

  //#region Buttons
  async OnButton(interaction: ButtonInteraction) {
    const [prefix, action, id] = interaction.customId.split(":")
    if (prefix !== BUTTON_PREFIX || id === undefined)
      return
    if (this.config.allowedUserIds.length > 0 && !this.config.allowedUserIds.includes(interaction.user.id)) {
      await interaction.reply({ content: "Not allowed.", flags: MessageFlags.Ephemeral })
      return
    }
    if (this.busy.has(id) || FindFolder(this.config.reportsDir, id) !== "pending") {
      await interaction.reply({ content: "Already decided.", flags: MessageFlags.Ephemeral })
      return
    }
    this.busy.add(id)
    await interaction.update({ components: [Buttons(id, true)] })
    try {
      const { stdout } = await run("python3", [this.config.reportsScript, action === "approve" ? "approve" : "reject", id],
        { timeout: SCRIPT_TIMEOUT_MS })
      const issueUrl = action === "approve" ? ParseIssueUrl(stdout) : undefined
      const outcome = action === "approve"
        ? `✅ Published by ${interaction.user}${issueUrl !== undefined ? `: ${issueUrl}` : ""}`
        : `❌ Rejected by ${interaction.user}`
      await interaction.message.edit({ content: interaction.message.content + `\n${outcome}`, components: [] })
      this.store.Remove(id)
      console.log(`Report ${id}: ${action} (${issueUrl ?? "no issue"})`)
    } catch (error) {
      const details = error instanceof Error ? error.message : String(error)
      console.error(`Report ${id}: ${action} failed`, details)
      await interaction.message.edit({ components: [Buttons(id, false)] })
      await interaction.followUp({ content: `Failed: ${details.slice(0, 1800)}`, flags: MessageFlags.Ephemeral })
    } finally {
      this.busy.delete(id)
    }
  }
  //#endregion

  private async FetchMessage(id: string): Promise<Message | undefined> {
    const messageId = this.store.Get(id)
    if (messageId === undefined || this.channel === undefined)
      return undefined
    try {
      return await this.channel.messages.fetch(messageId)
    } catch {
      return undefined // (deleted by hand)
    }
  }
}

function Buttons(id: string, disabled: boolean): ActionRowBuilder<ButtonBuilder> {
  return new ActionRowBuilder<ButtonBuilder>().addComponents(
    new ButtonBuilder().setCustomId(`${BUTTON_PREFIX}:approve:${id}`).setLabel("Publish").setEmoji("✅")
      .setStyle(ButtonStyle.Success).setDisabled(disabled),
    new ButtonBuilder().setCustomId(`${BUTTON_PREFIX}:reject:${id}`).setLabel("Reject").setEmoji("❌")
      .setStyle(ButtonStyle.Danger).setDisabled(disabled),
  )
}

function Outcome(folder: string | undefined): string {
  if (folder === "approved")
    return "✅ Published (over SSH)"
  if (folder === "rejected")
    return "❌ Rejected (over SSH)"
  return "⚠️ The report is gone from the Pi"
}
