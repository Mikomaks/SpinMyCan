# The dashboard: themes, your own layout, warnings

## Colours

**Settings → Screens on the dash → Colour**, or *Colour* in the quick menu (OK twice): red, blue,
amber, violet, black and white, each in a dark and a light version. Amber has no white and no blue
light, so the eyes stay used to the dark; black and white has the highest contrast.

Colours that carry a meaning never change with the theme: blue is left lean, red is right lean or
a warning, green is good.

## My dash

A screen you put together yourself: **Settings → Screens on the dash → Put together your own
dash**. The grid is 4 × 3. Tap a tile in the list to add it, drag it on the preview to move it
(two tiles of the same size change places), tap it to change its size or remove it. Every change
shows on the motorcycle at once. Tiles marked *CAN board* stay empty without the board.

For developers: a tile is a case of `DashTile.Kind` with its allowed sizes, and a drawing in
`FrameRenderer.draw(_ t: DashTile, in:)` (`SpinMyCan/CustomLayout.swift`).

## The ghost on segments

While you ride a saved segment, a band shows the difference to your best run in seconds, the
predicted finishing time and a track with two dots: white is you, hollow is your best run.

## Warnings

A banner comes up on any screen, also when phone notifications are muted. Each warning shows once
and again only after its cause has gone away and come back.

| Warning | When | Needs |
|---|---|---|
| Engine overheating | coolant from 115 °C (in a traffic jam 106 °C is normal on this bike) | CAN board |
| Possible ice | air at 3 °C or below, while riding | – (better with the board) |
| New fault code | a code that was not there before | CAN board, *raw frame recording* on |
| Low tyre pressure | below your limit | tyre sensors |
| Phone battery | 15 % and not charging | – |

## Fall detection (experimental, off by default)

The motorcycle's own lean sensor says it lies on its side (62° or more for 1.5 s) within 10 s of
riding, at low speed. Then you have 30 seconds to answer **I'm fine** on the phone or with **OK** on
the handlebar; riding on also calls it off. After that the phone sounds a siren, even when muted,
and shows the place with buttons to call 112 or text your contact.

> [!WARNING]
> It does **not** call for help by itself — iOS lets no app do that. It has been tested on made-up
> data only, never in a real fall. Do not rely on it.

## Tyre sensors (not tried with real ones yet)

The app listens to two common kinds of Bluetooth valve caps; they need no pairing.

| | Names | Data |
|---|---|---|
| A | ZEEPIN, TP630, "TPMS1_…" | 18 bytes, service `FBB0` |
| B | SYTPMS, "BR" | 7 bytes, service `27A5`, absolute pressure |

Formats as published by [ra6070/BLE-TPMS](https://github.com/ra6070/BLE-TPMS) and
[andi38/TPMS](https://github.com/andi38/TPMS). If yours is not recognised, open an issue with a
screenshot of its advertisement from a BLE scanner app.
