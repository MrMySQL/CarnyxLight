import AVFoundation
import CarnyxCore
import os

struct Microphone: Identifiable, Equatable {
    let id: String
    let name: String
}

/// Measures how loud a microphone hears you. Audio is reduced to one number and dropped immediately.
final class VoiceMeter: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum State: Equatable { case off, listening, denied, microphoneMissing, failed }
    enum Source: Equatable {
        /// A microphone that is itself one of these lighting devices, otherwise the system's choice.
        case automatic(devices: [String])
        case fixed(String)
    }

    /// Both are called on the main queue.
    var onState: ((State) -> Void)?
    var onMicrophones: (([Microphone]) -> Void)?

    private let log = Logger(subsystem: "local.carnyx-light", category: "voice")
    private let queue = DispatchQueue(label: "carnyx.voice")
    private let samples = DispatchQueue(label: "carnyx.voice.samples", qos: .userInteractive)
    private var session: AVCaptureSession?
    private var sessionMicrophone: String?
    private var wanted = false
    private var source = Source.automatic(devices: [])
    private var observers: [NSObjectProtocol] = []
    private var filter: SpeechFilter? // used on `samples` only

    /// The last few moments, newest last. Several devices read them at their own pace.
    private let recent = OSAllocatedUnfairLock(initialState: [(time: UInt64, rms: Double)]())

    override init() {
        super.init()
        let center = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.announce()
                self?.queue.async { self?.refresh() }
            })
        }
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: nil) { [weak self] _ in
            self?.restart(after: 1)
        })
    }

    /// Loudest moment after `time` (or the latest one if nothing is newer), and when it was heard.
    /// 0 when no sound has arrived for a while.
    func loudness(since time: UInt64) -> (rms: Double, time: UInt64) {
        let now = DispatchTime.now().uptimeNanoseconds
        return recent.withLock { moments in
            guard let last = moments.last, now &- last.time < 300_000_000 else { return (0, time) }
            return (moments.filter { $0.time > time }.map(\.rms).max() ?? last.rms, last.time)
        }
    }

    func configure(listening: Bool, source: Source) {
        queue.async {
            guard listening != self.wanted || source != self.source else { return }
            self.wanted = listening
            self.source = source
            self.refresh()
        }
    }

    func restart(after delay: Double) {
        queue.asyncAfter(deadline: .now() + delay) {
            self.stop()
            self.refresh()
        }
    }

    /// Reports the list of microphones now and whenever it changes.
    func announce() {
        queue.async {
            let list = Self.microphones().map { Microphone(id: $0.uniqueID, name: $0.localizedName) }
            DispatchQueue.main.async { self.onMicrophones?(list) }
        }
    }

    private static func microphones() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
    }

    private func chosen() -> AVCaptureDevice? {
        switch source {
        case .fixed(let id): return Self.microphones().first { $0.uniqueID == id }
        case .automatic(let devices):
            return Self.microphones().first { devices.contains($0.localizedName) } ?? AVCaptureDevice.default(for: .audio)
        }
    }

    private func refresh() {
        guard wanted else {
            stop()
            return report(.off)
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            guard let device = chosen() else {
                stop()
                return report(.microphoneMissing)
            }
            if session != nil, sessionMicrophone == device.uniqueID { return }
            stop()
            begin(device)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in self.queue.async { self.refresh() } }
        default:
            stop()
            report(.denied)
        }
    }

    private func begin(_ device: AVCaptureDevice) {
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        output.setSampleBufferDelegate(self, queue: samples)
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input), session.canAddOutput(output) else {
            log.error("cannot open the microphone")
            return report(.failed)
        }
        session.addInput(input)
        session.addOutput(output)
        session.startRunning()
        self.session = session
        sessionMicrophone = device.uniqueID
        log.notice("listening to \(device.localizedName, privacy: .public): \(session.isRunning)")
        report(session.isRunning ? .listening : .failed)
    }

    private func stop() {
        guard let session else { return }
        session.stopRunning()
        self.session = nil
        sessionMicrophone = nil
        recent.withLock { $0 = [] }
        log.notice("stopped listening")
    }

    private func report(_ state: State) {
        DispatchQueue.main.async { self.onState?(state) }
    }

    func captureOutput(_: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from _: AVCaptureConnection) {
        guard let block = CMSampleBufferGetDataBuffer(buffer),
              let format = CMSampleBufferGetFormatDescription(buffer).flatMap(CMAudioFormatDescriptionGetStreamBasicDescription)?.pointee
        else { return }
        let channels = Int(format.mChannelsPerFrame)
        if filter?.channels != channels || filter?.sampleRate != format.mSampleRate {
            filter = SpeechFilter(sampleRate: format.mSampleRate, channels: channels)
        }
        let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
        guard count > 0 else { return }
        var data = [Float](repeating: 0, count: count)
        guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: &data) == noErr else { return }
        let rms = filter?.loudness(data) ?? 0
        recent.withLock {
            if $0.count >= 64 { $0.removeFirst($0.count - 63) }
            $0.append((DispatchTime.now().uptimeNanoseconds, rms))
        }
    }
}
