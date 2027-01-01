![](https://badgen.net/github/release/jacklandrin/onlyswitch) ![](https://img.shields.io/badge/UI-SwiftUI-green)
[![Listed on TakoAPI](https://takoapi.com/api/badge/jacklandrin-onlyswitch)](https://takoapi.com/agents/jacklandrin-onlyswitch)
![](https://img.shields.io/badge/Platform-Tahoe-blue) ![](https://img.shields.io/badge/License-MIT-orange)

<p align="center">
  <a href="https://onlyswitch.click">
    <img alt="OnlySwitch app icon" src="https://github.com/jacklandrin/OnlySwitch/blob/main/OnlySwitch/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png?raw=true" width="128" />
  </a>
</p>

# OnlySwitch

**English** · [Deutsch](README.de.md) · [简体中文](README.zh-CN.md)

**A smaller menu bar starts with one all-in-one switch.**

OnlySwitch puts everyday macOS controls—such as hiding desktop icons, changing appearance, keeping the Mac awake, and managing the notch—into one customizable menu-bar app. Add, remove, and reorder switches and Shortcuts, assign keyboard shortcuts, or place controls on the desktop as widgets.

<p align="center">
  <img alt="OnlySwitch controls" src="doc/images/onlyswitch-controls.png" width="55%" />
</p>

<table>
  <tr>
    <td valign="top" width="33%"><img alt="OnlySwitch screenshot gallery" src="doc/images/onlyswitch-screenshots.png" width="100%" /></td>
    <td valign="top" width="33%"><img alt="OnlySwitch sound mixer" src="doc/images/onlyswitch-sound-mixer.png" width="100%" /></td>
    <td valign="top" width="33%"><img alt="OnlySwitch system monitor" src="doc/images/onlyswitch-system-monitor.png" width="100%" /></td>
  </tr>
</table>

## Installation

### Homebrew

```sh
brew install only-switch
```

### Manual download

[Download the latest OnlySwitch DMG](https://github.com/jacklandrin/OnlySwitch/releases/latest/download/OnlySwitch.dmg).

> [!IMPORTANT]
> Automatic updating is broken in version 2.5.6 and earlier. If you are on one of those versions, update manually or reinstall with Homebrew.

## Quick start

1. Launch OnlySwitch and enable it under **System Settings → Menu Bar** if macOS does not show its icon.
2. Click the OnlySwitch menu-bar icon to open the control list.
3. Open settings to add, remove, and reorder switches or Shortcuts, configure hotkeys, and enable optional features.
4. On supported macOS versions, add Only Widget from the widget gallery for desktop or Notification Center access.

To control OnlySwitch from an iPhone or iPad, install [OnlyRemote from the App Store](https://apps.apple.com/us/app/onlyremote/id6793657946), then open **iOS Remote** in OnlySwitch settings to enable local-network access and pair the device.

<p align="center">
  <img alt="OnlyRemote controls on iPad" src="https://github.com/user-attachments/assets/8cbba2ca-ff02-4600-9c6f-265fd91d1d67" width="70%" />
</p>

<p align="center">
  <img alt="OnlyRemote App Store QR code" src="https://raw.githubusercontent.com/jacklandrin/OnlySwitch/main/OnlySwitch/Resource/Ads/OnlyRemoteQRCode.jpeg" width="160" />
</p>

## Features

### Highlights

- Automate recurring Mac tasks with [Schedules](#schedules).
- Import macOS Shortcuts into OnlySwitch and control switches and Shortcuts with keyboard shortcuts.
- Ask [Skywalk](#skywalk) about what is on your screen by voice or text, get step-by-step guidance, or let it carry out tasks across apps (macOS 26 or later).
- Customize which controls appear and arrange them to fit your workflow. Built-in switches are grouped by category and can be searched by name.
- Manage every optional page from one place: **OnlySwitch Settings → Tabs** shows or hides tabs in the menu-bar list and Only Control.
- Use Apple Widgets on macOS Sonoma and later, including Evolution controls.
- Open the compact [Only Control](#only-control) panel and arrange its controls, sliders, players, and status modules the way you like.
- Control your Mac from iPhone or iPad with [OnlyRemote](#onlyremote).
- Customize the optional [Desktop Pet](#desktop-pet) with AI-generated skins, feeding and petting, agent activity, and your choice of click action.
- Keep bookmarked websites close at hand in the optional [Browser](#browser) tab.
- Find any setting from the search field in the Settings sidebar, which jumps to the matching page.
- Show hidden menu-bar icons in a [second row](#hide-menu-bar-icons) on macOS 15 or later.
- Enable **Turn off after sleep** for Keep Awake to turn it off when you manually put your Mac to sleep.

<p align="center">
  <img alt="Switch availability in the macOS menu bar" src="https://github.com/jacklandrin/OnlySwitch/assets/3782279/11c89e33-2007-4913-b320-47c188538b68" />
</p>

<p align="center">
  <img alt="OnlySwitch desktop pet" src="https://github.com/user-attachments/assets/f45e4b4f-932e-4768-8bfd-845e22fdfff3" width="152" height="188" />
</p>

### Skywalk

Skywalk answers questions about what is on your screen. It requires macOS 26 or later, Screen Recording permission, and a model that can read images. Open **OnlySwitch Settings → Skywalk** to choose the model and set a keyboard shortcut. Press the shortcut, or right-click the desktop pet and choose **Ask About Screen**, to type a question; hold the push-to-talk shortcut (Control-S by default) to ask by voice, which also requires Microphone permission. If you turn on **Continuous Conversation** (Codex and Ollama models), a tap of that shortcut keeps Skywalk listening until you tap it again; confirmations still need a click or the held shortcut. With headphones, or wherever Skywalk does not hear its own voice, you can also talk over it. Ask follow-up questions in the same conversation, and turn on **Speak Replies** to hear the answers.

- **Guidance:** Skywalk can lead you through a task. It highlights one control at a time, and you do every step yourself.
- **Switches and apps:** Ask Skywalk to change supported OnlySwitch switches, or to open, switch to, or quit an app. It always asks before changing a switch.
- **Tasks:** Turn on **Operate Apps by Asking** and grant Accessibility permission to let Skywalk press buttons, choose menu commands, enter text, scroll, click, and draw in one or more apps. You can correct it while it works, or ask it to continue its last task.
- **Orca:** If you use [Orca](https://github.com/stablyai/orca), turn on **Give Tasks to Orca** and ask Skywalk to give it a problem from your screen. Skywalk writes a draft that you can read and change; a coding agent starts only when you click **Create**. The text, including anything quoted from your screen, goes to that agent's provider, so read all of it first.
- **Memories:** Say “Remember …” and confirm to save a preference. Memories are plain text files in `~/.onlyswitch/memories`; each can be limited to models on this Mac. Do not store passwords in them.

You confirm every step of a task except scrolling, by button or by voice. **Run Ordinary Steps Without Asking** relaxes this for ordinary steps, but steps that Skywalk recognizes as risky, and steps in web browsers, still ask. Skywalk stops when it recognizes passwords, payments, or permission requests, and leaves final actions such as emptying the Trash to you. It can miss a risk or make a mistake, so watch what it does; press Esc to stop it at any time.

Speech is recognized on your Mac. Recordings are never saved or sent to the model provider; audio from OnlyRemote goes only to your paired Mac. Your questions, the conversation, screenshots, and fitting memories go to the model provider you choose, after you agree to that provider. While Skywalk operates an app, the provider also receives window titles, the names of controls and menu commands, visible text, and the contents of text fields and other controls, but never password fields. Menu commands of web browsers are not sent. OnlySwitch does not save the screenshots.

### Desktop Pet

Enable **Show desktop pet**, then open **OnlySwitch Settings → Desktop Pet** to choose what a click does: show or dismiss Only Control, toggle a switch, or run a Shortcut or Evolution. Drag the pet anywhere and use its music controls for Apple Music, Spotify, and Radio.

Right-click the pet to feed or pet it. Hunger is cosmetic and can be turned off in settings. The pet also animates while Codex or Claude Code is working and shows a brief completion bubble when an observed task finishes successfully.

Describe a character to generate a custom skin with the model selected in **Model Providers**. Preview and select saved skins in Desktop Pet settings, or ask AI to edit one with a new description.

### Browser

Show the **Browser** tab under **OnlySwitch Settings → Tabs**, and manage bookmarks under **OnlySwitch Settings → Browser**. Open saved websites in the menu-bar list or Only Control, choose a mobile viewport size, and let pages follow the app's light or dark appearance. Move the pointer to the top of the page to reveal the toolbar.

Browser keeps its own website data separate from Safari; you can clear it in Browser settings. Downloads open in your default browser. Mobile layouts depend on the website, and camera and microphone access are unavailable in this tab.

### Schedules

Open **OnlySwitch Settings → Schedules** to automate supported switches, buttons, Shortcuts, and Evolutions. Run an action at a repeating interval, at a specific minute every hour, or at a set time on selected days. For example, turn **Dim Screen** on at 8:00 AM and off at 7:00 PM every day, or run **Empty Trash** every Saturday at 9:00 AM.

Use the **Schedules** tab in the menu bar or Only Control to see what runs next, run an action immediately, or turn a schedule on or off. Show or hide the tab under **OnlySwitch Settings → Tabs**. Schedules run locally while OnlySwitch is running, even with no window open.

### Built-in switches

| Switch | Status | Switch | Status |
|:---|:---|:---|:---|
| Hide desktop | finished | Hide notch | has known issues |
| Dark mode | finished | Low power mode | requires initial authorization |
| Screen Saver | finished | Show Finder Path Bar | finished |
| Night Shift | finished | Mute mic | finished |
| Autohide Dock | finished | Small launchpad icon | finished |
| AirPods | finished | Pomodoro timer | finished |
| Bluetooth | finished | Show extension name | finished |
| Xcode cache | finished | Show user library folder | finished |
| Autohide Menu Bar | finished | Mute | finished |
| Show hidden files | finished | Empty pasteboard | finished |
| Radio Station | finished | Empty trash | finished |
| Keep awake | finished | Show Recent Apps on Dock | finished |
| Spotify | finished | Apple Music | finished |
| Screen Test & Clean | finished | Hide Menu Bar Icons | partially finished |
| FKey | finished | Back Noises | finished |
| Dim Screen | finished | Eject Discs | finished |
| Hide Windows | partially finished | True Tone | finished |
| Top Sticker | partially finished | Key Light | finished |
| Only Agent | finished | Natural Scrolling | finished |
| Show desktop pet | finished | Tailscale | requires official client |
| Dock Preview | requires Accessibility and Screen Recording | | |

Switches can be added to or removed from the list. Optional tabs (Authenticator, Sound Mixer, Brightness, Browser, Screenshots & Record, System Monitor, Codex Usage, Claude Usage, Aphrodite, Xcode Cleaner, and App Uninstaller) are shown or hidden under **OnlySwitch Settings → Tabs**; switches that only toggled a tab have been replaced by this page.

### Sound Mixer

Sound Mixer sets the volume and mute state of each app that is playing audio. On macOS 14.4 or later, each app can also expand its own 10-band equalizer (−12 to +12 dB, with a flat reset) and route its audio to one or more output devices at the same time. Equalizer settings and output selections are remembered per app; selecting no output follows the system default. If every selected device is disconnected, the app's original audio is restored until a selected device returns.

Choose from twelve built-in EQ presets, including Flat, or expand **Custom EQ** to adjust the ten bands manually.

When the current output is an external display with speakers, the keyboard's volume up, volume down, and mute keys adjust the display's volume over DDC/CI and show a volume HUD. Holding Shift+Option steps in finer increments. Capturing these keys requires Accessibility permission.

### Sound Wave

Sound Wave shows an animated glow that follows the music while Radio, Apple Music, or Spotify is playing. On macOS 26 or later, it can also appear in the Dock, which requires Accessibility permission. Turn it on or off with **Sound Wave Effect** under **OnlySwitch Settings → General**. Following Apple Music and Spotify requires macOS 14.4 or later and system-audio permission; otherwise the animation is simulated.

### Brightness

The Brightness tab shows one slider per active display. OnlySwitch uses native brightness control for Apple displays and a software dimming overlay for other external monitors. To control compatible monitors over DDC/CI instead, turn on **Control External Displays via DDC** under **OnlySwitch Settings → Display**; it is off by default because some monitors may flicker or disconnect. Each row shows which method is in use. Other options on that page add smooth transitions, combined hardware and software dimming for an extra-dark range, synchronization with the built-in display, and an opt-in zero software brightness. Turn off **Display Brightness** there to stop all brightness control.

The keyboard's brightness keys adjust the external display under the pointer, using the same fine-step modifier as volume keys. On the built-in display, macOS behavior is unchanged. Software dimming changes image brightness rather than the physical backlight.

### Screenshots & Record

The Screenshots & Record tab collects your screenshots and screen recordings in one list. Enable **Collect screenshots and recordings** under **OnlySwitch Settings → Screenshots & Record** to save system captures and ⇧⌘5 recordings, iOS Simulator screenshots and recordings, and Xcode Device Hub screenshots and recordings to `~/Pictures/OnlySwitch Screenshots`; OnlySwitch backs up your previous capture settings and restores them when you turn collection off. New captures fly into the list automatically; a recording flies in as its first frame.

Click an item to copy it, double-click to open it, drag it out to share it, or pin it to the top of the list. Recordings show a video badge with their length and are copied as files. The built-in editor adds pen strokes, rectangles, ellipses, arrows, and blur to screenshots, with undo and redo; saving overwrites the original file in its original format. Recordings can't be edited. Deleting moves files to the Trash, and **Delete All** keeps pinned items. Assign an optional keyboard shortcut on the Screenshots & Record settings page to open or close the tab. Use the menu at the top of the tab to choose between **Keep Window Open** and **Close Window Automatically**. Clipboard-only captures are not collected.

### Dock Preview

Hover over an app in the Dock to see thumbnails of its open windows, then click a thumbnail to bring that window to the front. When you hover over Apple Music or Spotify, the preview also offers previous, play or pause, and next controls. Enable the **Dock Preview** switch and grant Accessibility and Screen Recording permissions when prompted.

### Tailscale

Install and set up the official Tailscale client, then open **OnlySwitch Settings → Tailscale** to manage saved accounts, exit nodes, and supported network preferences. The **Tailscale** switch connects or disconnects the active account; its connected subtitle lets you copy your Mac's Tailscale IP.

### Xcode Cleaner

Open **OnlySwitch Settings → Xcode Cleaner**, or show its tab in the menu-bar list or Only Control from **Settings → Tabs**. Scan your development data, review the selected items, and confirm cleanup. Supported items include DerivedData, Xcode and SwiftPM caches, simulator caches and logs, simulator devices and runtimes, and DeviceSupport files. Source projects and archives are excluded.

### App Uninstaller

Open **OnlySwitch Settings → App Uninstaller**, or show its tab in the menu-bar list or Only Control from **Settings → Tabs**. Drop an app or choose one, review the application and matching related files, then confirm which items to move to Trash. Discovery covers supported locations matched by bundle identifier, so the results may not include every related file.

Dock Preview, Tailscale, Xcode Cleaner, and App Uninstaller are local Mac features and are unavailable in Only Widget or OnlyRemote. Screenshots & Record is unavailable in Only Widget; OnlyRemote Plus can view, copy, drag, and delete screenshots and play, drag, and delete recordings, but not edit them.

### Shortcuts Gallery

Open **OnlySwitch Settings → Shortcuts → Gallery** to browse ready-made macOS Shortcuts and add them to the Shortcuts app. In **My Shortcuts**, choose up to 10 to show in the OnlySwitch menu and assign keyboard shortcuts.

<p align="center">
  <img alt="OnlySwitch Shortcuts settings with the Gallery tab selected, showing shortcut cards and their Add or Added status" src="doc/images/shortcuts-gallery.jpg" width="90%" />
</p>

Anyone can contribute macOS Shortcuts. See [How to contribute to the Shortcuts Gallery](ShortcutsGalleryContributing.md).

| Shortcut | Remark | Shortcut | Remark |
|---|---|---|:---|
| Toggle Scroll Direction | Monterey | Invert Scroll Direction (Ventura) | Ventura |
| DarkMode Switch | | Network Details | |
| Split-Screen Apps | | Passwords | |
| Google Translate | | IP Address Information | |
| Autohide menu bar in full screen | Monterey | Flush DNS Cache | |
| Do Not Disturb | Monterey or later | Upcoming Events | |
| S-GPT | works with S-GPT Encoder, needs OpenAI API key | S-GPT Encoder | |

### Shortcuts actions

| Action | Status |
|---|---|
| Get wallpaper image | has known issues |
| Get wallpaper URL | finished |
| Is dark mode | finished |
| Set dark mode | finished |

### Evolution

Open **OnlySwitch Settings → Evolution → My Evolutions** to create custom switches and buttons with Shell or AppleScript. Select an Evolution in the sidebar to edit its scripts, test them, and assign a keyboard shortcut. On macOS 26 or later, when Only Agent is configured, you can describe what you want and ask it to draft a script for you to review.

Evolution scripts run locally with the permissions of OnlySwitch. Review scripts before saving or importing them, especially scripts that execute shell commands, Apple Events, or privileged operations.

<p align="center">
  <img alt="My Evolutions settings with a Dark mode button selected, showing the AI script drafting controls, AppleScript editor, and Test button" src="doc/images/evolution-editor.jpg" width="90%" />
</p>

Switch to **Gallery** to browse ready-made Evolutions. Use **Add** to bring one into **My Evolutions**, where you can review and edit it. Anyone can contribute an Evolution; see [How to contribute to the Evolution Gallery](EvolutionGalleryContributing.md).

<p align="center">
  <img alt="OnlySwitch Evolution settings with the Gallery tab selected, showing ready-made switches and buttons such as Stage Manager and Hide Desktop Icons" src="doc/images/evolution-gallery.jpg" width="90%" />
</p>

| Evolution | Remark | Evolution | Remark |
|---|---|---|:---|
| Stage Manager | | Update Software | installed via App Store |
| Hide desktop Widget | Sonoma | Hide Desktop Icons | Sonoma |
| Clamshell | | Wi-Fi Switch | |

#### Creating an Evolution

Evolution supports two types:

1. A **Button** runs its script when you press **Run**.
2. A **Switch** has four editable fields:
   - **Check status:** runs when the OnlySwitch list appears or settings change. The debug button shows the script output.
   - **True condition:** defines the output that represents the on state.
   - **Turn on:** changes the state to on.
   - **Turn off:** changes the state to off.

Before saving, use **Test** on any new or changed **Run**, **Turn on**, or **Turn off** script.

### Model Providers

On macOS 26 or later, open **OnlySwitch Settings → Model Providers** to set up Ollama, OpenAI, Codex, Gemini, or Claude. Skywalk, Desktop Pet skins, Aphrodite, and Only Agent use the models you configure here.

The **Open AI** tab also works with other services that offer an OpenAI-compatible API. Enter the service's address under **API Host**, add its API key, and choose a model. For example:

| Service | API Host |
|---|---|
| DeepSeek | `api.deepseek.com` |
| OpenRouter | `openrouter.ai/api/v1` |
| TrustedRouter | `api.trustedrouter.com` |
| MartLLM | `api.martllm.com` |
| AI/ML API | `api.aimlapi.com` |

These are independent third-party services, and your requests go to the one you choose. Requests to TrustedRouter and MartLLM also include the app name, OnlySwitch, so those services can show usage by app.

### Aphrodite

Aphrodite builds mini apps from natural language. Describe what you want, choose a configured AI provider and model, then generate, run, edit, save, share, or import the result. Aphrodite requires macOS 26 or later and uses the model-provider settings configured in OnlySwitch.

<p align="center">
  <img alt="How to create mini apps with Aphrodite" src="output/imagegen/aphrodite-guide.png" width="90%" />
</p>

### Only Agent and OpenClaw

Only Agent is a conversational assistant for macOS 26 or later. Choose a model and describe the change you want to make. Only Agent can ask follow-up questions and draft Shell or AppleScript that you can run or save as an Evolution button. Use **Preview first** to review the script before running it, or **Run directly** to execute it immediately. If you choose a hosted model, your prompt may be sent to its provider.

<p align="center">
  <img alt="Only Agent conversation window with Preview first selected, example prompts, and a field for describing a system change" src="doc/images/only-agent.jpg" width="60%" />
</p>

You can also control OnlySwitch with natural language through [OpenClaw](https://openclaw.ai/). Say things like *“empty trash”*, *“toggle keep awake”*, or *“turn on dark mode”* to trigger the matching switch through a deeplink. See [OpenClaw setup](OpenClaw/README.md) for installation as an extra skill directory or under `~/.openclaw/skills`.

### Stream Deck

Use an Elgato Stream Deck on the Mac running OnlySwitch to toggle **Keep Awake**, **Dark Mode**, and **Hide Desktop Icons**. Choose a switch for each key; the key shows its current state. The plugin requires Stream Deck 7.1 or later. Download the plugin installer, `com.jacklandrin.onlyswitch.streamDeckPlugin`, from the [latest release](https://github.com/jacklandrin/OnlySwitch/releases/latest). See [Stream Deck setup](StreamDeck/README.md) for installation and build steps.

### System Monitor

System Monitor shows live CPU, GPU, memory, disk, and network usage. On Macs with a built-in battery, it also shows the charge, charging status, and estimated time remaining. Open its tab in Only Control, then choose dashboard cards and optional menu-bar indicators under **OnlySwitch Settings → System Monitor**. CPU and memory cards can expand to show the busiest processes. Network Details includes Wi-Fi or Ethernet information, local and public IP addresses, and—when macOS exposes them—SSID, signal strength, and link rate.

Enabled menu-bar indicators keep sampling while the Only Control popover is closed. The minimum sampling interval is one second. Public-IP lookup sends external requests to ipify's IPv4 and IPv6 endpoints; results are cached for up to five minutes.

Some values may be unavailable when the hardware or macOS does not expose them, including temperature readings. GPU reporting relies on private, undocumented macOS APIs and may stop working after a system update. Network usage is system-wide; per-process network rates are not available.

When a process is associated with a regular macOS application, click its row in the CPU or memory process list to activate that application. Protected or background-only processes may not be activatable.

### Codex Usage and Claude Usage

Codex Usage is an optional built-in tab showing the signed-in Codex account's plan, remaining five-hour and weekly usage, reset times, available credits, and reset-credit information. It uses the existing local Codex sign-in, so OnlySwitch does not require a separate sign-in.

Claude Usage shows the Claude Code account's plan and its reported five-hour, weekly, model-specific, and extra usage. It reads your existing Claude Code sign-in; if the credentials have expired, sign in to Claude Code again.

Turn on **Codex Usage** or **Claude Usage** under **OnlySwitch Settings → Tabs** to show them in OnlySwitch and Only Control.

### OnlyRemote

[OnlyRemote](https://apps.apple.com/us/app/onlyremote/id6793657946) controls OnlySwitch from iPhone or iPad over the local network or Tailscale. Enable **iOS Remote** in OnlySwitch settings and start pairing. In OnlyRemote, scan the pairing QR code and confirm the Mac, or choose a nearby Mac and enter the 12-character code.

For access away from home, connect both devices to the same Tailscale network before scanning. Check that the Mac shows **Local network + Tailscale**. OnlyRemote tries the local network first, then the saved Tailscale address. For an already paired Mac, enter its Tailscale IP or full MagicDNS name and TCP port (default 47831) in the Mac’s settings in OnlyRemote.

Choose which tabs appear under OnlyRemote's **Settings → Tabs**; Controls is always shown, while Customize, Trackpad, System Monitor, Codex Usage, Claude Usage, Sound Mixer, Brightness, Screenshots & Record, and Aphrodite are optional.

The **Customize** tab collects controls, media players, sliders, system status, and Codex or Claude usage from other tabs on one page for each Mac. Touch and hold to edit it, then add, move, resize, or remove modules. You can place up to 12 modules for free.

The **Trackpad** tab turns the iPhone or iPad into a trackpad for the Mac, with pointer movement, clicks, and scrolling. Allow OnlySwitch under Accessibility on the Mac to use it.

OnlyRemote Plus unlocks the **Sound Mixer** tab (per-app volume, mute, equalizer, and output routing), the **Brightness** tab (per-display brightness), the **Screenshots & Record** tab (view, copy, drag, and delete Mac screenshots; play, drag, and delete screen recordings up to 512 MB), and Aphrodite. It also removes the Customize limit and adds pinch-to-zoom, three-finger drag, and four-finger gestures to the trackpad. The Sound Mixer, Brightness, and Screenshots & Record tabs need the latest OnlySwitch on the Mac; recordings appear only when the Mac runs an OnlySwitch version that supports them. If the iPhone or iPad cannot find your Mac, both apps show the discovery error.

With OnlyRemote Plus, you can also turn on a button to talk to [Skywalk](#skywalk) from the iPhone or iPad. Hold the button while you speak; the answer appears on the Mac. New tabs and features need compatible versions of OnlyRemote and OnlySwitch.

### Only Control

The Controls page in Only Control is a customizable grid. Choose **Edit Controls** to add modules from the gallery, reorder them, change their size, or remove them. Modules cover switches, Shortcuts, Evolutions, media players, Sound Mixer, brightness, system status, and Codex or Claude usage.

### Only Widget

Only Widget can be configured with supported built-in switches and buttons and placed on the desktop or in Notification Center. Clicking a widget triggers the corresponding control. Evolution is supported in widgets.

<img width="370" alt="Only Widget" src="https://github.com/jacklandrin/OnlySwitch/assets/3782279/0c1be202-9e5f-41dd-b62d-52d5a7147139">

### Screen Test & Clean

Screen Test opens a full-screen solid-color view for checking dead pixels or cleaning the display. Use the left and right arrow keys to cycle through black, white, red, green, and blue.

## Known limitations and troubleshooting

### OnlySwitch crash reports

OnlySwitch starts watching for new crash reports the first time you open the updated app. On later launches, it shows a notice for the newest report it has not already handled. If macOS is still writing the report when you reopen OnlySwitch, a later launch can still find it. Select **Show in Finder** to find the `.ips` file if you want to attach it to a bug report. OnlySwitch does not upload the file.

If there is no notice, open **Console → Crash Reports** and look for **OnlySwitch**. This also works for older reports or when OnlySwitch cannot finish launching.

### OnlySwitch icon missing from the menu bar

OnlySwitch is accessed through its menu-bar icon. On macOS 26.2, the app can appear not to open when it is disabled in the system menu-bar settings.

1. Open **System Settings → Menu Bar**.
2. Find **OnlySwitch** and enable it.
3. Click the OnlySwitch icon in the menu bar.

If the icon is still missing, other items may be using all available space. Remove or hide some items. If you use OnlySwitch's collapsing feature, also review [Hide Menu Bar Icons](#hide-menu-bar-icons). If the issue continues, add your macOS version, OnlySwitch version, and menu-bar setting to [issue #188](https://github.com/jacklandrin/OnlySwitch/issues/188).

### Hide Menu Bar Icons

When enabled, items to the left of the divider (arrow) icon are hidden. Hold Command and drag menu-bar icons to configure the hidden section. Settings let you disable the feature or change its auto-hide interval. If the date becomes truncated, choose **System Settings → Control Center → Clock Options → Show date → Always**. The switch can also be controlled by right-clicking its icons.

![](https://github.com/jacklandrin/OnlySwitch/assets/3782279/fdda284e-929f-400e-aba5-9c628f065de6)

On macOS 15 or later, turn on **Show hidden icons in a second row** on this feature's settings page. It requires Accessibility permission and shows app icons by default. Right-click the divider or turn on the Hide Menu Bar Icons switch to collapse the icons on the left. Click the divider to open or close the second row, which lists collapsed third-party icons that can be identified uniquely. The second row stays open after you choose an icon, so you can use several in a row. Left-clicking a third-party icon with an ordinary menu shows a rebuilt copy of that menu below the icon and passes your choice to the app. Otherwise, choosing an icon opens its original menu, temporarily expanding the menu bar when necessary, and collapses the bar again once the menu has closed. If OnlySwitch cannot confirm that, the icons stay expanded until you collapse them. Popovers and panels are moved below the icon where the app allows it. If a menu cannot be rebuilt exactly, and for right-clicks and system icons, the original menu opens in its usual system position. Click elsewhere or on the divider to close the row. Once you have used an icon, Esc goes to its popup instead of the row. Or right-click the main OnlySwitch icon to expand all icons. On macOS 27, the second row also lists collapsed system icons such as Sound and Wi-Fi.

The optional **Use original menu bar icons** setting requires Screen Recording permission. After turning it on, expand and collapse the icons once to capture them. macOS 27 uses snapshots taken before collapsing; on macOS 15 and 26, icons with their own windows refresh while the row is open; refreshing pauses after the menu bar is temporarily expanded for an icon and resumes when you reopen the row. App icons are shown when a capture is not possible. Images are kept in memory only.

Click the pencil in the second row to change the order of its icons. The order is saved on this Mac and affects only the second row; **Reset Layout** restores the menu-bar order.

On macOS 27 or later, OnlySwitch uses the system's native menu-bar visibility mechanism. The first collapse requests Accessibility permission so OnlySwitch can keep icons to the right of its divider visible. If permission is denied or a macOS update makes the integration unavailable, the menu bar remains unchanged and the switch stays off.

This macOS 27 integration relies on a private API, is not suitable for Mac App Store distribution, and may stop working after a macOS update. While active, macOS also hides Now Playing and may hide Camera, AirDrop, Focus, and Timer; OnlySwitch cannot exempt these system-level items.

On macOS 27, if the system repeatedly cannot confirm that the main icon and divider are still in the menu bar after collapsing, OnlySwitch expands the icons and pauses automatic hiding. Collapse them manually to resume.

For development testing on macOS 27, run the signed build from `/Applications`, not Xcode's `DerivedData` directory. The system visibility matcher may fail to recognize a DerivedData-launched app and hide OnlySwitch's icons. Quit the Xcode-run instance before launching the Applications copy.

If both OnlySwitch icons disappear after Command-dragging the divider, re-enable OnlySwitch under **System Settings → Menu Bar → Allow in the Menu Bar**. macOS 27 can disable the entire app when an older, non-removable status item is dragged; current builds mark both OnlySwitch items as removable to prevent this.

### Hide notch

Hide notch appears only on the built-in display of M1 Pro/Max MacBook Pro models. It draws a black strip behind the menu bar instead of changing your wallpaper, so it works with any wallpaper, including dynamic and video wallpapers, on every Space. Debug builds also show it on displays without a notch. While the strip is shown, OnlySwitch turns off macOS's "Show menu bar background" setting, since it would cover the strip, and turns it back on afterwards.

<p align="center">
  <img alt="Hide notch" src="https://github.com/jacklandrin/OnlySwitch/assets/3782279/efddd8d3-edfe-4497-bea0-5051d27625ca" width="60%" />
</p>

### Low Power Mode

Low Power Mode uses commands that require root access. OnlySwitch asks for initial authorization to install or authorize its privileged helper; subsequent toggles do not prompt again while that authorization remains valid.

### AirPods detection

OnlySwitch uses `classOfDevice` value `2360344` to identify AirPods Pro. Other AirPods generations may report a different value. Reports from AirPods 1–3 owners are welcome; battery-value count may be a possible fallback.

### Radio Player

Radio Player supports M3U and AAC streams. If it crashes, include the crash log and stream URL in your report. Disabling Radio hides its switch and unregisters it from Now Playing, though macOS may introduce a short delay. Radio lists can be exported and imported.

### Widget language after updating

After updating from version 2.5.0, you may need to reset the app language. If widgets do not follow the selected language, quit the Only Widget process so it reloads the setting.

## Development

Start with [ARCHITECTURE.md](ARCHITECTURE.md), the source of truth for project boundaries and engineering constraints.

- `OnlySwitch/` is the main macOS menu-bar app and owns app-specific UI, persistence, audio, and system integrations.
- `OnlyWidget/` is the widget extension and uses extension-safe shared models and effects.
- `OnlySwitchRemote/` is the remote-control app and shares protocol contracts without importing main-app implementation details.
- `Modules/` is the primary Swift Package boundary for features, domain models, networking, remote transport, and shared utilities.
- `OpenClaw/` contains the deeplink-based natural-language integration and its setup documentation.
- `StreamDeck/` contains the Elgato plugin, its tests, and setup documentation.

The app follows The Composable Architecture and uses injected dependencies for effects. Keep business logic out of SwiftUI views, preserve Swift 6 concurrency safety, and treat shell commands, Apple Events, keychain access, networking, system settings, and user permissions as explicit, testable boundaries.

## Community and contributions

Join the [Telegram group](https://t.me/OnlySwitchforMac) or [Discord server](https://discord.gg/UzSNpYdPZj).

Pull requests are welcome, especially for bug fixes and additional translations. If you have another idea, open an issue or send the maintainer an email.

### Supported languages

English, Simplified Chinese, Traditional Chinese, German, Croatian, Turkish, Polish, Filipino, Dutch, Italian, Russian, Spanish, Japanese, Somali, Korean, French, Ukrainian, Slovak, Portuguese (BR), and Czech.

### Donate

If OnlySwitch is useful to you, [support its development with a donation](https://www.paypal.com/donate/?hosted_button_id=V3NDUXWZ6GVYG).

### Press and mentions

| | | | |
|---|---|---|:---|
| [itopnews.de](https://www.itopnews.de/?s=OnlySwitch) | [Ifun.de](https://www.ifun.de/suche/OnlySwitch) | [appgefahren.de](https://www.appgefahren.de/onlyswitch-kleines-tool-mit-wichtigen-aktionen-fuer-die-mac-menueleiste-312135.html) | [CASCHYS BLOG](https://stadt-bremerhaven.de/only-switch-fuer-macos-schnellzugriff-auf-einige-systemoptionen/) |
| [softpedia](https://mac.softpedia.com/get/System-Utilities/OnlySwitch.shtml) | [macupdate](https://www.macupdate.com/app/mac/63719/onlyswitch) | [v1tx](https://www.v1tx.com/post/onlyswitch/) | [OSCHINA](https://www.oschina.net/p/onlyswitch) |
| [Macken](https://www.macken.xyz/2021/12/gratis-ar-gott-alla-installningar-pa-ett-stalle-onlyswitch/) | [AAPL Ch](https://applech2.com/archives/20220111-onlyswitch-all-in-one-status-bar-button-for-mac.html) | [appsofter](https://appsofter.com/download/1265.html) | [lifehacker.ru](https://lifehacker.ru/onlyswitch) |
| [appletechnikblog](https://appletechnikblog.com/de/2022/02/25/app-tipp-der-woche-only-switch-fuer-die-menueleiste-auf-dem-mac/) | [All-in-One person](https://en.blog.themarfa.name/how-to-quickly-manage-macos-system-settings/) | [Mac Gadget](https://www.macgadget.de/News/2022/03/24/OnlySwitch-Schnellzugriff-auf-viele-Systemfunktionen-per-Mac-Menueleiste) | [MaxiApple](https://www.maxiapple.com/2022/05/onlyswitch-macos-mac-gratuit.html) |
| [insmac](https://insmac.org/macosx/5018-onlyswitch.html) | [tchgdns](https://tchgdns.de/onlyswitch-macos-open-source/) | [insmac](https://insmac.org/macosx/5018-onlyswitch.html) | [macbff](https://macbff.com/onlyswitch-2-3-1/) |
| [korben](https://korben.info/controler-macos-onlyswitch.html) | [macg](https://www.macg.co/logiciels/2023/03/onlyswitch-ajoute-une-pelletee-de-raccourcis-pratiques-votre-barre-des-menus-135357) | [korben](https://korben.info/controler-macos-onlyswitch.html) | [AlternativeTo](https://alternativeto.net/software/only-switch) |
| [macsoft.jp](https://macsoft.jp/onlyswitch/) | [macgeneration](https://www.macg.co/logiciels/2023/03/onlyswitch-ajoute-une-pelletee-de-raccourcis-pratiques-votre-barre-des-menus-135357) | [hdwh.de](https://hdwh.de/onlyswitch-vereinfacht-eure-routinearbeit-mit-praktischen-schaltern/) | [MacKed](https://macked.app/onlyswitch.html) |
| [Mac Torrents](https://www.tntmactorrent.net/onlyswitch-for-mac-free-download/) | [PCtipp](https://www.pctipp.ch/praxis/mac/mac-tipp-onlyswitch-2-2892320.html) | [lifehacker](https://lifehacker.com/tech/change-hidden-mac-settings-with-onlyswitch) | [PHAPLUAT](https://kynguyenso.plo.vn/su-dung-onlyswitch-de-tuy-chinh-tat-ca-cai-dat-may-mac-nhanh-hon-post776151.html) |
| [Techgedöns](https://tchgdns.de/onlyswitch-menueleisten-multitool-bekommt-widgets-fuer-den-mac-desktop/) | [MacVince](https://www.youtube.com/watch?v=ARfBLKzRQY4&t=41s) | [onmymenubar](https://onmymenubar.app/onlyswitch/) | |

### Contributors

#### Translation

| Language | Contributor | Language | Contributor |
|---|---|:---|:---|
| German | @C0d3Br3aker | Italian | @bellaposa |
| Croatian | @milotype | Russian | @kirillyakopov |
| Turkish | @berkbatuhans | Spanish | @kant |
| Polish | @kpacholak | Japanese | @ShogoKoyama |
| Dutch | Alex | Somali | @abdorizak |
| Filipino | Rosel | Korean | @iosdevted |
| French | @BtKent and Ange Lefrère | Ukrainian | @andryua |
| Slovak | @Svec-Tomas | Portuguese (BR) | @EvertonCa |
| Czech | @ForksApps | | |

Additional thanks to:

- @wrngwrld for the Radio Player volume slider.
- @kant for syntax fixes.
- @Ryderwe for Authenticator.
- @lou1s19 for Claude models in Only Agent, Sound Mixer, and external-monitor dimming.
- @oecer for settings backup.
- @jperla for TrustedRouter support.
- @al-global-tech for MartLLM support.
- @Lookoff-AIMLAPI and @afzalsag for AI/ML API support.
- @y-u-s-u-f for fixing the Low Power Mode status on Macs with High Power Mode.

## Acknowledgements

- Night Shift refers to [Nocturnal](https://github.com/joshjon/nocturnal).
- [LaunchAtLogin](https://github.com/sindresorhus/LaunchAtLogin).
- AirPods Battery refers to [AirPods Battery Monitor For Mac OS](https://github.com/mohamed-arradi/AirpodsBattery-Monitor-For-Mac).
- Dynamic-wallpaper processing refers to [this article](https://itnext.io/macos-mojave-dynamic-wallpaper-fd26b0698223) and [wallpapper](https://github.com/mczachurski/wallpapper).
- [AlertToast](https://github.com/elai950/AlertToast).
- [Alamofire](https://github.com/Alamofire/Alamofire).
- Sounds from [Mixkit](https://mixkit.co) and [Pixabay](https://pixabay.com).
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts).
- Apple Music and Spotify switches refer to [SpotMenu](https://github.com/kmikiy/SpotMenu).
- The Hide Menu Bar Icons concept comes from [Hidden](https://github.com/dwarvesf/hidden).
- FKey refers to [Fluor](https://github.com/Pyroh/Fluor).
- Hide Windows refers to [Later](https://github.com/alyssaxuu/later).
- [The Composable Architecture](https://github.com/pointfreeco/swift-composable-architecture).
- [Sparkle](https://github.com/sparkle-project/Sparkle).
- True Tone refers to [Shifty](https://github.com/thompsonate/Shifty).
- [swift-markdown-ui](https://github.com/gonzalezreal/swift-markdown-ui).
- Key Light refers to [mac-brightnessctl](https://github.com/rakalex/mac-brightnessctl).
- [AIProxySwift](https://github.com/lzell/AIProxySwift).
- [ollama-swift](https://github.com/mattt/ollama-swift).
- [CodexKit](https://github.com/timazed/CodexKit).
- The Codex Usage experience was inspired by [CodexBar](https://github.com/steipete/CodexBar).

## License

OnlySwitch is available under the MIT License.
