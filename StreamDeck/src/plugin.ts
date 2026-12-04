import streamDeck, {
  action,
  SingletonAction,
  type DidReceiveSettingsEvent,
  type KeyDownEvent,
  type WillAppearEvent,
  type WillDisappearEvent,
} from "@elgato/streamdeck";
import { OnlySwitchClient } from "./client.ts";
import { Keys } from "./keys.ts";

type Settings = { controlID?: string };
const client = new OnlySwitchClient();
const keys = new Keys(client);
const controlNames = new Map([
  ["16", "Keep Awake"],
  ["2", "Dark Mode"],
  ["1", "Hide Desktop Icons"],
]);

function controlID(settings: Settings): string | undefined {
  return typeof settings.controlID === "string" && settings.controlID !== ""
    ? settings.controlID
    : undefined;
}

@action({ UUID: "com.jacklandrin.onlyswitch.toggle" })
class ToggleSwitch extends SingletonAction<Settings> {
  override onWillAppear(event: WillAppearEvent<Settings>): Promise<void> | undefined {
    const key = event.action;
    if (!key.isKey()) return;
    return keys.appear(key.id, controlID(event.payload.settings), (state, id) => {
      const title = id === undefined ? undefined : controlNames.get(id);
      void key.setImage(`imgs/${state}@2x.png`).catch((error) => streamDeck.logger.warn("Unable to update key image", error));
      void key.setTitle(title ? streamDeck.i18n.translate(title) : "").catch((error) => streamDeck.logger.warn("Unable to update key title", error));
    });
  }

  override onWillDisappear(event: WillDisappearEvent<Settings>): void {
    keys.disappear(event.action.id);
  }

  override onDidReceiveSettings(event: DidReceiveSettingsEvent<Settings>): Promise<void> {
    return keys.select(event.action.id, controlID(event.payload.settings));
  }

  override async onKeyDown(event: KeyDownEvent<Settings>): Promise<void> {
    const result = await keys.press(event.action.id);
    if (result !== "on" && result !== "off") await event.action.showAlert();
  }
}

streamDeck.ui.onSendToPlugin(async (event) => {
  const payload = event.payload;
  if (payload === null || typeof payload !== "object" ||
      !("operation" in payload) || payload.operation !== "list" ||
      !("requestID" in payload) || typeof payload.requestID !== "number") {
    return;
  }

  const result = await client.list();
  if (streamDeck.ui.action?.id === event.action.id) {
    await streamDeck.ui.sendToPropertyInspector({ ...result, requestID: payload.requestID });
  }
});

streamDeck.actions.registerAction(new ToggleSwitch());
await streamDeck.connect();
setInterval(() => void keys.poll(), 1_000).unref();
