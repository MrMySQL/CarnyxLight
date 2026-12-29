import Foundation

/// Turns raw loudness into a smooth 0...1 level: jumps up with the voice, falls back gently.
///
/// Neither "quiet" nor "loud" is a fixed number: both depend on the room, the speaker and the gain
/// knob. The follower tracks the steady background and the recent voice and places the present
/// moment between them.
public struct LevelFollower: Sendable {
    static let attack = 0.03
    static let release = 0.15
    /// Pauses this far below the voice are fully dark even if the room is much quieter, dB.
    static let span = 25.0
    /// Anything within this distance of the background counts as silence, dB.
    static let margin = 4.0

    public private(set) var level = 0.0
    /// The same level at this very moment, before smoothing.
    public private(set) var instant = 0.0
    /// Steady background, dBFS. `nil` until the first sound arrives.
    public private(set) var background: Double?
    /// Recent loudness of the voice, dBFS.
    public private(set) var voice = -200.0

    public init() {}

    /// How far above the background the voice must rise to be fully loud: 30 dB at the lowest
    /// sensitivity, 8 at the highest.
    static func neededRise(_ sensitivity: Double) -> Double { 30 - 22 * sensitivity.unit }
    /// In a very quiet room rustles must not count as a voice: -30 dBFS at the lowest
    /// sensitivity, -65 at the highest.
    static func quietestVoice(_ sensitivity: Double) -> Double { -30 - 35 * sensitivity.unit }

    @discardableResult
    public mutating func update(rms: Double, dt: Double, sensitivity: Double) -> Double {
        let dt = max(dt.isFinite ? dt : 0, 0)
        func approach(_ x: Double, _ target: Double, _ tau: Double) -> Double { x + (target - x) * (1 - exp(-dt / tau)) }

        var target = 0.0
        if rms > 1e-8, rms.isFinite {
            let db = 20 * log10(rms)
            // The background drops quickly in every pause and creeps up only slowly during speech.
            let floor = background.map { db < $0 ? approach($0, db, 0.1) : min($0 + 0.7 * dt, db) } ?? db
            background = floor
            voice = db > voice ? approach(max(voice, floor), db, 0.2) : voice - 1.5 * dt
            voice = max(voice, floor + Self.neededRise(sensitivity), Self.quietestVoice(sensitivity))
            let quiet = max(floor + Self.margin, voice - Self.span)
            target = ((db - quiet) / (voice - quiet)).unit
        }
        instant = target
        level = approach(level, target, target > level ? Self.attack : Self.release)
        return level
    }
}
