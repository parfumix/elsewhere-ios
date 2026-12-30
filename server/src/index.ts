import { createServer, type IncomingMessage } from "node:http";
import { answer, type Parts } from "./answer.ts";
import { design, type Settings } from "./designer.ts";
import { PerDay, PerMinute } from "./limits.ts";

const number = (name: string, usual: number) => Number(process.env[name] || usual);

const settings: Settings = {
  key: process.env.DEEPSEEK_API_KEY ?? "",
  model: process.env.DEEPSEEK_MODEL || "deepseek-flash",
  thinking: process.env.DEEPSEEK_THINKING === "enabled" ? "enabled" : "disabled",
  url: process.env.DEEPSEEK_URL || undefined,
};

const token = process.env.APP_TOKEN ?? "";
if (!token || !settings.key) throw new Error("APP_TOKEN and DEEPSEEK_API_KEY must both be set");

const parts: Parts = {
  token,
  design: (wish) => design(wish, settings),
  perMinute: new PerMinute(number("PLACES_PER_MINUTE", 4)),
  // What caps the bill.
  perDay: new PerDay(number("PLACES_PER_DAY", 200), process.env.TALLY_FILE || "tally.json"),
};

async function read(request: IncomingMessage): Promise<string> {
  let body = "";
  for await (const chunk of request.setEncoding("utf8")) {
    body += chunk;
    if (body.length > 4000) return "";
  }
  return body;
}

const server = createServer(async (request, response) => {
  const { status, json } = await answer(
    {
      method: request.method ?? "",
      path: (request.url ?? "").split("?")[0],
      // Set by nginx. Only nginx can reach this port.
      phone: String(request.headers["x-real-ip"] ?? "local"),
      token: (request.headers.authorization ?? "").replace(/^Bearer /, ""),
      body: await read(request).catch(() => ""),
    },
    parts,
  );
  response.writeHead(status, { "content-type": "application/json" }).end(JSON.stringify(json));
});

const port = number("PORT", 3310);
server.listen(port, "127.0.0.1", () => console.log(`Elsewhere is listening on ${port}`));
for (const signal of ["SIGINT", "SIGTERM"] as const) process.on(signal, () => server.close(() => process.exit(0)));
