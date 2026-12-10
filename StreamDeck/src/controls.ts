import type { ControlList } from "./client.ts";

export type ControlSettings = { controls?: ControlList };

/**
 * Keeps the control list in the plugin's global settings. The property inspector reads global settings
 * straight from Stream Deck, so it does not depend on the plugin tracking which inspector is visible.
 */
export class ControlsPublisher {
  private readonly list: () => Promise<ControlList>;
  private readonly publish: (settings: ControlSettings) => Promise<void>;
  private published: string | undefined;
  private inFlight: Promise<void> | undefined;

  constructor(list: () => Promise<ControlList>, publish: (settings: ControlSettings) => Promise<void>) {
    this.list = list;
    this.publish = publish;
  }

  /**
   * Fetches the list and publishes it when it changed, or always when `force` is set.
   * Calls made while a refresh is running share that refresh.
   */
  refresh(force = false): Promise<void> {
    this.inFlight ??= this.run(force).finally(() => { this.inFlight = undefined; });
    return this.inFlight;
  }

  private async run(force: boolean): Promise<void> {
    const controls = await this.list();
    const encoded = JSON.stringify(controls);
    if (!force && encoded === this.published) return;
    await this.publish({ controls });
    this.published = encoded;
  }
}
