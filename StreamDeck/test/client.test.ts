import assert from "node:assert/strict";
import { Duplex } from "node:stream";
import test from "node:test";
import { OnlySwitchClient } from "../src/client.ts";

type Request = { operation: string; id?: string };

function host(respond: (socket: Duplex, request: Request) => void, timeout = 1_000): OnlySwitchClient {
  const socketPath = "/tmp/onlyswitch-test.sock";
  return new OnlySwitchClient(socketPath, timeout, (path) => {
    assert.equal(path, socketPath);
    const socket = new Duplex({
      read() {},
      write(chunk: Buffer, _encoding, done) {
        const line = chunk.toString("utf8");
        assert.equal(line.endsWith("\n"), true);
        respond(socket, JSON.parse(line));
        done();
      },
    });
    queueMicrotask(() => socket.emit("connect"));
    return socket;
  });
}

test("lists controls and uses the state in each status or toggle reply", async () => {
  let state = "off";
  const client = host((socket, request) => {
    if (request.operation === "list") {
      const prefix = '{"controls":[{"id":"2","title":"';
      const reply = Buffer.from(prefix + '深色模式"}]}\n');
      socket.push(reply.subarray(0, prefix.length + 1));
      socket.push(reply.subarray(prefix.length + 1));
    } else {
      assert.equal(request.id, "2");
      if (request.operation === "toggle") state = "on";
      socket.push(JSON.stringify({ state }) + "\n");
    }
  });

  assert.deepEqual(await client.list(), { status: "ready", controls: [{ id: "2", title: "深色模式" }] });
  assert.equal(await client.status("2"), "off");
  assert.equal(await client.toggle("2"), "on");
});

test("distinguishes an unknown switch state from a lost connection", async () => {
  const client = host((socket, request) => {
    if (request.id === "1") socket.push('{"state":"unknown"}\n');
    else if (request.id === "16") socket.push('{"error":"operationFailed"}\n');
    else socket.destroy();
  });

  assert.equal(await client.status("1"), "unknown");
  assert.equal(await client.toggle("16"), "unknown");
  assert.equal(await client.status("2"), "disconnected");
});

test("times out a silent host and rejects malformed or oversized replies", async () => {
  const client = host((socket, request) => {
    if (request.operation === "list") socket.push("malformed\n");
    if (request.id === "2") socket.push("x".repeat(16 * 1024 + 1) + "\n");
  }, 100);

  assert.deepEqual(await client.list(), { status: "unavailable" });
  assert.equal(await client.status("2"), "unknown");
  assert.equal(await client.status("1"), "disconnected");
});
