# Carnyx Light build plan

**Goal:** a macOS menu bar app that controls the lighting of the ASUS ROG Carnyx: solid color, color cycle, reaction to the voice, built-in effect.

**Structure:** the pure logic is in the `CarnyxCore` library and is covered by tests. The `CarnyxLight` program adds HID, sound and the panel. Swift, SwiftUI, IOKit, AVFoundation, no third-party libraries.

**Design:** `docs/2026-12-29-carnyx-light-design.md`. The work is done in order, in this same session. There is no Git repository, so we make no commits.

## General limits

- macOS 15 or later, Apple Silicon.
- Device 0b05:1a80. Only LampArray reports 4, 5 and 6. The closed report 0xCC is not touched.
- At most one update every 30 ms; we run at 30 frames a second.
- First launch: built-in effect. Quit: built-in effect.
- We listen to the microphone only in Voice mode, and only to the Carnyx itself.

## What to watch for

- Silence and infinitely low loudness must not produce NaN: the level is 0.
- The microphone is disconnected in the middle of an effect: the app does not crash and continues once it is connected.
- Damaged or old settings: the app starts with the defaults.
- The color cycle keeps at least two and at most five colors.
- Switching from Voice to another mode releases the microphone at once.

## Tasks

- [x] **0. Zone check.** A temporary program lights zone 0 red and zone 1 blue. The owner confirms what they see. The result decides whether the "Zones" setting is needed and which zone is where.
- [x] **1. Colors and commands.** `RGB(r,g,b: Double)` with `mixed(with:amount:)`, `scaled(by:)`, `bytes`. `LampPacket.control(autonomous:)`, `LampPacket.zones(_:_:)`. Tests compare exact bytes.
- [x] **2. Effects.** `Effects.cycle(colors:phase:)`, `Effects.frame(settings:time:level:) -> (RGB, RGB)?`; `nil` means the built-in effect. Tests: start, middle and closing of the loop, half-cycle zone shift, brightness.
- [x] **3. Loudness.** `SpeechFilter.loudness(_:)` removes offset and hum, `LevelFollower.update(rms:dt:sensitivity:) -> Double` stays within 0...1. Tests: silence, loud sound, fast rise, slow fall, NaN.
- [x] **4. Settings.** `LightSettings: Codable`, reading with a fallback. Tests: saving and reading, garbage, limits on the number of colors.
- [x] **5. Microphone connection.** `CarnyxDevice`: connecting, disconnecting, sending, restoring the effect. Checked on the device.
- [x] **6. Voice.** `VoiceMeter`: permission, capture from the Carnyx, level. Checked on the device.
- [x] **7. Panel and build.** Interface, launch at login, `scripts/build-app.sh`, the microphone access description in Info.plist.
- [ ] **8. Acceptance.** Four modes, quitting, replugging, sleep. The owner confirms the colors.
