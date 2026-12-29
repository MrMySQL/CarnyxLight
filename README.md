# Carnyx Light

Carnyx Light is a macOS menu bar app for controlling the RGB lighting on the ASUS ROG Carnyx microphone and other USB HID LampArray devices, the standard used by Windows Dynamic Lighting.

**[Download for macOS](https://github.com/MrMySQL/CarnyxLight/releases/latest)** · macOS 15 or later · Apple Silicon and Intel

## Lighting controls

- **Voice** blends between quiet and loud colors as you speak. Pick a microphone and adjust the sensitivity in the menu bar panel. Audio is processed locally and never saved or sent.
- **Color cycle** fades through two to five colors, with a choice of synchronized lighting or a wave across the lamps.
- **Solid color**, **Built-in effect**, and **Lighting off** are also available. The app remembers the settings for each device.

| Voice mode | Color cycle |
| --- | --- |
| <img src="docs/media/voice-mode.png" width="300" alt="Carnyx Light panel showing quiet and loud voice colors, microphone selection, and the voice level meter"> | <img src="docs/media/color-cycle.png" width="300" alt="Carnyx Light panel showing color swatches, cycle speed, and together or wave controls"> |

### ROG Carnyx demo

<img src="docs/media/carnyx-light-demo.gif" width="240" alt="Animated demo of the RGB lighting on a white ROG Carnyx microphone">

## Getting started

1. Download `CarnyxLight-macOS.zip` from the [latest release](https://github.com/MrMySQL/CarnyxLight/releases/latest), unzip it, and move **Carnyx Light.app** to Applications.
2. Open the app, connect your device, and click the microphone icon in the menu bar to select a lighting mode.
3. If prompted, grant Input Monitoring to control the device or Microphone access to use Voice mode.

## Build from source

With Xcode installed, run the tests and build the app from the repository root.

```sh
swift test
scripts/build-app.sh
```

Open `build/Carnyx Light.app`. The [GitHub Actions workflow](.github/workflows/build.yml) tests the project, builds a universal macOS ZIP, and publishes releases for version tags.
