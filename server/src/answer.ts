import { createHash, timingSafeEqual } from "node:crypto";
import type { PerDay, PerMinute } from "./limits.ts";
import { type Scene, toPlace } from "./scene.ts";

export interface Ask { method: string; path: string; phone: string; token: string; body: string }
export interface Answer { status: number; json: unknown }
export interface Parts {
  /** What the app sends to show it is the app. */
  token: string;
  /** Null when the AI declines the description. */
  design: (wish: string) => Promise<Scene | null>;
  perMinute: PerMinute;
  perDay: PerDay;
}

const fail = (status: number, error: string): Answer => ({ status, json: { error } });

const hash = (text: string) => createHash("sha256").update(text).digest();
const same = (a: string, b: string) => timingSafeEqual(hash(a), hash(b));

function wishIn(body: string): string {
  try {
    const { wish } = JSON.parse(body);
    return typeof wish === "string" ? wish.trim() : "";
  } catch {
    return "";
  }
}

export async function answer(ask: Ask, { token, design, perMinute, perDay }: Parts): Promise<Answer> {
  if (ask.path !== "/place") return fail(404, "not found");
  if (ask.method !== "POST") return fail(405, "use POST");
  if (!token || !same(ask.token, token)) return fail(401, "only for the app");
  const wish = wishIn(ask.body);
  if (wish.length < 2 || wish.length > 300) return fail(400, "describe the place in 2 to 300 characters");
  if (!perMinute.take(ask.phone)) return fail(429, "too fast");
  try {
    if (!perDay.take()) return fail(503, "done for today");
    const scene = await design(wish);
    if (!scene) return fail(422, "declined");
    return { status: 200, json: { place: toPlace(scene), missing: scene.missing } };
  } catch (error) {
    // The description stays out of the logs.
    console.error("no place:", error instanceof Error ? `${error.name} ${error.message.slice(0, 160)}` : "unknown");
    return fail(502, "no place this time");
  }
}
