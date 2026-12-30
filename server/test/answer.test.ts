import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { answer, type Parts } from "../src/answer.ts";
import { PerDay, PerMinute } from "../src/limits.ts";

const file = () => join(mkdtempSync(join(tmpdir(), "elsewhere-")), "tally.json");
const parts = (more: Partial<Parts> = {}): Parts => ({
  token: "secret", design: async () => null, perMinute: new PerMinute(100), perDay: new PerDay(100, file()), ...more,
});
const post = (body: unknown, phone = "a") => ({ method: "POST", path: "/place", phone, token: "secret", body: JSON.stringify(body) });

test("bad requests never reach the AI or the count", async () => {
  const p = parts({ design: () => assert.fail("asked the AI"), perDay: new PerDay(0, file()) });
  for (const body of [{}, { wish: " " }, { wish: 5 }, { wish: "x".repeat(301) }, null, "hello"]) assert.equal((await answer(post(body), p)).status, 400);
  assert.equal((await answer({ ...post({ wish: "a beach" }), body: "{" }, p)).status, 400);
  assert.equal((await answer({ ...post({ wish: "a beach" }), method: "GET" }, p)).status, 405);
  assert.equal((await answer({ ...post({ wish: "a beach" }), path: "/" }, p)).status, 404);
});

test("only the app gets in", async () => {
  const p = parts({ design: () => assert.fail("asked the AI") });
  for (const token of ["", "Secret", "secret2"]) assert.equal((await answer({ ...post({ wish: "a beach" }), token }, p)).status, 401);
  assert.equal((await answer({ ...post({ wish: "a beach" }), token: "" }, { ...p, token: "" })).status, 401);
});

test("declined and broken answers are told apart", async () => {
  assert.equal((await answer(post({ wish: "a beach" }), parts())).status, 422);
  assert.equal((await answer(post({ wish: "a beach" }), parts({ design: async () => { throw new Error("cut short"); } }))).status, 502);
});

test("one phone can't hog it, and others still get through", () => {
  const limit = new PerMinute(2);
  assert.deepEqual([limit.take("a", 0), limit.take("a", 1000), limit.take("a", 2000), limit.take("b", 2000)], [true, true, false, true]);
  assert.equal(limit.take("a", 60_500), true);
});

test("the daily count survives a restart and starts again the next day", () => {
  const path = file(), day = new Date("2026-12-30T22:00:00Z");
  assert.equal(new PerDay(2, path).take(day), true);
  assert.equal(new PerDay(2, path).take(day), true);
  assert.equal(new PerDay(2, path).take(day), false);
  assert.equal(new PerDay(2, path).take(new Date("2026-12-31T00:01:00Z")), true);
});

test("an unreadable count stops new places rather than lifting the cap", async () => {
  const path = file();
  writeFileSync(path, "{");
  assert.equal((await answer(post({ wish: "a beach" }), parts({ perDay: new PerDay(5, path), design: () => assert.fail("asked the AI") }))).status, 502);
});
