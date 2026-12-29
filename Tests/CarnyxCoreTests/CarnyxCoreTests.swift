import Foundation
import Testing
@testable import CarnyxCore

let red = RGB(1, 0, 0), green = RGB(0, 1, 0), blue = RGB(0, 0, 1)

@Suite struct ColorTests {
    @Test func hsvPrimaries() {
        #expect(LampColor(hue: 0).rgb.bytes == [255, 0, 0])
        #expect(LampColor(hue: 1.0 / 3).rgb.bytes == [0, 255, 0])
        #expect(LampColor(hue: 2.0 / 3).rgb.bytes == [0, 0, 255])
        #expect(LampColor(hue: 1).rgb.bytes == [255, 0, 0])
        #expect(LampColor(hue: 0.3, saturation: 0).rgb.bytes == [255, 255, 255])
        #expect(LampColor(hue: 0.3, value: 0).rgb.bytes == [0, 0, 0])
    }

    @Test func badNumbersAreClamped() {
        #expect(RGB(.nan, 2, -1).bytes == [0, 255, 0])
        #expect(red.mixed(with: blue, amount: .nan) == red)
        #expect(red.mixed(with: blue, amount: 7) == blue)
    }
}

@Suite struct EffectTests {
    @Test func cycleVisitsEveryColorAndCloses() {
        let c = [red, green, blue]
        #expect(Effects.cycle(c, phase: 0) == red)
        #expect(Effects.cycle(c, phase: 1.0 / 3 + 1e-9).bytes == green.bytes)
        #expect(Effects.cycle(c, phase: 2.0 / 3 + 1e-9).bytes == blue.bytes)
        #expect(Effects.cycle(c, phase: 0.999999).bytes == red.bytes)
        #expect(Effects.cycle(c, phase: 12) == red)
        #expect(Effects.cycle([red, blue], phase: 0.25) == RGB(0.5, 0, 0.5))
    }

    @Test func cycleSurvivesOddInput() {
        #expect(Effects.cycle([], phase: 0.3) == RGB(0, 0, 0))
        #expect(Effects.cycle([green], phase: 0.3) == green)
        #expect(Effects.cycle([red, blue], phase: .nan) == red)
        #expect(Effects.cycle([red, blue], phase: -1) == red)
    }

    @Test func waveAndTogether() {
        var s = LightSettings()
        s.mode = .cycle
        s.cycle = [LampColor(hue: 0), LampColor(hue: 2.0 / 3)]
        s.wave = true
        let wave = Effects.colors(s, positions: [0, 0.5, 1], phase: 0, level: 0)
        #expect(wave?.map(\.bytes) == [[255, 0, 0], [128, 0, 128], [0, 0, 255]])
        s.wave = false
        #expect(Set(Effects.colors(s, positions: [0, 0.5, 1], phase: 0.3, level: 0)!.map(\.bytes)).count == 1)
    }

    @Test func offIsDarkAndRemembered() {
        var s = LightSettings()
        s.mode = .off
        #expect(Effects.colors(s, positions: [0, 1], phase: 0.4, level: 1)?.map(\.bytes) == [[0, 0, 0], [0, 0, 0]])
        #expect(LightSettings.load(json: s.json).mode == .off)
    }

    @Test func nativeSendsNothing() {
        #expect(Effects.colors(LightSettings(), positions: [0, 1], phase: 0.2, level: 1) == nil)
    }

    @Test func voiceFollowsLevelAndBrightness() {
        var s = LightSettings()
        s.mode = .voice
        s.quiet = LampColor(hue: 0, value: 0)
        s.loud = LampColor(hue: 0)
        func byte(_ level: Double) -> UInt8 { Effects.colors(s, positions: [0], phase: 0, level: level)![0].bytes[0] }
        #expect(byte(0) == 0)
        #expect(byte(1) == 255)
        s.brightness = 0.5
        #expect(byte(1) == 128)
    }

    @Test func periodRange() {
        #expect(abs(Effects.period(speed: 0) - 30) < 1e-9)
        #expect(abs(Effects.period(speed: 1) - 1.5) < 1e-9)
    }
}

@Suite struct LevelTests {
    func run(_ f: inout LevelFollower, db: Double, seconds: Double, sensitivity: Double = 0.5) {
        for _ in 0..<Int((seconds * 30).rounded()) { f.update(rms: pow(10, db / 20), dt: 1.0 / 30, sensitivity: sensitivity) }
    }

    @Test func silenceAndBadInputStayAtZero() {
        var f = LevelFollower()
        for rms in [0, -1, .nan, .infinity, 1e-300] { #expect(f.update(rms: rms, dt: 0.033, sensitivity: 0.5) == 0) }
        #expect(f.update(rms: 0.5, dt: .nan, sensitivity: 0.5) == 0)
    }

    @Test func steadyNoiseIsDarkEvenWhenLoud() {
        for db in [-70.0, -45, -28.7] {
            var f = LevelFollower()
            run(&f, db: db, seconds: 60)
            #expect(f.level < 0.05, "noise at \(db) dB")
        }
    }

    @Test func wordsFlashAndPausesGoDark() {
        for (noise, speech) in [(-70.0, -40.0), (-60, -30), (-45, -20)] {
            var f = LevelFollower()
            run(&f, db: noise, seconds: 3)
            for word in 0..<20 {
                run(&f, db: speech, seconds: 0.4)
                #expect(f.level > 0.8, "word \(word), speech \(speech) dB")
                run(&f, db: noise, seconds: 0.5)
                #expect(f.level < 0.1, "pause \(word), noise \(noise) dB")
            }
        }
    }

    @Test func risesFasterThanItFalls() {
        var f = LevelFollower()
        run(&f, db: -60, seconds: 2)
        run(&f, db: -25, seconds: 0.1)
        #expect(f.level > 0.9)
        run(&f, db: -60, seconds: 0.1)
        #expect(f.level > 0.4)
    }

    @Test func instantLevelHasNoLag() {
        var f = LevelFollower()
        run(&f, db: -60, seconds: 2)
        run(&f, db: -25, seconds: 1)
        #expect(f.instant > 0.95)
        f.update(rms: pow(10, -60.0 / 20), dt: 1.0 / 30, sensitivity: 0.5)
        #expect(f.instant == 0)
        #expect(f.level > 0.5)
    }

    @Test func sensitivityMatters() {
        var low = LevelFollower(), high = LevelFollower()
        run(&low, db: -60, seconds: 2, sensitivity: 0)
        run(&high, db: -60, seconds: 2, sensitivity: 1)
        run(&low, db: -48, seconds: 0.3, sensitivity: 0)
        run(&high, db: -48, seconds: 0.3, sensitivity: 1)
        #expect(low.level < 0.4)
        #expect(high.level > 0.9)
    }
}

@Suite struct SpeechFilterTests {
    func loudness(hz: Double, offset: Double = 0) -> Double {
        var f = SpeechFilter(sampleRate: 48000, channels: 2)
        var last = 0.0
        for block in 0..<50 {
            last = f.loudness((0..<960).map { i in
                let t = Double(block * 480 + i / 2) / 48000
                return Float(offset + 0.1 * sin(2 * .pi * hz * t))
            })
        }
        return last
    }

    @Test func offsetAndHumAreRemovedVoiceStays() {
        let full = 0.1 / 2.squareRoot()
        #expect(loudness(hz: 0, offset: 0.037) < 1e-4)
        #expect(loudness(hz: 50) < full * 0.2)
        #expect(abs(loudness(hz: 400, offset: 0.037) / full - 1) < 0.03)
    }

    @Test func brokenSamplesDoNotPoisonTheFilter() {
        var f = SpeechFilter(sampleRate: 48000, channels: 1)
        #expect(f.loudness([.nan, .infinity]).isFinite)
        #expect(f.loudness([]) == 0)
        #expect(f.loudness([0.1, -0.1, 0.1]) > 0)
    }
}

@Suite struct SettingsTests {
    @Test func firstLaunchKeepsTheNativeEffect() {
        #expect(LightSettings.load(json: nil).mode == .native)
    }

    @Test func roundTrip() {
        var s = LightSettings()
        s.mode = .cycle
        s.cycle = [LampColor(hue: 0.1), LampColor(hue: 0.2), LampColor(hue: 0.3)]
        s.wave = false
        #expect(LightSettings.load(json: s.json) == s)
    }

    @Test func brokenSettingsFallBack() {
        #expect(LightSettings.load(json: "not json") == LightSettings())
        let s = LightSettings.load(json: #"{"mode":"disco","speed":9,"brightness":0.5}"#)
        #expect(s.mode == .native)
        #expect(s.speed == 1)
        #expect(s.brightness == 0.5)
    }

    @Test func colorCountStaysInRange() {
        var s = LightSettings()
        s.cycle = [LampColor(hue: 0.5)]
        #expect(s.sanitized.cycle.count == 2)
        s.cycle = Array(repeating: LampColor(hue: 0.5), count: 9)
        #expect(s.sanitized.cycle.count == 5)
    }
}

@Suite struct StoreTests {
    @Test func versionOneSettingsMoveToTheCarnyxOnly() {
        let old = #"{"mode":"voice","zonesApart":false,"brightness":0.7}"#
        var store = DeviceStore(json: nil, legacyJSON: old)
        #expect(store.settings(for: "1234:5678") == nil)
        let s = store.settings(for: "0b05:1a80")
        #expect(s?.mode == .voice)
        #expect(s?.wave == false)
        #expect(s?.brightness == 0.7)
        #expect(DeviceStore(json: store.json, legacyJSON: old).devices.keys.sorted() == ["0b05:1a80"])
    }

    @Test func eachDeviceKeepsItsOwnSettings() {
        var store = DeviceStore(json: nil, legacyJSON: nil)
        var a = LightSettings(), b = LightSettings()
        a.mode = .solid
        b.mode = .cycle
        store.save(a, for: "a")
        store.save(b, for: "b")
        var again = DeviceStore(json: store.json, legacyJSON: nil)
        #expect(again.settings(for: "a") == a)
        #expect(again.settings(for: "b") == b)
        #expect(again.settings(for: "c") == nil)
    }

    @Test func brokenStoreStartsEmpty() { #expect(DeviceStore(json: "[1]", legacyJSON: nil).devices.isEmpty) }

    @Test func keys() {
        func key(_ serial: String?, _ taken: Set<String>) -> String { DeviceStore.key(vendor: 0x0B05, product: 0x1A80, serial: serial, taken: taken) }
        #expect(key(nil, []) == "0b05:1a80")
        #expect(key(" ", []) == "0b05:1a80")
        #expect(key("X1", ["0b05:1a80"]) == "0b05:1a80:X1")
        #expect(key(nil, ["0b05:1a80", "0b05:1a80#2"]) == "0b05:1a80#3")
    }
}
