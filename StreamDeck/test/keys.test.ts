import assert from "node:assert/strict";
import test from "node:test";
import type { State } from "../src/client.ts";
import { Keys } from "../src/keys.ts";

test("polls visible controls once and shares a toggle reply across their keys", async () => {
  let state: State = "off";
  let reads = 0;
  const keys = new Keys({
    status: async () => { reads += 1; return state; },
    toggle: async () => { state = state === "on" ? "off" : "on"; return state; },
  });
  const first: string[] = [];
  const second: string[] = [];

  await Promise.all([
    keys.appear("first", "2", (value) => first.push(value)),
    keys.appear("second", "2", (value) => second.push(value)),
  ]);
  assert.equal(reads, 1);
  assert.deepEqual(first, ["unknown", "off"]);
  assert.deepEqual(second, first);

  await keys.press("first");
  assert.deepEqual(first, ["unknown", "off", "on"]);
  assert.deepEqual(second, first);
  assert.equal(reads, 1);

  keys.disappear("first");
  state = "disconnected";
  await keys.poll();
  assert.equal(reads, 2);
  assert.equal(first.at(-1), "on");
  assert.equal(second.at(-1), "disconnected");

  state = "off";
  await keys.poll();
  assert.equal(second.at(-1), "off");
  keys.disappear("second");
  await keys.poll();
  assert.equal(reads, 3);
});

test("ignores an old control's reply after a key gets reassigned", async () => {
  const oldRead = Promise.withResolvers<State>();
  const keys = new Keys({
    status: async (id) => id === "1" ? oldRead.promise : "off",
    toggle: async () => "on",
  });
  const displayed: string[] = [];
  const firstAppearance = keys.appear("key", "1", (state, id) => displayed.push(`${id}=${state}`));

  await keys.select("key", "2");
  oldRead.resolve("on");
  await firstAppearance;

  assert.deepEqual(displayed, ["1=unknown", "2=unknown", "2=off"]);
});

test("orders rapid presses against an in-flight poll", async () => {
  const poll = Promise.withResolvers<State>();
  let state: State = "off";
  let presses = 0;
  const keys = new Keys({
    status: () => poll.promise,
    toggle: async () => { presses += 1; state = state === "on" ? "off" : "on"; return state; },
  });
  const displayed: string[] = [];
  const appearance = keys.appear("key", "16", (value) => displayed.push(value));
  const first = keys.press("key");
  const second = keys.press("key");

  assert.equal(presses, 0);
  poll.resolve("off");
  await Promise.all([appearance, first, second]);
  assert.deepEqual(displayed, ["unknown", "off", "on", "off"]);
});
