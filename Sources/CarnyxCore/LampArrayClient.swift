import Foundation

/// Raw access to a device's feature reports. Bytes include the report ID when the device uses IDs.
public protocol LampTransport: AnyObject {
    func get(report id: UInt8, length: Int) throws -> [UInt8]
    func set(report id: UInt8, _ bytes: [UInt8]) throws
}

public enum LampArrayError: Error, Equatable { case badAnswer }

/// Talks to one LampArray: learns its lamps, takes and returns control, shows colors.
public final class LampArrayClient {
    struct Lamp: Equatable {
        var x = 0.0, y = 0.0, z = 0.0
        var red: UInt32 = 255, green: UInt32 = 255, blue: UInt32 = 255, intensity: UInt32 = 255
        /// `false` for lamps with a fixed color, where only the intensity can be changed.
        var colored = true

        /// Red, green, blue and intensity in this lamp's own steps.
        func channels(_ c: RGB) -> [UInt32] {
            guard colored else { return [0, 0, 0, step(max(c.r, c.g, c.b), intensity)] }
            return [step(c.r, red), step(c.g, green), step(c.b, blue), intensity]
        }

        private func step(_ v: Double, _ levels: UInt32) -> UInt32 { UInt32((v.unit * Double(levels)).rounded()) }
    }

    public let layout: LampArrayLayout
    private let transport: LampTransport
    private(set) var lamps: [Lamp] = []
    /// Shortest pause between two frames the device asks for, in seconds.
    public private(set) var minUpdateInterval = 0.0
    /// Place of every lamp along the longest side of the device, 0...1.
    public private(set) var positions: [Double] = []
    public var lampCount: Int { lamps.count }

    public init(layout: LampArrayLayout, transport: LampTransport) {
        self.layout = layout
        self.transport = transport
    }

    public func load() throws {
        let answer = try transport.get(report: layout.attributes.id, length: layout.attributes.byteCount)
        guard let count = layout.attributes.decode(.lampCount, from: answer), 1...4096 ~= count else { throw LampArrayError.badAnswer }
        let interval = layout.attributes.decode(.minUpdateInterval, from: answer) ?? 0
        minUpdateInterval = min(Double(interval) / 1e6, 1)
        lamps = readLamps(Int(count))
        positions = Self.positions(of: lamps)
    }

    public func setAutonomous(_ on: Bool) throws {
        let r = layout.control
        try transport.set(report: r.id, r.encode([(r.fields(.autonomousMode)[0], on ? 1 : 0)]))
    }

    /// Shows one color per lamp. Missing colors repeat the last one.
    public func show(_ colors: [RGB]) throws {
        guard let last = colors.last, !lamps.isEmpty else { return }
        let values = lamps.enumerated().map { i, lamp in lamp.channels(i < colors.count ? colors[i] : last) }
        for (report, bytes) in packets(values) { try transport.set(report: report.id, bytes) }
    }

    // MARK: Packets

    private typealias Packet = (LampArrayLayout.Report, [UInt8])

    private func packets(_ values: [[UInt32]]) -> [Packet] {
        // One packet is enough when everything shines alike.
        if let r = layout.rangeUpdate, values.allSatisfy({ $0 == values[0] }) {
            return [range(r, 0, lamps.count - 1, values[0], last: true)]
        }
        guard let r = layout.multiUpdate else {
            guard let r = layout.rangeUpdate else { return [] }
            return values.indices.map { range(r, $0, $0, values[$0], last: $0 == values.count - 1) }
        }
        let ids = r.fields(.lampID)
        let channels = [r.fields(.red), r.fields(.green), r.fields(.blue), r.fields(.intensity)]
        let capacity = max(min(ids.count, channels[3].count), 1)
        return stride(from: 0, to: values.count, by: capacity).map { start in
            let chunk = start..<min(start + capacity, values.count)
            var fields = [(r.fields(.lampCount)[0], UInt32(chunk.count))]
            if chunk.upperBound == values.count { fields += r.fields(.updateFlags).prefix(1).map { ($0, 1) } }
            for (slot, lamp) in chunk.enumerated() {
                fields.append((ids[slot], UInt32(lamp)))
                for (channel, value) in zip(channels, values[lamp]) where slot < channel.count { fields.append((channel[slot], value)) }
            }
            return (r, r.encode(fields))
        }
    }

    private func range(_ r: LampArrayLayout.Report, _ first: Int, _ end: Int, _ value: [UInt32], last: Bool) -> Packet {
        var fields = [(r.fields(.rangeStart)[0], UInt32(first)), (r.fields(.rangeEnd)[0], UInt32(end))]
        if last { fields += r.fields(.updateFlags).prefix(1).map { ($0, 1) } }
        for (usage, v) in zip([LampArrayLayout.Usage.red, .green, .blue, .intensity], value) {
            fields += r.fields(usage).prefix(1).map { ($0, v) }
        }
        return (r, r.encode(fields))
    }

    // MARK: Lamps

    private func readLamps(_ count: Int) -> [Lamp] {
        var lamps = [Lamp](repeating: Lamp(), count: count)
        guard let request = layout.request, let response = layout.response else { return lamps }
        func ask(for i: Int) throws { try transport.set(report: request.id, request.encode([(request.fields(.lampID)[0], UInt32(i))])) }
        func answer(for i: Int) throws -> [UInt8]? {
            let bytes = try transport.get(report: response.id, length: response.byteCount)
            return response.decode(.lampID, from: bytes) == UInt32(i) ? bytes : nil
        }
        do {
            try ask(for: 0)
            for i in 0..<count {
                // The device moves on to the next lamp by itself; ask again only if it did not.
                var bytes = try answer(for: i)
                if bytes == nil {
                    try ask(for: i)
                    bytes = try answer(for: i)
                }
                guard let bytes else { continue }
                func value(_ usage: LampArrayLayout.Usage, _ fallback: UInt32) -> UInt32 { response.decode(usage, from: bytes) ?? fallback }
                func place(_ usage: LampArrayLayout.Usage) -> Double { Double(Int32(bitPattern: value(usage, 0))) }
                lamps[i] = Lamp(x: place(.positionX), y: place(.positionY), z: place(.positionZ),
                                red: value(.redLevels, 255), green: value(.greenLevels, 255), blue: value(.blueLevels, 255),
                                intensity: value(.intensityLevels, 255), colored: value(.programmable, 1) != 0)
            }
        } catch {
            // Colors still work without the map, so keep what was read so far.
        }
        return lamps
    }

    static func positions(of lamps: [Lamp]) -> [Double] {
        guard lamps.count > 1 else { return lamps.map { _ in 0 } }
        let sides = [lamps.map(\.x), lamps.map(\.y), lamps.map(\.z)]
        func length(_ v: [Double]) -> Double { v.max()! - v.min()! }
        let longest = sides.max { length($0) < length($1) }!
        guard length(longest) > 0 else { return lamps.indices.map { Double($0) / Double(lamps.count - 1) } }
        return longest.map { ($0 - longest.min()!) / length(longest) }
    }
}
