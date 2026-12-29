# Carnyx Light: app design

Date: December 29, 2026. Status: approved, version 1.0 built.

## Why

The ASUS ROG Carnyx microphone has no settings app for macOS. The goal is full control of its lighting from a Mac: a cycle of two or three chosen colors, and lighting that reacts to the voice.

## What the app does

A menu bar icon opens a panel:

```
🎙  ROG Carnyx               connected
──────────────────────────────
 ○ Built-in effect
 ○ Solid color    [■]
 ○ Color cycle    [■] [■] [■] [+]
     Speed        ▬▬▬●▬▬▬▬
     Zones        together / apart
 ● Voice          quiet [■]  loud [■]
     Sensitivity  ▬▬▬▬▬●▬▬
──────────────────────────────
 Brightness       ▬▬▬▬▬▬●▬
 ☑ Launch at login             Quit
```

- **Built-in effect.** The microphone runs its own lighting and the app sends nothing.
- **Solid color.** Both zones show the chosen color.
- **Color cycle.** Two to five colors fade into each other in a loop. In "apart" mode the second zone is half a cycle behind the first.
- **Voice.** The color moves smoothly from "quiet" to "loud" as the voice gets louder. Both zones change together. By default the lighting is almost dark in silence so that flashes stand out (the owner's request).
- **Brightness.** Applies to every mode except the built-in effect.

## Behavior

- The built-in effect is selected on first launch, so the lighting does not change by itself.
- The app remembers its settings and applies them when the microphone is connected and after sleep.
- On quit the microphone returns to the built-in effect. If the app crashes, relaunching it or replugging the cable brings the effect back.
- If the microphone is disconnected, the panel says so and the settings stay available.
- macOS asks for microphone access the first time Voice mode is turned on. If access is denied, the panel shows the reason and a button that opens the settings.
- The app listens to the Carnyx itself, even if another microphone is selected in the system, and only in Voice mode. Sound is never saved or sent anywhere.

## Not in this version

- An equalizer, a low-cut filter or other sound settings.
- Saving a color to the microphone's memory.
- Support for other devices, or an App Store release.

The app sends no commands to the closed ASUS channel (report 0xCC). The Carnyx lighting commands match the format of the HID LampArray standard, but the device is marked with the ASUS page 0xFF59 instead of the standard 0x59.

## Options

1. **OpenRGB with the effects plugin.** Ready-made but bulky. We tried it and it did not find the microphone. The Mac build also lacks the description needed for microphone access.
2. **Mac Dynamic Lighting.** Simple, but it has no custom effects and no reaction to the voice.
3. **Our own app.** We have to write it, but it has exactly the modes we need. **Chosen.**

## How it is built

The app uses Swift and SwiftUI with no third-party libraries. It has four parts:

- **Microphone connection.** Finds device 0b05:1a80, watches for it being connected, and sends colors and the command that restores the built-in effect.
- **Effects.** Calculate the colors of the two zones from time and loudness. They do not depend on the device, so they are tested automatically.
- **Voice level.** Reads sound from the Carnyx and smooths the level: fast rise, slow fall. Removes the constant signal offset and hum below 120 Hz, and tells room noise from speech.
- **Panel.** Shows the settings and saves them.

The lighting updates 30 times a second. The microphone accepts at most one update every 30 ms.

## Already checked on the microphone

- Showing one color on both zones and returning to the built-in effect.
- The microphone reports two zones, each with full RGB and brightness.
- Different colors on the two zones at once: zone 0 on top, zone 1 at the bottom.
- Reaction to the voice in Voice mode.

## Not checked yet

- Restoring the lighting after the cable is replugged and after sleep.
- Smoothness at 30 updates a second.
- Reaction to the voice during a call in another app. macOS lets several apps listen to a microphone at once, but this needs a real check.

## How we will know it is done

- Automated tests pass for the microphone commands, color changes and level smoothing.
- On the real microphone, all four modes work, the effect returns on quit, and the lighting is restored after replugging and sleep. The owner confirms the colors, because software cannot see them.

## Decisions made on the owner's behalf

- The name Carnyx Light.
- Up to five colors in the cycle, and both zones together in Voice mode.
- The app is built on this Mac and signed locally, without an Apple certificate. After a rebuild macOS may ask for microphone access again.
- The minimum version is macOS 15.

---

# Version 2: any LampArray device

Approved December 29, 2026. Replaces everything above about a single device and two zones.

## What the owner wants

There must be no list of models. Any device that supports LampArray is recognized and appears in the list by itself, and each one can have its own lighting.

## Decisions

- **Recognition by structure.** The app reads each device's HID description and looks for LampArray reports in it. The device itself supplies the report numbers, sizes, lamp count, lamp positions and update rate. On the standard page 0x59 the basic reports are enough; on vendor pages (0xFF00 and above) the full set is required.
- **Separate settings for each device.** The key is the vendor, model and serial number. Settings are kept after the device is disconnected. Version 1 settings move to the Carnyx.
- **New devices are left alone.** The app only lists them, and opens a device when the owner chooses a mode.
- **"Wave" instead of "apart".** Colors run along the longest side of the device. On the Carnyx the result is the same as before.
- **The microphone for Voice mode can be chosen.** The automatic choice is a microphone that is itself in the device list, otherwise the system one.
- **A separate queue for each device,** so that a slow one does not hold up the others.

## Options

1. OpenRGB as a base: supports many closed protocols, but did not find the Carnyx and needs a separate program. Rejected.
2. A list of models: rejected by the owner.
3. Recognition by structure. **Chosen.**

## Checked

- On the Carnyx: recognition, voice, color cycle together and as a wave, return of the built-in effect.
- On a simulation using real descriptions: the Microsoft reference, an Acer keyboard (101 lamps), a Lenovo monitor.

## Known limits

- Devices with closed commands will not appear.
- Some devices may need a vendor command to turn this kind of control on first.
- Devices whose lighting interface macOS does not attach its HID driver to are not visible yet.
- Two identical devices without serial numbers differ only by the order in which they were connected.

## Additions

- 2.0.2: our own panel window instead of the standard one, which did not shrink.
- 2.1: a segmented level meter that shows the instantaneous level.
- 2.2: "Lighting off" mode. When the app quits, the device returns to its built-in effect.
- 2.3: the interface is in English.
