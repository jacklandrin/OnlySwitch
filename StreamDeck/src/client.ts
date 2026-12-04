import { createConnection } from "node:net";
import { homedir } from "node:os";
import { join } from "node:path";
import type { Duplex } from "node:stream";

export type Control = { id: string; title: string };
export type SwitchState = "on" | "off" | "unknown";
export type State = SwitchState | "disconnected";
export type ControlList = { status: "ready"; controls: Control[] } | { status: "disconnected" | "unavailable" };

type Request = { operation: "list" } | { operation: "status" | "toggle"; id: string };
const maxResponseSize = 16 * 1024;

export class OnlySwitchClient {
  private readonly path: string;
  private readonly timeout: number;
  private readonly connect: (path: string) => Duplex;

  constructor(
    path = join(homedir(), ".onlyswitch", "streamdeck.sock"),
    timeout = 5_000,
    connect: (path: string) => Duplex = createConnection,
  ) {
    this.path = path;
    this.timeout = timeout;
    this.connect = connect;
  }

  async list(): Promise<ControlList> {
    const response = await this.request({ operation: "list" });
    if (response === null) return { status: "disconnected" };
    if (Array.isArray(response.controls) && response.controls.every(isControl)) {
      return { status: "ready", controls: response.controls };
    }
    return { status: "unavailable" };
  }

  status(id: string): Promise<State> {
    return this.control("status", id);
  }

  toggle(id: string): Promise<State> {
    return this.control("toggle", id);
  }

  private async control(operation: "status" | "toggle", id: string): Promise<State> {
    const response = await this.request({ operation, id });
    if (response === null) return "disconnected";
    return response.state === "on" || response.state === "off" ? response.state : "unknown";
  }

  private request(request: Request): Promise<Record<string, unknown> | null> {
    return new Promise((resolve) => {
      const socket = this.connect(this.path);
      let response = Buffer.alloc(0);
      const timeout = setTimeout(() => finish(null), this.timeout);

      function finish(value: Record<string, unknown> | null) {
        clearTimeout(timeout);
        socket.destroy();
        resolve(value);
      }

      socket.once("connect", () => socket.write(JSON.stringify(request) + "\n"));
      socket.once("error", () => finish(null));
      socket.once("close", () => finish(null));
      socket.on("data", (chunk: Buffer) => {
        const delimiter = chunk.indexOf(0x0a);
        const line = delimiter === -1 ? chunk : chunk.subarray(0, delimiter);
        if (response.length + line.length > maxResponseSize) {
          finish({});
          return;
        }

        response = Buffer.concat([response, line]);
        if (delimiter !== -1) {
          try {
            const value: unknown = JSON.parse(response.toString("utf8"));
            finish(isRecord(value) ? value : {});
          } catch {
            finish({});
          }
        }
      });
    });
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isControl(value: unknown): value is Control {
  return isRecord(value) && typeof value.id === "string" && typeof value.title === "string";
}
