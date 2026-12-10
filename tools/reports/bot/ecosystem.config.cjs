module.exports = {
  apps: [
    {
      name: "ur-reports-bot",
      script: "dist/index.js",
      cwd: __dirname,
      restart_delay: 5000,
      stop_exit_codes: [78],
      time: true,
    },
  ],
}
