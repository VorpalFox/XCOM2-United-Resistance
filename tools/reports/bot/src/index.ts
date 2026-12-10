import { join } from "node:path"
import { Client, Events, GatewayIntentBits } from "discord.js"
import { LoadConfig } from "./config.js"
import { PostedStore } from "./postedStore.js"
import { ReportsManager } from "./reportsManager.js"

const config = LoadConfig()
const client = new Client({ intents: [GatewayIntentBits.Guilds] })
const manager = new ReportsManager(client, config, new PostedStore(join(process.cwd(), "state", "posted.json")))

client.once(Events.ClientReady, ready => {
  console.log(`Logged in as ${ready.user.tag}`)
  manager.Start().catch(error => {
    console.error("Start failed:", error)
    process.exit(78)
  })
})

client.on(Events.InteractionCreate, interaction => {
  if (interaction.isButton())
    manager.OnButton(interaction).catch(error => console.error("Button failed:", error))
})

client.login(config.token)
