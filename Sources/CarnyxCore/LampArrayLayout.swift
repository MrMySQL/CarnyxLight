import Foundation

/// How one device lays out its LampArray reports, learned from the HID report descriptor the
/// device itself provides. Nothing here depends on the model or the vendor.
///
/// The standard puts LampArray on usage page 0x59. Some vendors ship the same reports on a page of
/// their own (ASUS uses 0xFF59), so on vendor pages the structure decides, not the number.
public struct LampArrayLayout: Equatable, Sendable {
    public struct Field: Equatable, Sendable {
        let usage: UInt32
        let bit: Int
        let size: Int
    }

    public struct Report: Equatable, Sendable {
        public let id: UInt8
        var bits = 0
        var fields: [Field] = []

        private var header: Int { id == 0 ? 0 : 1 }
        /// Size on the wire, including the report ID if there is one.
        public var byteCount: Int { header + (bits + 7) / 8 }

        func fields(_ usage: Usage) -> [Field] { fields.filter { $0.usage == usage.rawValue } }

        func encode(_ values: [(Field, UInt32)]) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: byteCount)
            if id != 0 { bytes[0] = id }
            for (field, value) in values {
                for i in 0..<min(field.size, 32) where value >> UInt32(i) & 1 == 1 {
                    let bit = header * 8 + field.bit + i
                    bytes[bit / 8] |= 1 << UInt8(bit % 8)
                }
            }
            return bytes
        }

        /// `nil` when the device answered with fewer bytes than it promised.
        func decode(_ usage: Usage, from bytes: [UInt8]) -> UInt32? {
            guard let field = fields(usage).first else { return nil }
            var value: UInt32 = 0
            for i in 0..<min(field.size, 32) {
                let bit = header * 8 + field.bit + i
                guard bit / 8 < bytes.count else { return nil }
                if bytes[bit / 8] >> UInt8(bit % 8) & 1 == 1 { value |= 1 << UInt32(i) }
            }
            return value
        }
    }

    /// Usages of the "Lighting and Illumination" page.
    enum Usage: UInt32, CaseIterable {
        case lampArray = 0x01, attributes = 0x02, lampCount = 0x03, minUpdateInterval = 0x08
        case attributesRequest = 0x20, lampID = 0x21, attributesResponse = 0x22
        case positionX = 0x23, positionY = 0x24, positionZ = 0x25
        case redLevels = 0x28, greenLevels = 0x29, blueLevels = 0x2A, intensityLevels = 0x2B, programmable = 0x2C
        case multiUpdate = 0x50, red = 0x51, green = 0x52, blue = 0x53, intensity = 0x54, updateFlags = 0x55
        case rangeUpdate = 0x60, rangeStart = 0x61, rangeEnd = 0x62
        case control = 0x70, autonomousMode = 0x71
    }

    let attributes: Report
    let control: Report
    let request: Report?
    let response: Report?
    let multiUpdate: Report?
    let rangeUpdate: Report?

    private init?(_ reports: [UInt32: Report], standardPage: Bool) {
        func report(_ kind: Usage, needs usages: [Usage]) -> Report? {
            guard let r = reports[kind.rawValue], usages.allSatisfy({ !r.fields($0).isEmpty }) else { return nil }
            return r
        }
        guard let attributes = report(.attributes, needs: [.lampCount]),
              let control = report(.control, needs: [.autonomousMode]) else { return nil }
        self.attributes = attributes
        self.control = control
        request = report(.attributesRequest, needs: [.lampID])
        response = report(.attributesResponse, needs: [.lampID])
        multiUpdate = report(.multiUpdate, needs: [.lampCount, .lampID, .intensity])
        rangeUpdate = report(.rangeUpdate, needs: [.rangeStart, .rangeEnd, .intensity])
        guard multiUpdate != nil || rangeUpdate != nil else { return nil }
        // Vendor pages reuse small usage numbers freely, so there only a complete match counts.
        if !standardPage, request == nil || response == nil || multiUpdate == nil || rangeUpdate == nil { return nil }
    }

    /// Every LampArray found in a descriptor, in order. Empty for all other devices.
    public static func find(in descriptor: [UInt8]) -> [LampArrayLayout] {
        struct Global { var page: UInt32 = 0, size = 0, count = 0, id: UInt8 = 0 }
        var global = Global(), stack: [Global] = []
        var usages: [UInt32] = [], usageMin: UInt32?
        var collections: [UInt32] = []
        var bits: [UInt8: Int] = [:] // feature bits so far, by report ID
        var reports: [UInt32: Report] = [:]
        var found: [LampArrayLayout] = []

        var i = 0
        while i < descriptor.count {
            let prefix = descriptor[i]
            if prefix == 0xFE { // long item
                guard i + 1 < descriptor.count else { break }
                i += 3 + Int(descriptor[i + 1])
                continue
            }
            let length = [0, 1, 2, 4][Int(prefix & 3)]
            guard i + length < descriptor.count else { break }
            var value: UInt32 = 0
            for k in 0..<length { value |= UInt32(descriptor[i + 1 + k]) << UInt32(8 * k) }
            i += 1 + length
            func full(_ usage: UInt32) -> UInt32 { length == 4 ? usage : global.page << 16 | usage }

            switch prefix & 0xFC {
            case 0x04: global.page = value & 0xFFFF
            case 0x74: global.size = Int(min(value, 4096))
            case 0x94: global.count = Int(min(value, 65536))
            case 0x84: global.id = UInt8(truncatingIfNeeded: value)
            case 0xA4: stack.append(global)
            case 0xB4: if let g = stack.popLast() { global = g }
            case 0x08: usages.append(full(value))
            case 0x18: usageMin = full(value)
            case 0x28:
                if let first = usageMin, full(value) >= first, full(value) - first < 1024 { usages += first...full(value) }
                usageMin = nil
            case 0xA0:
                if collections.isEmpty { reports = [:] }
                collections.append(usages.first ?? 0)
                usages = []
            case 0xC0:
                guard let closed = collections.popLast() else { break }
                let page = closed >> 16
                if collections.isEmpty, closed & 0xFFFF == Usage.lampArray.rawValue, page == 0x59 || page >= 0xFF00,
                   let layout = LampArrayLayout(reports, standardPage: page == 0x59) {
                    found.append(layout)
                }
            case 0xB0: // feature
                let start = bits[global.id] ?? 0
                bits[global.id] = start + global.size * global.count
                let top = collections.first ?? 0
                // The report's kind is the usage of the collection right below the LampArray itself.
                if collections.count > 1, collections[1] >> 16 == top >> 16, !usages.isEmpty, global.size > 0 {
                    let kind = collections[1] & 0xFFFF
                    var report = reports[kind] ?? Report(id: global.id)
                    if report.id == global.id {
                        for n in 0..<global.count {
                            let usage = usages[min(n, usages.count - 1)]
                            guard usage >> 16 == top >> 16 else { continue }
                            report.fields.append(Field(usage: usage & 0xFFFF, bit: start + n * global.size, size: global.size))
                        }
                    }
                    reports[kind] = report
                }
                usages = []
                usageMin = nil
                for (kind, report) in reports where report.id == global.id { reports[kind]?.bits = bits[global.id] ?? report.bits }
            case 0x80, 0x90:
                usages = []
                usageMin = nil
            default: break
            }
        }
        return found
    }
}
