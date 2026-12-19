import assert from "node:assert/strict";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { Script } from "node:vm";
import { buildSync } from "esbuild";

const inspector = new Script(buildSync({
  entryPoints: [fileURLToPath(new URL("../src/inspector.ts", import.meta.url))],
  bundle: true,
  write: false,
}).outputFiles[0].text);

const action = "com.jacklandrin.onlyswitch.toggle";
type Settings = Record<string, string>;

function openInspector(uuid: string, settings: Settings) {
  const sent: { event: string; context: string; payload: Settings }[] = [];
  const window = {} as Window;
  const socket = Object.assign(new EventTarget(), {
    send(data: string) { sent.push(JSON.parse(data)); },
  });
  const select = Object.assign(new EventTarget(), {
    value: "", replaceChildren() {}, add() {},
  });
  inspector.runInNewContext({
    window, navigator: { language: "en" },
    document: { documentElement: {}, querySelector: (tag: string) => tag === "select" ? select : {} },
    Option: class {},
    WebSocket: function () { return socket; },
  });
  window.connectElgatoStreamDeckSocket("1234", uuid, "registerPropertyInspector",
    JSON.stringify({ application: { language: "en" } }),
    JSON.stringify({ action, context: `action-${uuid}`, payload: { settings } }));
  socket.dispatchEvent(new Event("open"));
  const controls = { status: "ready", controls: [{ id: "2", title: "Dark Mode" }, { id: "16", title: "Keep Awake" }] };
  socket.dispatchEvent(new MessageEvent("message", {
    data: JSON.stringify({ event: "didReceiveGlobalSettings", payload: { settings: { controls } } }),
  }));
  return { sent, select };
}

test("requests controls using the property inspector UUID", () => {
  const { sent } = openInspector("first", {});
  assert.deepEqual(sent.find(message => message.event === "sendToPlugin"), {
    event: "sendToPlugin", action, context: "first", payload: { operation: "list" },
  });
});

test("saves each key's selection under its inspector UUID and restores it on reopen", () => {
  const saved = new Map<string, Settings>();
  for (const [uuid, controlID] of [["first", "2"], ["second", "16"]]) {
    const { select, sent } = openInspector(uuid, { other: "preserved" });
    select.value = controlID;
    select.dispatchEvent(new Event("change"));
    const update = sent.find(message => message.event === "setSettings");
    assert.ok(update);
    assert.equal(update.context, uuid);
    assert.deepEqual(update.payload, { other: "preserved", controlID });
    saved.set(update.context, update.payload);
  }
  assert.equal(openInspector("first", saved.get("first")!).select.value, "2");
  assert.equal(openInspector("second", saved.get("second")!).select.value, "16");
});
