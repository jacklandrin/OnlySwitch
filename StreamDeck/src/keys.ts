import type { OnlySwitchClient, State } from "./client.ts";

type KeyState = State | "unconfigured";
type Key = {
  controlID: string | undefined;
  state?: KeyState;
  display: (state: KeyState, controlID: string | undefined) => void;
};

export class Keys {
  private readonly visible = new Map<string, Key>();
  private readonly operations = new Map<string, Promise<State>>();
  private readonly client: Pick<OnlySwitchClient, "status" | "toggle">;

  constructor(client: Pick<OnlySwitchClient, "status" | "toggle">) {
    this.client = client;
  }

  appear(keyID: string, controlID: string | undefined, display: Key["display"]): Promise<void> {
    this.visible.set(keyID, { controlID, display });
    return this.select(keyID, controlID);
  }

  disappear(keyID: string): void {
    this.visible.delete(keyID);
  }

  async select(keyID: string, controlID: string | undefined): Promise<void> {
    const key = this.visible.get(keyID);
    if (!key || (key.controlID === controlID && key.state !== undefined)) return;
    key.controlID = controlID;
    key.state = undefined;
    this.display(key, controlID ? "unknown" : "unconfigured");
    if (controlID) await this.refresh(controlID);
  }

  async poll(): Promise<void> {
    const controls = new Set<string>();
    for (const key of this.visible.values()) if (key.controlID) controls.add(key.controlID);
    await Promise.all([...controls].map((id) => this.refresh(id)));
  }

  press(keyID: string): Promise<State> | undefined {
    const controlID = this.visible.get(keyID)?.controlID;
    if (controlID) return this.run(controlID, () => this.client.toggle(controlID));
  }

  private async refresh(controlID: string): Promise<void> {
    if (!this.operations.has(controlID)) {
      await this.run(controlID, () => this.client.status(controlID));
    }
  }

  private run(controlID: string, request: () => Promise<State>): Promise<State> {
    const prior = this.operations.get(controlID) ?? Promise.resolve();
    const result = prior.then(request).then((state) => {
      for (const key of this.visible.values()) {
        if (key.controlID === controlID) this.display(key, state);
      }
      return state;
    }).finally(() => {
      if (this.operations.get(controlID) === result) this.operations.delete(controlID);
    });
    this.operations.set(controlID, result);
    return result;
  }

  private display(key: Key, state: KeyState): void {
    if (key.state === state) return;
    key.state = state;
    key.display(state, key.controlID);
  }
}
