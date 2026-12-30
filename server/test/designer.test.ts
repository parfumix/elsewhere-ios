import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";
import { design, Unavailable } from "../src/designer.ts";

const scene = {
  name: "Harbour fog", line: "Boats knocking in the grey.", sounds: [{ id: "rowboat", deg: 20, r: 0.3, often: 0.5, wander: false }],
  wild: 0.2, shape: "city", sky: { top: "#5b6a72", middle: "#8c9a9f", horizon: "#c9cfcd" }, ridges: { far: "#7d8a8e", middle: "#56646a", near: "#2b363b" },
  ground: { far: "#38464c", near: "#12191c" }, accent: "#ffe2b0", moon: null, stars: 0, snow: false, missing: null,
};
let replies: { status?: number; finish?: string; content?: string }[] = [], asked = 0, url = "";
const fake = createServer((request, response) => {
  request.resume().on("end", () => {
    const { status = 200, finish = "stop", content = "" } = replies[asked++] ?? {};
    response.writeHead(status, { "content-type": "application/json" });
    response.end(JSON.stringify({ choices: [{ finish_reason: finish, message: { content } }] }));
  });
});
before(() => new Promise<void>((ready) => fake.listen(0, "127.0.0.1", () => { url = `http://127.0.0.1:${(fake.address() as AddressInfo).port}`; ready(); })));
after(() => { fake.close(); });
const go = (...next: typeof replies) => { replies = next; asked = 0; return design("a harbour", { key: "k", model: "m", thinking: "disabled", url }); };
const good = { content: JSON.stringify(scene) };

test("a good answer is used straight away", async () => { assert.equal((await go(good))?.name, "Harbour fog"); assert.equal(asked, 1); });
test("blank, cut-short or invented answers get one more try", async () => {
  for (const bad of [{ content: "   " }, { finish: "length", content: "{" }, { content: JSON.stringify({ ...scene, sounds: [{ ...scene.sounds[0], id: "foghorn" }] }) }]) {
    assert.equal((await go(bad, good))?.name, "Harbour fog");
    assert.equal(asked, 2);
  }
  await assert.rejects(go({ content: "" }, { content: "" }));
  assert.equal(asked, 2);
});
test("a filtered description is declined, not retried", async () => { assert.equal(await go({ finish: "content_filter" }), null); assert.equal(asked, 1); });
test("no credit or a bad key isn't retried", async () => { await assert.rejects(go({ status: 402 }), Unavailable); assert.equal(asked, 1); });
