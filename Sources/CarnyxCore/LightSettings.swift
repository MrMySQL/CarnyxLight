import Foundation

public enum LightMode: String, Codable, CaseIterable, Sendable {
    case native, solid, cycle, voice, off
}

public struct LightSettings: Codable, Equatable, Sendable {
    public static let colorCount = 2...5

    public var mode: LightMode = .native
    public var solid = LampColor(hue: 0.6)
    public var cycle = [LampColor(hue: 0.95), LampColor(hue: 0.6)]
    public var speed = 0.4
    /// Colors run along the device instead of changing everywhere at once.
    public var wave = true
    public var quiet = LampColor(hue: 0.6, value: 0.03)
    public var loud = LampColor(hue: 0.95)
    public var sensitivity = 0.5
    public var brightness = 1.0

    private enum CodingKeys: String, CodingKey {
        case mode, solid, cycle, speed, quiet, loud, sensitivity, brightness
        case wave = "zonesApart" // the name used by version 1
    }

    public init() {}

    /// Missing or unreadable fields keep their defaults, so settings from another version still load.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into value: inout T) {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) { value = v }
        }
        read(.mode, into: &mode)
        read(.solid, into: &solid)
        read(.cycle, into: &cycle)
        read(.speed, into: &speed)
        read(.wave, into: &wave)
        read(.quiet, into: &quiet)
        read(.loud, into: &loud)
        read(.sensitivity, into: &sensitivity)
        read(.brightness, into: &brightness)
    }

    public static func load(json: String?) -> LightSettings {
        guard let json, let s = try? JSONDecoder().decode(LightSettings.self, from: Data(json.utf8)) else {
            return LightSettings()
        }
        return s.sanitized
    }

    public var json: String {
        (try? JSONEncoder().encode(sanitized)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    public var sanitized: LightSettings {
        var s = self
        s.solid = solid.sanitized
        s.quiet = quiet.sanitized
        s.loud = loud.sanitized
        s.cycle = cycle.prefix(Self.colorCount.upperBound).map(\.sanitized)
        if s.cycle.count < Self.colorCount.lowerBound { s.cycle = LightSettings().cycle }
        s.speed = speed.unit
        s.sensitivity = sensitivity.unit
        s.brightness = brightness.unit
        return s
    }
}
