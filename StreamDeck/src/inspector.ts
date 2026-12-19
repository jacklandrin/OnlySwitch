import type { Control, ControlList } from "./client.ts";
import type { ControlSettings } from "./controls.ts";
import translations from "./strings.json" with { type: "json" };

type Strings = typeof translations.en;
type Settings = { controlID?: string };
type ActionInfo = { action: string; payload: { settings: Settings } };
type RegistrationInfo = { application: { language: string } };

declare global {
  interface Window {
    connectElgatoStreamDeckSocket: (port: string, uuid: string, event: string, info: string, actionInfo: string) => void;
  }
}

const label = document.querySelector("label")!;
const select = document.querySelector("select")!;
const message = document.querySelector("p")!;

function localized(language: string): Strings {
  const code = language.replace(/_/g, "-").toLowerCase();
  const aliases: Record<string, string> = { "zh-cn": "zh-Hans", "zh-hans": "zh-Hans", "zh-tw": "zh-Hant", "zh-hant": "zh-Hant", "pt-br": "pt-BR", pt: "pt-BR" };
  const exact = aliases[code] ?? aliases[code.split("-").slice(0, 2).join("-")] ?? code;
  const available: Readonly<Partial<Record<string, Strings>>> = translations;
  return available[exact] ?? available[code.split("-")[0]] ?? translations.en;
}

function isControlList(value: unknown): value is ControlList {
  if (value === null || typeof value !== "object" || !("status" in value)) return false;
  if (value.status === "disconnected" || value.status === "unavailable") return true;
  return value.status === "ready" && "controls" in value && Array.isArray(value.controls) &&
    value.controls.every((control) => typeof control?.id === "string" && typeof control?.title === "string");
}

function optionTitle(control: Control, strings: Strings): string {
  switch (control.id) {
    case "16": return strings.keepAwake;
    case "2": return strings.darkMode;
    case "1": return strings.hideDesktop;
    default: return control.title;
  }
}

window.connectElgatoStreamDeckSocket = (port, uuid, event, info, actionInfo) => {
  const { application } = JSON.parse(info) as RegistrationInfo;
  const { action, payload } = JSON.parse(actionInfo) as ActionInfo;
  const language = application.language === "en" ? navigator.language : application.language;
  const strings = localized(language);
  document.documentElement.lang = language.replace(/_/g, "-");
  label.textContent = strings.switch;
  let settings = payload.settings;
  let lastList: ControlList | undefined;

  const socket = new WebSocket(`ws://127.0.0.1:${port}`);

  function render(result: ControlList) {
    if (JSON.stringify(lastList) === JSON.stringify(result)) return;
    lastList = result;
    select.replaceChildren(new Option(strings.choose, ""));
    if (result.status === "ready") {
      for (const control of result.controls) select.add(new Option(optionTitle(control, strings), control.id));
      select.value = settings.controlID ?? "";
      if (select.selectedIndex === -1) select.selectedIndex = 0;
      select.disabled = false;
      message.textContent = result.controls.length === 0 ? strings.unavailable : "";
    } else {
      select.disabled = true;
      message.textContent = result.status === "disconnected" ? strings.disconnected : strings.unavailable;
    }
  }

  message.textContent = strings.connecting;
  select.addEventListener("change", () => {
    settings = { ...settings, controlID: select.value };
    // Stream Deck routes inspector commands by the registration UUID, which can differ from actionInfo.context.
    socket.send(JSON.stringify({ event: "setSettings", action, context: uuid, payload: settings }));
  });

  // The plugin keeps the control list in global settings; Stream Deck delivers them here directly,
  // both on request and whenever the plugin updates them.
  socket.addEventListener("open", () => {
    socket.send(JSON.stringify({ event, uuid }));
    socket.send(JSON.stringify({ event: "getGlobalSettings", context: uuid }));
    socket.send(JSON.stringify({ event: "sendToPlugin", action, context: uuid, payload: { operation: "list" } }));
  });
  socket.addEventListener("message", ({ data }) => {
    const incoming = JSON.parse(data);
    if (incoming.event === "didReceiveGlobalSettings") {
      const list = (incoming.payload?.settings as ControlSettings | undefined)?.controls;
      if (isControlList(list)) render(list);
    }
  });
  socket.addEventListener("close", () => render({ status: "disconnected" }));
};
