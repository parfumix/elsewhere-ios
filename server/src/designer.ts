import { z } from "zod";
import { Scene, system } from "./scene.ts";

export interface Settings { key: string; model: string; thinking: "disabled" | "enabled"; url?: string }

interface Reply {
  choices?: { finish_reason: string; message: { content: string | null } }[];
  usage?: Record<string, unknown>;
}

const instructions = `${system}

Answer with one json object and nothing else. It must have every field in this schema:
${JSON.stringify(z.toJSONSchema(Scene))}`;

/** Something wrong with DeepSeek or our account, rather than with one answer. */
export class Unavailable extends Error {}

/** One question to DeepSeek. Null when its filter declines the description. */
export async function ask(wish: string, { key, model, thinking, url = "https://api.deepseek.com" }: Settings) {
  const response = await fetch(`${url}/chat/completions`, {
    method: "POST",
    headers: { "content-type": "application/json", authorization: `Bearer ${key}` },
    signal: AbortSignal.timeout(40_000),
    body: JSON.stringify({
      model,
      thinking: { type: thinking },
      ...(thinking === "enabled" && { reasoning_effort: "low" }),
      response_format: { type: "json_object" },
      max_tokens: 6000,
      messages: [
        { role: "system", content: instructions },
        { role: "user", content: `Where I want to be:\n${wish}` },
      ],
    }),
  });
  if (!response.ok) throw new Unavailable(`deepseek answered ${response.status}`);
  const reply = (await response.json()) as Reply;
  const choice = reply.choices?.[0];
  if (choice?.finish_reason === "content_filter") return { scene: null, usage: reply.usage };
  if (choice?.finish_reason !== "stop") throw new Error(`stopped early: ${choice?.finish_reason}`);
  return { scene: Scene.parse(JSON.parse(choice.message.content ?? "")), usage: reply.usage };
}

/** The format isn't guaranteed, so an unusable answer gets a second try. */
export async function design(wish: string, settings: Settings): Promise<Scene | null> {
  try {
    return (await ask(wish, settings)).scene;
  } catch (error) {
    if (error instanceof Unavailable) throw error;
    return (await ask(wish, settings)).scene;
  }
}
