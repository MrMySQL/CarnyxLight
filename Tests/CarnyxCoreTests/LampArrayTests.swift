import Foundation
import Testing
@testable import CarnyxCore

/// Report descriptors of real devices.
enum Descriptor {
    /// ASUS ROG Carnyx, read from the microphone: LampArray on the vendor page 0xFF59.
    static let carnyx = hex("050c0901a1018509150025017501950209e909ea8102950409cd09e209b609b5810295028101c00600ff0901a1010601ff85cc150026ff0009f07508950f810209f17508953f910209f27508953fb102c00659ff0901a10185010902a1020903150027ffff000075109501b10309040905090609070908150027ffffff7f75209505b103c085020920a1020921150027ffff000075109501b102c085030922a1020921150027ffff000075109501b10209230924092509270926150027ffffff7f75209505b10209280929092a092b092c092d150026ff0075089506b102c085040950a102090309551500250875089502b1020921150027ffff000075109508b10209510952095309540951095209530954095109520953095409510952095309540951095209530954095109520953095409510952095309540951095209530954150026ff0075089520b102c085050960a10209551500250875089501b10209610962150027ffff000075109502b1020951095209530954150026ff0075089504b102c085060970a10209711500250175089501b102c0c0")
    /// Microsoft's reference device, github.com/microsoft/ArduinoHidForWindows (MIT).
    static let microsoft = hex("05590901a10185010902a1020903150027ffff000095017510b1030904090509060907090827ffffff7f95057520b103c085020920a102092127ffff000095017510b102c085030922a1020921b1020923092409250927092627ffffff7f95057520b10209280929092a092b092c092d26ff0095067508b102c085040950a102090325089501b10209552501b102092127ffff000095087510b1020951095209530954095109520953095409510952095309540951095209530954095109520953095409510952095309540951095209530954095109520953095426ff0095207508b102c085050960a102095525019501b1020961096227ffff000095027510b102095109520953095426ff0095047508b102c085060970a102097125019501b102c0c0")
    /// Acer Predator Helios 16 keyboard: ordinary keys first, lighting reports 0x81-0x86.
    static let acerKeyboard = hex("0689ff0910a101855a0901150026ff0075089510b100c005010906a101850175019508050719e029e7150025018102950175088103950575010508190129059102950175039103050719002aff00150026ff009506750881000507190429a41500250195a075018102c005590901a10185810902a1020903150027ffff000075109501b10309040905090609070908150027ffffff7f75209505b103c085820920a1020921150027ffff000075109501b102c085830922a1020921150027ffff000075109501b10209230924092509270926150027ffffff7f75209505b10209280929092a092b092c092d150026ff0075089506b102c085840950a102090309551500250875089502b1020921150027ffff000075109508b10209510952095309540951095209530954095109520953095409510952095309540951095209530954095109520953095409510952095309540951095209530954150026ff0075089520b102c085850960a10209551500250875089501b10209610962150027ffff000075109502b1020951095209530954150026ff0075089504b102c085860970a10209711500250175089501b102c0c0")
    /// Lenovo Legion Pro 34WD-10 monitor: lighting reports 7-12.
    static let lenovoMonitor = hex("05590901a10185070902a1020903150027ffff000075109501b10309040905090609070908150027ffffff7f75209505b103c085080920a1020921150027ffff000075109501b102c085090922a1020921150027ffff000075109501b10209230924092509270926150027ffffff7f75209505b10209280929092a092b092c092d150026ff0075089506b102c0850a0950a102090309551500250875089502b1020921150027ffff000075109508b10209510952095309540951095209530954095109520953095409510952095309540951095209530954095109520953095409510952095309540951095209530954150026ff0075089520b102c0850b0960a10209551500250875089501b10209610962150027ffff000075109502b1020951095209530954150026ff0075089504b102c0850c0970a10209711500250175089501b102c0c0")
    /// A plain boot keyboard without lighting.
    static let plainKeyboard = hex("05010906a101050719e029e71500250175019508810295017508810195057501050819012905910295017503910195067508150025650507190029658100c0")

    static func hex(_ s: String) -> [UInt8] {
        let c = Array(s)
        return stride(from: 0, to: c.count, by: 2).map { UInt8(String(c[$0...$0 + 1]), radix: 16)! }
    }
}

/// Behaves like a LampArray device: stores colors and shows them on "update complete".
final class FakeDevice: LampTransport {
    struct Failure: Error {}
    let ids: (attributes: UInt8, request: UInt8, response: UInt8, multi: UInt8, range: UInt8, control: UInt8)
    var places: [(Int32, Int32)]
    var advances = true
    var broken = false
    var programmable: UInt8 = 1
    var autonomous = true
    var pending: [[UInt8]]
    var shown: [[UInt8]]
    var sent: [[UInt8]] = []
    private var next = 0

    init(firstID: UInt8, places: [(Int32, Int32)]) {
        ids = (firstID, firstID + 1, firstID + 2, firstID + 3, firstID + 4, firstID + 5)
        self.places = places
        pending = Array(repeating: [9, 9, 9, 9], count: places.count)
        shown = pending
    }

    private func le(_ v: UInt32, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> UInt32(8 * $0) & 0xFF) } }

    func get(report id: UInt8, length: Int) throws -> [UInt8] {
        if broken { throw Failure() }
        if id == ids.attributes {
            #expect(length == 23)
            return [id] + le(UInt32(places.count), 2) + le(0, 16) + le(30000, 4)
        }
        guard id == ids.response else { throw Failure() }
        #expect(length == 29)
        let (x, y) = places[next]
        var answer = [id] + le(UInt32(next), 2)
        answer += le(UInt32(bitPattern: x), 4)
        answer += le(UInt32(bitPattern: y), 4)
        answer += le(0, 12)
        answer += [255, 255, 255, 255, programmable, 0]
        if advances { next = (next + 1) % places.count }
        return answer
    }

    func set(report id: UInt8, _ b: [UInt8]) throws {
        if broken { throw Failure() }
        #expect(b.first == id)
        sent.append(b)
        switch id {
        case ids.request: next = Int(b[1]) | Int(b[2]) << 8
        case ids.control:
            #expect(b.count == 2)
            autonomous = b[1] == 1
        case ids.range:
            #expect(b.count == 10)
            for i in Int(b[2]) | Int(b[3]) << 8...Int(b[4]) | Int(b[5]) << 8 { pending[i] = Array(b[6...9]) }
            if b[1] == 1 { shown = pending }
        case ids.multi:
            #expect(b.count == 51)
            for k in 0..<Int(b[1]) { pending[Int(b[3 + 2 * k]) | Int(b[4 + 2 * k]) << 8] = Array(b[(19 + 4 * k)..<(23 + 4 * k)]) }
            if b[2] == 1 { shown = pending }
        default: throw Failure()
        }
    }
}

@Suite struct RecognitionTests {
    @Test func realDevicesAreRecognizedByStructure() {
        for (d, first) in [(Descriptor.carnyx, UInt8(1)), (Descriptor.microsoft, 1), (Descriptor.acerKeyboard, 0x81), (Descriptor.lenovoMonitor, 7)] {
            let found = LampArrayLayout.find(in: d)
            #expect(found.count == 1)
            guard let l = found.first else { continue }
            #expect([l.attributes, l.request, l.response, l.multiUpdate, l.rangeUpdate, l.control].map { $0?.id } == (0..<6).map { first + $0 })
            #expect([l.attributes, l.request, l.response, l.multiUpdate, l.rangeUpdate, l.control].map { $0?.byteCount } == [23, 3, 29, 51, 10, 2])
        }
    }

    @Test func otherDevicesAreIgnored() {
        #expect(LampArrayLayout.find(in: Descriptor.plainKeyboard).isEmpty)
        #expect(LampArrayLayout.find(in: []).isEmpty)
        // The Carnyx without its lighting part: a vendor page with usage 1, but another structure.
        #expect(LampArrayLayout.find(in: Array(Descriptor.carnyx[0..<79])).isEmpty)
    }

    @Test func anyVendorPageWorks() {
        var d = Descriptor.carnyx
        let i = d.indices.first { d[$0...].starts(with: [0x06, 0x59, 0xFF]) }!
        d[i + 1] = 0x12
        #expect(LampArrayLayout.find(in: d).count == 1)
    }

    @Test func damagedDescriptorsDoNotCrash() {
        for d in [Descriptor.carnyx, Descriptor.acerKeyboard] {
            for n in d.indices { _ = LampArrayLayout.find(in: Array(d[..<n])) }
            for n in d.indices {
                var bad = d
                bad[n] = 0xFF
                _ = LampArrayLayout.find(in: bad)
            }
        }
    }
}

@Suite struct ClientTests {
    func client(_ descriptor: [UInt8], _ device: FakeDevice) throws -> LampArrayClient {
        let c = LampArrayClient(layout: LampArrayLayout.find(in: descriptor)[0], transport: device)
        try c.load()
        return c
    }

    // The exact bytes that were confirmed by eye on the real microphone.
    @Test func carnyxPacketsAreUnchanged() throws {
        let mic = FakeDevice(firstID: 1, places: [(60000, 5000), (60000, 105000)])
        let c = try client(Descriptor.carnyx, mic)
        #expect(c.lampCount == 2)
        #expect(c.positions == [0, 1])
        #expect(c.minUpdateInterval == 0.03)
        mic.sent = []
        try c.setAutonomous(false)
        try c.show([RGB(1, 0, 0), RGB(0, 0, 1)])
        try c.setAutonomous(true)
        var colorReport: [UInt8] = [4, 2, 1, 0, 0, 1, 0]
        colorReport += Array(repeating: 0, count: 12)
        colorReport += [255, 0, 0, 255, 0, 0, 255, 255]
        colorReport += Array(repeating: 0, count: 24)
        #expect(mic.sent == [[6, 0], colorReport, [6, 1]])
        #expect(mic.autonomous)
    }

    @Test func bigKeyboardGetsEveryColor() throws {
        let places = (Int32(0)..<101).map { index in
            (index % 20 * 19000, index / 20 * 19000)
        }
        let keyboard = FakeDevice(firstID: 0x81, places: places)
        let c = try client(Descriptor.acerKeyboard, keyboard)
        #expect(c.lampCount == 101)
        #expect(c.positions[19] == 1)
        #expect(c.positions[20] == 0)
        keyboard.sent = []
        let colors = (0..<101).map { RGB(Double($0) / 255, 0, 1) }
        try c.show(colors)
        #expect(keyboard.sent.count == 13)
        #expect(keyboard.sent.dropLast().allSatisfy { $0[2] == 0 })
        #expect(keyboard.shown == colors.map { $0.bytes + [255] })
    }

    @Test func oneColorTakesOnePacket() throws {
        let monitor = FakeDevice(firstID: 7, places: (0..<30).map { (Int32($0), 0) })
        let c = try client(Descriptor.lenovoMonitor, monitor)
        monitor.sent = []
        try c.show(Array(repeating: RGB(0, 1, 0), count: 30))
        #expect(monitor.sent == [[11, 1, 0, 0, 29, 0, 0, 255, 0, 255]])
        #expect(monitor.shown.allSatisfy { $0 == [0, 255, 0, 255] })
    }

    @Test func deviceThatDoesNotAdvanceIsAskedForEveryLamp() throws {
        let d = FakeDevice(firstID: 1, places: [(0, 0), (10, 0), (20, 0)])
        d.advances = false
        #expect(try client(Descriptor.microsoft, d).positions == [0, 0.5, 1])
    }

    @Test func lampsWithoutPlacesAreSpreadEvenly() throws {
        let d = FakeDevice(firstID: 1, places: [(5, 5), (5, 5), (5, 5)])
        #expect(try client(Descriptor.microsoft, d).positions == [0, 0.5, 1])
    }

    @Test func fixedColorLampsFollowTheBrightness() throws {
        let d = FakeDevice(firstID: 1, places: [(0, 0)])
        d.programmable = 0
        let c = try client(Descriptor.microsoft, d)
        try c.show([RGB(0.2, 0.5, 0)])
        #expect(d.shown == [[0, 0, 0, 128]])
    }

    @Test func unpluggedDeviceReportsAnError() throws {
        let d = FakeDevice(firstID: 1, places: [(0, 0)])
        let c = try client(Descriptor.microsoft, d)
        d.broken = true
        #expect(throws: FakeDevice.Failure.self) { try c.show([RGB(1, 1, 1)]) }
        #expect(throws: FakeDevice.Failure.self) { try c.load() }
    }
}
