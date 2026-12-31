import { z } from "zod";
import catalog from "../../Elsewhere/Resources/catalog.json" with { type: "json" };
import { darkEnough, inkFor, lightEnough } from "./colour.ts";

const ids = catalog.sounds.map((s) => s.id) as [string, ...string[]];
const colour = (what = "Hex colour, like #1c3334") => z.string().describe(what);

/** What the AI fills in, in this order: the words come after the sounds they describe. `toPlace` enforces the ranges. */
export const Scene = z.object({
  sounds: z.array(
    z.object({
      id: z.enum(ids),
      deg: z.number().describe("Direction, -180 to 180: 0 is ahead, 90 right, -90 left, 180 behind"),
      r: z.number().describe("Distance, 0 (beside you, loud) to 1 (the horizon, faint)"),
      often: z.number().describe("Events only: how often it is heard, 0 (rarely) to 1 (often). 0.5 for beds"),
      wander: z.boolean().describe("Whether it slowly moves around the listener"),
    }),
  ),
  missing: z
    .string()
    .nullable()
    .describe("If they asked for a sound that isn't in the library, one short sentence saying what is missing and what stands in for it. Otherwise null"),
  name: z.string().describe("Two or three words, at most 18 characters"),
  line: z.string().describe("One quiet sentence that puts the listener there, at most 48 characters. Any sound it mentions is one chosen above"),
  wild: z.number().describe("Weather: 0 (still) to 1 (stormy gusts)"),
  shape: z.enum(["pines", "hills", "dunes", "city", "peaks", "reef", "shelves", "village"]).describe("The skyline"),
  sky: z.object({ top: colour(), middle: colour(), horizon: colour() }),
  ridges: z.object({ far: colour(), middle: colour(), near: colour() }),
  ground: z.object({ far: colour(), near: colour() }),
  accent: colour("Hex colour of lights and buttons: pale and warm, or pale and cool"),
  moon: z
    .object({
      x: z.number().describe("0 (left) to 1 (right)"),
      y: z.number().describe("0.12 to 0.25"),
      size: z.number().describe("0.04 to 0.1"),
      color: colour(),
    })
    .nullable()
    .describe("A moon or a low sun, or null"),
  stars: z.number().describe("0 (none) to 1 (a full sky)"),
  snow: z.boolean(),
});
export type Scene = z.infer<typeof Scene>;

const clamp = (n: number, low: number, high: number) => Math.min(high, Math.max(low, Number.isFinite(n) ? n : low));
const round = (n: number) => Math.round(n * 100) / 100;
const wrap = (deg: number) => ((((Number.isFinite(deg) ? Math.round(deg) : 0) + 180) % 360) + 360) % 360 - 180;
const hex = (value: string) => {
  const clean = value.trim().toLowerCase();
  if (!/^#[0-9a-f]{6}$/.test(clean)) throw new Error(`not a colour: ${value.slice(0, 20)}`);
  return clean;
};
const cut = (text: string, most: number) => {
  const clean = text.replace(/\s+/g, " ").trim();
  return clean.length <= most ? clean : clean.slice(0, most - 1).trimEnd() + "…";
};

/** Turns the AI's answer into a `Place` as the app stores it, with everything in range and readable. */
export function toPlace(scene: Scene) {
  const seen = new Set<string>();
  const mix = scene.sounds
    .filter((s) => !seen.has(s.id) && seen.add(s.id))
    .slice(0, 6)
    .map((s) => ({
      id: s.id,
      deg: wrap(s.deg),
      r: round(clamp(s.r, 0.1, 0.95)),
      often: round(clamp(s.often, 0, 1)),
      wander: s.wander,
    }));
  if (mix.length === 0) throw new Error("a place without sounds");
  const sky = [scene.sky.top, scene.sky.middle, scene.sky.horizon].map(hex);
  const near = darkEnough(hex(scene.ridges.near));
  return {
    id: crypto.randomUUID(),
    name: cut(scene.name, 24) || "Somewhere",
    line: cut(scene.line, 70),
    mix,
    sky,
    ridges: [hex(scene.ridges.far), hex(scene.ridges.middle), near],
    ground: [hex(scene.ground.far), darkEnough(hex(scene.ground.near))],
    accent: lightEnough(hex(scene.accent)),
    ink: inkFor(sky, near),
    shape: scene.shape,
    wild: round(clamp(scene.wild, 0, 1)),
    moon: scene.moon && {
      x: round(clamp(scene.moon.x, 0.1, 0.9)),
      y: round(clamp(scene.moon.y, 0.12, 0.25)),
      size: round(clamp(scene.moon.size, 0.04, 0.1)),
      color: hex(scene.moon.color),
    },
    stars: round(clamp(scene.stars, 0, 1)),
    snow: scene.snow,
  };
}

const sounds = catalog.sounds.map((s) => `${s.id}: ${s.name} (${s.group}, ${s.kind})`).join("\n");
const examples = catalog.places.filter((p) => p.mix.length > 0).map((p) => JSON.stringify(p)).join("\n");

export const system = `You design places for Elsewhere, an app that surrounds a listener with ambient sound. A place is a handful of sounds set around them, under a simple painted landscape. People use it to sleep, work or be somewhere else for a while.

You get a description of where someone wants to be. Design that place using only the sounds in the library.

What makes a place good:
- Three to five sounds. One or two beds carry it, one of them close. The others give it depth further out, in different directions.
- Every sound belongs to the same moment. Leave a sound out rather than add one that breaks the picture.
- If they ask for something the library lacks, use the nearest thing that still feels true, and say so in "missing". Don't mention it when nothing they asked for is missing.
- The line may only mention sounds you put in the place, never one that is missing.
- If they name a sound they don't want, leave it out.
- The palette follows the time of day and weather they describe. The sky runs from top to horizon; the ridges get darker as they get nearer; the ground ends almost black.
- For sleep, keep it calm: low wild, no sudden sounds close by.
- Write the name, line and missing in the language they wrote in. Plain words, no exclamation marks.
- If the description is vague, a mood or a single word, choose one specific place that fits it.

The library. Beds play continuously; events are heard now and then:
${sounds}

Places made by hand, for tone and palette. Make something new rather than returning one of these. In these, sky is [top, middle, horizon], ridges [far, middle, near], ground [far, near]:
${examples}`;
