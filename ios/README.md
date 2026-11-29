# Lumen: an iPhone app for WLED

A native SwiftUI app for lights running [WLED](https://kno.wled.ge).
It talks to your lights directly over your Wi-Fi. No account or cloud is involved.

## What's inside

**Home**
- Every light on one screen, each with live colour, power and a brightness slider.
- "All on" and "All off" buttons.
- Groups, so you can switch several lights together.

**Control**
- Big power button and brightness slider.
- A live LED preview showing what the strip is doing right now, including 2D matrices.
- Colour wheel with:
  - 3 colour slots
  - colour level, white channel and white-temperature sliders
  - hex entry, the iOS colour picker and paste-from-clipboard
  - favourite and recent colours, plus whites from candle to cool daylight
  - colour harmonies (complementary, triadic and more)
  - fine RGB sliders
- Effect tuning. The app reads WLED's own effect info, so each effect shows exactly the sliders and options it supports, with the right names.
- Palette picker with real gradient previews.
- Segment targeting: choose which segments your changes apply to.
- Transition time, sleep timer (duration, mode, target brightness), sync send/receive, and release of live override.

**Effects**
- Search, plus filters for favourites, 1D, 2D, audio-reactive and palette effects.
- Grid or list layout, sorting, and a shuffle button.
- A palette browser with favourites.

**Presets**
- One-tap presets with emoji labels.
- Save, rename, replace or delete presets on the light itself.

**Playlists**
- Full editor: order, how long each preset stays, fade time, shuffle, repeat count and an end preset.
- "Next" button while a playlist is running.

**Segments**
- A map of where each segment sits on the strip.
- Add, delete, split evenly, or reset to one segment.
- Per segment: name, on/off, brightness, start and stop, grouping, spacing, offset, reverse and mirror. On matrices you also get rows, vertical flip and transpose, 1D-to-2D mapping, sound simulation, effect, palette and colours.

**Light details**
- Version, LED count, power estimate, FPS, Wi-Fi signal, uptime, memory and storage.
- One-tap access to WLED's own settings pages (Wi-Fi, LED pins, 2D, sync, time, usermods, firmware update).
- Restart.

**iPhone extras**
- Home Screen widgets (small, medium, large) with power, brightness and preset buttons.
- Lock Screen widgets.
- A Control Center toggle.
- Siri and Shortcuts actions: toggle, brightness, colour, preset, sleep timer.

**Creative tools**
- **Music mode.** Your iPhone's microphone drives the light. It can feed WLED's own
  sound-reactive effects (no microphone needed on the light), or make any light pulse to the
  beat. Includes a live 16-band visualiser.
- **Camera colour.** Aim at anything and copy its colour, or let the lights follow the camera live.
- **Palette studio.** Build a gradient, or pull the colours out of a photo, then save it to the
  light as a custom palette.
- **Scenes.** Save the look of several lights and bring it all back with one tap.
- **Copy look.** Send one light's effect and colours to your other lights.
- **Sleep timer countdown** on the Lock Screen and in the Dynamic Island.
- **Backups.** Save presets and settings to the Files app, and restore presets later.
- **Whole-network scan** for lights that auto-discovery misses.
- **Home Screen shortcuts** (long-press the app icon), shake for a random effect, and a
  favourite-effects row on the Control screen.

**Settings**
- Light/dark theme.
- Accent colour, including "Follow light", which tints the app with your light's colour.
- Ambient glow, haptics, slider update rate, effect defaults, keep screen awake, and more.

**Demo light**
- A pretend light built into the app, so you can try every screen without hardware.

## Install it on your iPhone (step by step)

You need a Mac with **Xcode 16 or newer** (free from the Mac App Store) and a USB cable for your iPhone.

1. **Get the code onto your Mac.** On GitHub, open this repository, switch to the branch
   `claude/ecstatic-brahmagupta-6y9a0n`, click **Code → Download ZIP**, then unzip it.
   (Or `git clone` it, if you use git.)
2. **Open the project.** In the unzipped folder, open `ios`, then double-click **`Lumen.xcodeproj`**.
   Xcode opens.
3. **Sign in to Xcode once.** Go to **Xcode → Settings → Accounts**, click **+**, choose
   **Apple ID** and sign in. A free Apple ID is fine.
4. **Choose your team.** In the left sidebar, click the blue **Lumen** project icon.
   Under **Targets**, click **Lumen**, then the **Signing & Capabilities** tab.
   Next to **Team**, choose your name (Personal Team).
   **Do the same for the second target, `LumenWidgets`.**
5. **Plug in your iPhone** and unlock it. If it asks "Trust this computer?", tap **Trust**.
6. **Pick your iPhone** in the device menu at the top of the Xcode window (next to the ▶ button).
7. **Turn on Developer Mode** (first time only): on the iPhone, open **Settings → Privacy & Security
   → Developer Mode**, switch it on, and let the phone restart.
8. **Press ▶ (Run).** The first build takes a minute or two.
9. **Trust the app** (first time only): if the iPhone says "Untrusted Developer", open **Settings →
   General → VPN & Device Management**, tap your Apple ID, then tap **Trust**.
10. **Open Lumen.** When it asks to find devices on your local network, tap **Allow**. This is how
    it finds your lights.

That's it. The app finds your WLED lights automatically, or you can add one by its IP address.

### Good to know

- **Free Apple ID:** apps you install this way stop opening after **7 days**. Just plug in your
  phone and press ▶ again to refresh it. Your lights and settings are kept.
  A paid Apple Developer account ($99/year) makes it last a year.
- **"Bundle identifier is not available":** open `ios/Config/Base.xcconfig` and change
  `LUMEN_BUNDLE_PREFIX` to something unique, like `com.yourname`. Then press ▶ again.
- **Widgets:** long-press your Home Screen → **Edit** → **Add Widget** → search for **Lumen**.
  Long-press a placed widget → **Edit Widget** to choose which light it controls.
- **Control Center:** open Control Center → tap **+** → **Add a Control** → search for **Lumen**.
- **Siri:** try "Toggle my lights in Lumen", or find Lumen's actions in the Shortcuts app.

## How it's built

```
ios/
├── Lumen.xcodeproj          Xcode project (uses Xcode 16 "synced folders")
├── Config/                  Info.plists, entitlements, bundle ID prefix
├── Shared/                  Used by both the app and the widgets
│   ├── WLEDModels.swift       WLED JSON API types (decoded leniently across firmware versions)
│   ├── WLEDClient.swift       HTTP client for /json, /json/state, /presets.json, …
│   ├── DemoTransport.swift    The built-in demo light
│   ├── EffectMetadata.swift   Parses /json/fxdata and palette gradients (/json/palx)
│   ├── LumenIntents.swift     Siri / Shortcuts / widget / Control Center actions
│   └── …
├── Lumen/                   The app
│   ├── Core/                  Device controller, WebSocket, Bonjour discovery, settings
│   ├── Components/            Sliders, colour wheel, live LED preview, cards
│   └── Views/                 Home, Control, Effects, Presets, Segments, Device, Settings
└── LumenWidgets/            Widgets and the Control Center toggle
```

- Live updates use WLED's WebSocket (`/ws`), with HTTP polling as a fallback.
- Slider changes are sent at most every 80 ms while dragging (adjustable in Settings), so older
  ESP8266 boards aren't flooded.
- Lights are found with Bonjour (`_wled._tcp`) and through WLED's own node list.

The GitHub workflow in `.github/workflows/ios.yml` builds the app on a cloud Mac for every change
and saves simulator screenshots as a downloadable artifact.
