import assert from "node:assert/strict";
import test from "node:test";
import type { ControlList } from "../src/client.ts";
import { ControlsPublisher, type ControlSettings } from "../src/controls.ts";

test("publishes the control list only when it changes unless forced", async () => {
  let list: ControlList = { status: "ready", controls: [{ id: "2", title: "Dark Mode" }] };
  const published: ControlSettings[] = [];
  const publisher = new ControlsPublisher(async () => list, async (settings) => { published.push(settings); });

  await publisher.refresh();
  await publisher.refresh();
  assert.deepEqual(published, [{ controls: list }]);

  await publisher.refresh(true);
  assert.equal(published.length, 2);

  list = { status: "disconnected" };
  await publisher.refresh();
  assert.deepEqual(published.at(-1), { controls: { status: "disconnected" } });
  assert.equal(published.length, 3);
});

test("shares a running refresh and retries after a failed publish", async () => {
  let reads = 0;
  let fail = true;
  const published: ControlSettings[] = [];
  const publisher = new ControlsPublisher(
    async () => { reads += 1; return { status: "unavailable" }; },
    async (settings) => {
      if (fail) throw new Error("offline");
      published.push(settings);
    },
  );

  const first = publisher.refresh();
  const second = publisher.refresh();
  assert.equal(first, second);
  await assert.rejects(first);
  assert.equal(reads, 1);

  fail = false;
  await publisher.refresh();
  assert.deepEqual(published, [{ controls: { status: "unavailable" } }]);
});
