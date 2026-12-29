import CarnyxCore
import Foundation
import IOKit.hid

struct FoundDevice {
    let registryID: UInt64
    let service: io_service_t
    let vendor: Int
    let product: Int
    let serial: String?
    let name: String
    let layouts: [LampArrayLayout]
}

/// Watches every HID device and picks those whose own description contains a LampArray.
/// Devices are only looked at here, never opened, so ordinary keyboards and mice are left alone.
final class DeviceFinder {
    /// Both are called on the main queue.
    var onFound: ((FoundDevice) -> Void)?
    var onLost: ((UInt64) -> Void)?

    private let queue = DispatchQueue(label: "carnyx.finder")
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var known: Set<UInt64> = []

    func start() {
        IOHIDManagerSetDeviceMatching(manager, nil)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<DeviceFinder>.fromOpaque(context!).takeUnretainedValue().appeared(device)
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<DeviceFinder>.fromOpaque(context!).takeUnretainedValue().disappeared(device)
        }, me)
        IOHIDManagerSetDispatchQueue(manager, queue)
        IOHIDManagerActivate(manager)
    }

    private func appeared(_ device: IOHIDDevice) {
        guard let descriptor = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data else { return }
        let layouts = LampArrayLayout.find(in: [UInt8](descriptor))
        guard !layouts.isEmpty, let id = registryID(device), known.insert(id).inserted else { return }
        func number(_ key: String) -> Int { IOHIDDeviceGetProperty(device, key as CFString) as? Int ?? 0 }
        func text(_ key: String) -> String? {
            let s = (IOHIDDeviceGetProperty(device, key as CFString) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return s?.isEmpty == false ? s : nil
        }
        let vendor = number(kIOHIDVendorIDKey), product = number(kIOHIDProductIDKey)
        let service = IOHIDDeviceGetService(device)
        IOObjectRetain(service) // released by the main queue once the device is set up
        let found = FoundDevice(registryID: id, service: service, vendor: vendor, product: product, serial: text(kIOHIDSerialNumberKey),
                                name: text(kIOHIDProductKey) ?? String(format: "Device %04x:%04x", vendor, product), layouts: layouts)
        DispatchQueue.main.async {
            self.onFound?(found)
            IOObjectRelease(service)
        }
    }

    private func disappeared(_ device: IOHIDDevice) {
        guard let id = registryID(device), known.remove(id) != nil else { return }
        DispatchQueue.main.async { self.onLost?(id) }
    }

    private func registryID(_ device: IOHIDDevice) -> UInt64? {
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id) == KERN_SUCCESS ? id : nil
    }
}
