<p align="center">
  <img src="docs/media/classic.gif" width="864" alt="SpinMyCan dashboard on the motorcycle display — animation">
</p>

<h1 align="center">SpinMyCan</h1>

<p align="center">
  <b>Your own dashboard on the Suzuki GSX-S1000GX color TFT — straight from your iPhone.</b><br>
  Lean angle, speed, navigation, music, ride recording… and with the optional CAN board also
  RPM, gear, riding and suspension modes, temperatures and odometer right from the bike's bus.
</p>

<p align="center">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white">
  <img alt="iOS 26" src="https://img.shields.io/badge/iOS-26-000000?logo=apple&logoColor=white">
  <img alt="ESP32-S3" src="https://img.shields.io/badge/ESP32--S3-CAN%20%E2%86%92%20BLE-E7352C?logo=espressif&logoColor=white">
  <img alt="GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue">
  <img alt="CAN board optional" src="https://img.shields.io/badge/CAN%20board-optional-2ea44f">
    <a href="https://github.com/Mikomaks/SpinMyCan/releases"><img alt="Version" src="https://img.shields.io/github/v/release/Mikomaks/SpinMyCan"></a>
</p>

<p align="center"><a href="README.pl.md">🇵🇱 Polska wersja</a></p>

> [!NOTE]
> An independent hobby project — **not affiliated with Robert Bosch GmbH (mySPIN) or Suzuki**,
> and not endorsed by them. Their names are used only to describe what the project works with.
> All images in this README are rendered by the app from **demo data**.
> The app's user interface and code comments are in Polish.

---

## 📱 Just your phone is enough

**The CAN board is an add-on, not a requirement.** Without it the app is fully featured: speed
comes from GPS, lean angle and g-force from the phone's sensors in the handlebar mount (with
calibration), and everything else — navigation, music, ride recording, video, the snake game — the app
does on its own. The board adds what the phone can't know: RPM, gear, throttle, modes,
temperatures, suspension, odometer and the exact lean angle from the bike's own IMU.

| Phone only | Phone + CAN board |
|:---:|:---:|
| <img src="docs/media/still_classic_phone.png" width="420"> | <img src="docs/media/still_classic_can.png" width="420"> |
| GPS speed, lean from the phone, music | + gear, RPM, throttle, mode B / TC 3 / suspension M, coolant, odometer, suspension travel |

## ✨ Features

- **11 dashboard screens** switched with the handlebar joystick (you set the order in the app)
- **Lean angle** live with left / right records, g-force, heading, altitude, weather
- **Navigation** on Apple Maps data: turn arrows, stops on the way, automatic rerouting, avoiding
  motorways and tolls; send a destination from Maps with "Share"
- **GPX**: follow a track from a file (and get guided back when you leave it), export your rides
- **Music**: cover art, progress and a *Disco* screen with lyrics; joystick controls
- **Rides** record automatically once connected to the bike — GPS, lean, gear, RPM and songs;
  a ride library with search, map playback, CSV / GPX export, backup to iCloud Drive
- **Season statistics**: kilometres by month, records, a map where the roads you ride most glow
  brightest, and a poster of the year; every corner of a ride with its lean and speed; two rides
  compared side by side
- **Ride poster** for an Instagram story / post — configurable, with gears and the "ride's song"
- **Video**: your own videos on the dash (they keep playing with the phone locked)
- **CAN Terminal** — raw bus frames with live decoding
- **Phone notifications** on the dash (experimental, needs the board): calls and messages in a
  glass banner, OK opens the text ([how it works](docs/NOTIFICATIONS.md))
- **Quick menu**: press OK twice — theme, font, mute and more without touching the phone
- **Your own dash** from tiles on a grid, and five colour themes
- **Warnings** on the dash: hot engine, ice, a new fault code, phone battery; experimental
  fall detection ([details](docs/DASHBOARD.md))
- **Trouble codes**: read the stored codes and clear them (FI light) — the app checks the
  result itself ([how it works](docs/DIAGNOSTICS.md))
- **Game**: snake 🐍 with a high score (when parked, please)
- **Dynamic Island** and Lock Screen with speed and gear
- **Home-screen widget**: the last ride on a map, or the motorcycle's mileage (read by the CAN board)
- Light and dark theme (▲▼▲▼ joystick shortcut); two dashboard fonts: smooth rounded or a crisp
  pixel font rendered 1:1 with the display

## 🖼️ Screens

| | |
|:---:|:---:|
| <img src="docs/media/lean.gif" width="420"><br>**Lean angle** | <img src="docs/media/still_nav.png" width="420"><br>**Navigation + dashboard** |
| <img src="docs/media/still_disco.png" width="420"><br>**Disco** — cover art and lyrics | <img src="docs/media/still_nav_full.png" width="420"><br>**Full-screen navigation** |
| <img src="docs/media/still_classic_can_light.png" width="420"><br>**Light theme** for full sun | <img src="docs/media/still_perf.png" width="420"><br>**Performance** 0–100, ¼ mile |
| <img src="docs/media/still_snake.png" width="420"><br>**Snake** | <img src="docs/media/still_quick_menu.png" width="420"><br>**Quick menu** (OK twice) |
| <img src="docs/media/still_notification.png" width="420"><br>**Notification** | <img src="docs/media/still_notification_open.png" width="420"><br>**Notification opened** with OK |
| <img src="docs/media/still_custom.png" width="420"><br>**My dash** — put together by you | <img src="docs/media/still_themes.png" width="420"><br>**Colour themes** |
| <img src="docs/media/still_ghost.png" width="420"><br>**Ghost** of your best run on a segment | |

### 🟩 CAN Terminal

<p align="center"><img src="docs/media/hacker.gif" width="864" alt="CAN Terminal — scrolling frames"></p>

Frames from the bike's bus in `candump` style, changed bytes highlighted, decoded signals and
the stored fault code list on the right.

## 📲 The app

| Home | Ride | Poster | Settings |
|:---:|:---:|:---:|:---:|
| <img src="docs/media/app_main.jpg" width="200"> | <img src="docs/media/app_ride.jpg" width="200"> | <img src="docs/media/app_poster.jpg" width="200"> | <img src="docs/media/app_settings.jpg" width="200"> |

| Season | Your roads | Season poster | Corners |
|:---:|:---:|:---:|:---:|
| <img src="docs/media/app_stats.jpg" width="200"> | <img src="docs/media/app_roads.jpg" width="200"> | <img src="docs/media/app_season.jpg" width="200"> | <img src="docs/media/app_corners.jpg" width="200"> |

<p align="center"><img src="docs/media/app_widget.jpg" width="404" alt="Home-screen widget: the last ride"></p>

### Ride poster

<p align="center">
  <img src="docs/media/poster_story.jpg" height="520" alt="Ride poster — 9:16 story">
  &nbsp;
  <img src="docs/media/poster_post.jpg" height="420" alt="Ride poster — 4:5 post">
</p>

Map colored by speed, records, gears (bars or a pie chart with the time spent in each gear),
the song that played the longest and the ride's whole soundtrack. 9:16 story, 4:5 post or the
full-length poster.

## ⚙️ How it works

```mermaid
flowchart LR
    subgraph Motorcycle
        CAN["CAN bus<br/>(diagnostic connector)"]
        TFT["TFT display"]
        JOY["Joystick"]
    end
    BOARD["ESP32-S3 board<br/>(optional, listen-only)"]
    PHONE["iPhone<br/>SpinMyCan"]
    CAN -- "500 kbit/s" --> BOARD
    BOARD -- "Bluetooth LE<br/>30 packets/s" --> PHONE
    PHONE -- "WiFi: 864×320 JPEG frames" --> TFT
    JOY -- "buttons" --> PHONE
```

The phone draws every dashboard frame itself and sends it to the display as a finished image —
so the dash can look however you want. The handlebar joystick talks back to the phone and
switches screens, music, video and the game.

## 🔌 CAN board (optional)

A [Waveshare ESP32-S3-RS485-CAN](https://www.waveshare.com/) plugged into the bike's diagnostic
connector. By default it **only listens** to the bus and streams telemetry to the phone over
Bluetooth; it updates wirelessly from the app (signed images). Firmware in
`firmware/can-ble-bridge/`.

<details>
<summary><b>Decoded GSX-S1000GX signals</b> (full write-up in Polish: <code>tools/can/SYGNALY.md</code>)</summary>

| Signal | ID | Signal | ID |
|---|---|---|---|
| RPM, throttle, gear | `1A1` | Lean angle, coolant, clutch | `1A5` |
| Odometer, air temperature | `231` | Riding mode A / B / C | `331` |
| Traction control (per mode) | `335` | Load mode (SOLO / DUO…) | `1AD` |
| Damping H / M / S / U | `32D` | Suspension travel front / rear | `17D` |
| Wheel speeds | `19D` | Acceleration, 3 axes | `181` |
| Cruise control | `341` | Stored fault codes | `441` |

Every signal comes with a proof recording in `tools/can/dowody/`. For analysis there's
`tools/can/canlog.py` and a browser panel, `make can-panel` (live frames or a log, with the
GPS track on a map).
</details>

## ⚠️ Safety

- **Use at your own risk** — the software is provided "as is", without warranty ([LICENSE](LICENSE)).
- **Don't handle your phone while riding.** Watch the road, not the dash.
- The board only ever transmits on the bus when you **clear trouble codes** (or run the OBD
  test): parked only, engine off, one command at a time. Reading the codes only listens.
  Clearing a code **does not fix the fault** — if the warning light comes back, see a mechanic.
  Details: [docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md).
- Before plugging in, **check the pins with a multimeter** (the plug seen face-on is a mirror
  image of the socket), make sure the board and the bike share ground, and never short CAN-H
  to CAN-L — even a brief short can light up FI / E-SUS.
- Tampering with the electrical system may void the manufacturer's warranty.

## 🛠️ Building

<details>
<summary>iOS app and board</summary>

Requirements: macOS with Xcode 26, an iPhone on iOS 26, Python 3; PlatformIO for the board.

1. In Xcode set your own signing team for the `SpinMyCan`, `ride_widget` and `share_extension`
   targets, and your own identifiers (`com.mikomaks.spinmycan…`, `group.com.mikomaks.spinmycan`).
2. Simulator: `make sim-build`
3. Phone: `make install DEVICE_UDID=<UDID>` (UDID: `xcrun devicectl list devices`)
4. Board (optional): `make fw-key` (once — your own update signing key), then
   `make fw-flash` over USB, or `make fw-bundle` + `make install` (update from the app).
5. Spotify (optional): create an app at [developer.spotify.com](https://developer.spotify.com/dashboard),
   add the redirect URI `spinmycan://spotify-callback`, then paste its Client ID in the app under
   Settings → Spotify.

The built-in video for the "Video" screen is optional: `video/isle_of_man_tt.mp4` + `make video`
(ffmpeg) — or add your own videos in the app from Photos / Files.

The images in this README are made by the app itself: `README_SHOTS=1` in the simulator
(`SpinMyCan/ReadmeMedia.swift`), and `tools/readme_media.sh` turns them into animations.
</details>

## 📜 Interoperability and licenses

The display communication format was determined solely to make an independently created program
interoperate with a device its owner lawfully possesses (Art. 6 of Directive 2009/24/EC;
Art. 75(2) of the Polish Copyright Act). This repository contains no Bosch or Suzuki code or
assets. The CAN signals were read from our own motorcycle.

- Code: [GNU GPL v3](LICENSE) — Copyright (C) 2026 Mikołaj Wójcicki. Free software: you may use,
  study, change and share it, also commercially, as long as anything you distribute stays
  under GPL-3.0 with its source code.
- Monocraft font — © Idrees Hassan, SIL Open Font License 1.1 ([licenses/Monocraft-OFL.txt](licenses/Monocraft-OFL.txt))
