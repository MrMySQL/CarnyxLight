import Foundation

/// A lamp color as the user picks it. Hue, saturation and value are kept separately
/// so that a gray or black color does not lose its hue while a slider is dragged.
public struct LampColor: Codable, Equatable, Sendable {
    public var hue: Double
    public var saturation: Double
    public var value: Double

    public init(hue: Double, saturation: Double = 1, value: Double = 1) {
        self.hue = hue
        self.saturation = saturation
        self.value = value
    }

    public var rgb: RGB {
        let s = saturation.unit, v = value.unit
        let h = (hue.unit * 6).truncatingRemainder(dividingBy: 6)
        let i = Int(h), f = h - Double(i)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        switch i {
        case 0: return RGB(v, t, p)
        case 1: return RGB(q, v, p)
        case 2: return RGB(p, v, t)
        case 3: return RGB(p, q, v)
        case 4: return RGB(t, p, v)
        default: return RGB(v, p, q)
        }
    }

    var sanitized: LampColor {
        LampColor(hue: hue.unit, saturation: saturation.unit, value: value.unit)
    }
}

/// A color ready to be sent to a lamp. Components are in 0...1.
public struct RGB: Equatable, Sendable {
    public var r, g, b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public func mixed(with other: RGB, amount: Double) -> RGB {
        let a = amount.unit
        return RGB(r + (other.r - r) * a, g + (other.g - g) * a, b + (other.b - b) * a)
    }

    public func scaled(by k: Double) -> RGB { RGB(r * k.unit, g * k.unit, b * k.unit) }

    public var bytes: [UInt8] { [r, g, b].map { UInt8(($0.unit * 255).rounded()) } }
}

extension Double {
    /// Clamped to 0...1; NaN becomes 0.
    var unit: Double { isNaN ? 0 : Swift.min(Swift.max(self, 0), 1) }
}
