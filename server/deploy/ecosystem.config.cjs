module.exports = {
  apps: [{ name: "elsewhere", script: "server.mjs", cwd: "/var/www/elsewhere", node_args: "--env-file=.env", max_memory_restart: "200M" }],
};
