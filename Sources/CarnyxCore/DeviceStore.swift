import Foundation

/// Remembered settings of every device ever configured, by device key.
public struct DeviceStore: Equatable, Sendable {
    public private(set) var devices: [String: LightSettings] = [:]
    /// Settings of version 1, which knew a single microphone. They go to that microphone once.
    private var legacy: LightSettings?
    private static let legacyKey = "0b05:1a80"

    public init(json: String?, legacyJSON: String?) {
        if let json, let raw = try? JSONDecoder().decode([String: LightSettings].self, from: Data(json.utf8)) {
            devices = raw.mapValues(\.sanitized)
        } else if let legacyJSON {
            legacy = LightSettings.load(json: legacyJSON)
        }
    }

    public var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(devices.mapValues(\.sanitized))).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// Vendor, product and serial number identify a device across ports and restarts.
    /// A second identical device without a serial number gets "#2" while both are connected.
    public static func key(vendor: Int, product: Int, serial: String?, taken: Set<String>) -> String {
        var base = String(format: "%04x:%04x", vendor, product)
        if let serial = serial?.trimmingCharacters(in: .whitespacesAndNewlines), !serial.isEmpty { base += ":" + serial }
        guard taken.contains(base) else { return base }
        return (2...).lazy.map { "\(base)#\($0)" }.first { !taken.contains($0) }!
    }

    /// `nil` for a device that was never configured: such a device is left alone.
    public mutating func settings(for key: String) -> LightSettings? {
        if devices[key] == nil, key == Self.legacyKey, let old = legacy {
            devices[key] = old
            legacy = nil
        }
        return devices[key]
    }

    public mutating func save(_ settings: LightSettings, for key: String) { devices[key] = settings }
}
