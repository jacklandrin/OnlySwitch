import streamDeck, {
  action,
  SingletonAction,
  type DidReceiveSettingsEvent,
  type KeyDownEvent,
  type WillAppearEvent,
  type WillDisappearEvent,
} from "@elgato/streamdeck";
import { OnlySwitchClient } from "./client.ts";
import { ControlsPublisher, type ControlSettings } from "./controls.ts";
import { Keys } from "./keys.ts";

type Settings = { controlID?: string };
const client = new OnlySwitchClient();
const keys = new Keys(client);
const controls = new ControlsPublisher(
  () => client.list(),
  (settings) => streamDeck.settings.setGlobalSettings<ControlSettings>(settings),
);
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

// The inspector asks for a fresh list when it opens. The reply travels through global settings, which
// Stream Deck delivers to the inspector directly; `streamDeck.ui.sendToPropertyInspector` silently drops
// payloads unless the plugin has seen `propertyInspectorDidAppear` for that action first (issue #241).
streamDeck.ui.onSendToPlugin((event) => {
  const payload = event.payload;
  if (payload === null || typeof payload !== "object" ||
      !("operation" in payload) || payload.operation !== "list") {
    return;
  }
  return refreshControls(true);
});

function refreshControls(force = false): Promise<void> {
  return controls.refresh(force).catch((error) => { streamDeck.logger.warn("Unable to publish the control list", error); });
}

streamDeck.actions.registerAction(new ToggleSwitch());
await streamDeck.connect();
setInterval(() => void keys.poll(), 1_000).unref();
void refreshControls();
setInterval(() => void refreshControls(), 3_000).unref();
