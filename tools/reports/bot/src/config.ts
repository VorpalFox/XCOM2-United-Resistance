import "dotenv/config"

export type BotConfig = {
  token: string
  channelId: string
  allowedUserIds: string[]
  pingUserIds: string[]
  reportsDir: string
  reportsScript: string
  pollSeconds: number
}

/** Reads the bot's settings from the environment (.env). Exits with 78 (pm2 gives up) when one is missing. */
export function LoadConfig(): BotConfig {
  const token = process.env.DISCORD_TOKEN ?? ""
  const channelId = process.env.DISCORD_CHANNEL_ID ?? ""
  if (token === "" || channelId === "") {
    console.error("DISCORD_TOKEN and DISCORD_CHANNEL_ID are required (.env)")
    process.exit(78)
  }
  return {
    token,
    channelId,
    allowedUserIds: SplitIds(process.env.DISCORD_ALLOWED_USER_IDS),
    pingUserIds: SplitIds(process.env.DISCORD_PING_USER_IDS || process.env.DISCORD_ALLOWED_USER_IDS),
    reportsDir: process.env.UR_REPORTS_DIR || "/home/fx/ur-reports",
    reportsScript: process.env.UR_REPORTS_SCRIPT || "/home/fx/Projects/ur-reports/ur_reports.py",
    pollSeconds: Number(process.env.POLL_SECONDS) || 60,
  }
}

function SplitIds(value: string | undefined): string[] {
  return (value ?? "").split(",").map(id => id.trim()).filter(id => id !== "")
}
