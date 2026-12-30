import assert from "node:assert/strict";
import { test } from "node:test";
import catalog from "../../Elsewhere/Resources/catalog.json" with { type: "json" };
import { contrast } from "../src/colour.ts";
import { type Scene, system, toPlace } from "../src/scene.ts";

const scene: Scene = {
  name: "Harbour fog", line: "Boats knocking somewhere out in the grey.",
  sounds: [
    { id: "rowboat", deg: 20, r: 0.3, often: 0.5, wander: false },
    { id: "gulls", deg: -70, r: 0.7, often: 0.3, wander: true },
  ],
  wild: 0.2, shape: "city",
  sky: { top: "#5b6a72", middle: "#8c9a9f", horizon: "#c9cfcd" },
  ridges: { far: "#7d8a8e", middle: "#56646a", near: "#2b363b" },
  ground: { far: "#38464c", near: "#12191c" },
  accent: "#ffe2b0", moon: null, stars: 0, snow: false, missing: null,
};

test("a sound answer passes through unchanged", () => {
  const place = toPlace(scene);
  assert.equal(place.name, "Harbour fog");
  assert.deepEqual(place.mix[0], { id: "rowboat", deg: 20, r: 0.3, often: 0.5, wander: false });
  assert.equal(place.ridges[2], "#2b363b");
  assert.equal(place.accent, "#ffe2b0");
});

test("numbers out of range are pulled back, repeats and extras dropped", () => {
  const many = ["fire", "fire", "owl", "stream", "breeze", "frogs", "gulls", "clock", "vinyl"];
  const place = toPlace({
    ...scene, wild: 7, stars: -2,
    sounds: many.map((id, i) => ({ id, deg: 200 + i * 360, r: i % 2 ? 9 : -3, often: 4, wander: false })),
    moon: { x: 5, y: 0, size: 3, color: "#FFFFFF" },
  });
  assert.deepEqual(place.mix.map((s) => s.id), ["fire", "owl", "stream", "breeze", "frogs", "gulls"]);
  for (const s of place.mix) assert.ok(s.deg === -160 && s.r >= 0.1 && s.r <= 0.95 && s.often === 1);
  assert.deepEqual([place.wild, place.stars], [1, 0]);
  assert.deepEqual(place.moon, { x: 0.9, y: 0.12, size: 0.1, color: "#ffffff" });
});

test("unusable answers are refused", () => {
  assert.throws(() => toPlace({ ...scene, sounds: [] }));
  assert.throws(() => toPlace({ ...scene, accent: "peach" }));
});

test("text stays readable on any palette", () => {
  const shades = ["#000000", "#ffffff", "#808080", "#ff0000", "#ffff00", "#00ffff", "#3355ff", "#f1e8bb"];
  for (const top of shades) for (const middle of shades) for (const other of shades) {
    const place = toPlace({
      ...scene, accent: other, sky: { top, middle, horizon: other },
      ridges: { far: other, middle: other, near: other }, ground: { far: other, near: other },
    });
    assert.ok(contrast("#ffffff", place.ridges[2]) >= 7, `panel ${other}`);
    assert.ok(contrast("#ffffff", place.ground[1]) >= 7, `ground ${other}`);
    assert.ok(contrast("#000000", place.accent) >= 11, `accent ${other}`);
    if (top === middle) assert.ok(contrast(place.ink, top) >= 3, `title on ${top}`);
  }
});

test("the places made by hand already meet the same rules", () => {
  for (const p of catalog.places) {
    assert.ok(contrast("#ffffff", p.ridges[2]) >= 7, p.id);
    assert.ok(contrast("#000000", p.accent) >= 11, p.id);
  }
});

test("the instructions name every sound", () => {
  for (const s of catalog.sounds) assert.ok(system.includes(`${s.id}: ${s.name}`), s.id);
});
