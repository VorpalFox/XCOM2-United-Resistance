# ur-reports-bot

Discord bot for the United Resistance bug reports, on the maintainer's Raspberry Pi (next to `../ur_reports.py`).

`ur_reports.py fetch` (cron, every 10 minutes) gets the reports from the Cloudflare Worker into
`~/ur-reports/pending/<id>/`. This bot posts each new one in a private channel (description, session, picture of the
game, log) with two buttons:

- **✅ Publish**: runs `ur_reports.py approve <id>`, which creates the public GitHub issue (with the picture), and adds
  the issue's link to the message.
- **❌ Reject**: runs `ur_reports.py reject <id>`, no issue.

A report decided over SSH (`ur_reports.py approve|reject`) gets its message updated at the next poll.
`state/posted.json` keeps the posted reports, so a restart posts nothing twice.

## Setup

1. Discord Developer Portal: an application with a bot (no privileged intent needed), invited with the `bot` scope and
   the View Channel, Send Messages, Attach Files, Read Message History permissions on a private channel.
2. `cp .env.example .env`, fill `DISCORD_TOKEN` and `DISCORD_CHANNEL_ID` (`chmod 600 .env`).
3. `npm ci && npm run build && pm2 start ecosystem.config.cjs && pm2 save`.

Updates: copy this folder to the Pi (`~/Projects/ur-reports-bot`), then `npm ci && npm run build && pm2 restart
ur-reports-bot`.

`gh` must be recent enough for `gh issue create --attach` (the picture), from GitHub's own apt repository.

## Development

`npm run build`, `npm test` (vitest).
