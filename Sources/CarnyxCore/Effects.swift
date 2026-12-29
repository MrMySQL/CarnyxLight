import Foundation

public enum Effects {
    /// Seconds for one trip through all colors: 30 s at the slowest, 1.5 s at the fastest.
    public static func period(speed: Double) -> Double { 30 * pow(1.5 / 30, speed.unit) }

    /// Color at `phase` (whole turns are ignored) of an endless loop through `colors`.
    public static func cycle(_ colors: [RGB], phase: Double) -> RGB {
        guard let first = colors.first else { return RGB(0, 0, 0) }
        guard colors.count > 1, phase.isFinite else { return first }
        let position = (phase - floor(phase)) * Double(colors.count)
        let i = Int(position) % colors.count
        let f = position - floor(position)
        return colors[i].mixed(with: colors[(i + 1) % colors.count], amount: f * f * (3 - 2 * f))
    }

    /// One color per lamp, or `nil` when the device should run its own effect.
    /// `positions` are the places of the lamps along the device, 0...1.
    public static func colors(_ s: LightSettings, positions: [Double], phase: Double, level: Double) -> [RGB]? {
        let colors: [RGB]
        switch s.mode {
        case .native:
            return nil
        case .off:
            colors = positions.map { _ in RGB(0, 0, 0) }
        case .solid:
            colors = positions.map { _ in s.solid.rgb }
        case .cycle:
            let palette = s.cycle.map(\.rgb)
            // In a wave the far end is half a turn ahead of the near one.
            colors = positions.map { cycle(palette, phase: phase + (s.wave ? $0 / 2 : 0)) }
        case .voice:
            // Squared, because the eye sees a half-lit lamp as almost fully bright.
            let color = s.quiet.rgb.mixed(with: s.loud.rgb, amount: level * level)
            colors = positions.map { _ in color }
        }
        return colors.map { $0.scaled(by: s.brightness) }
    }
}
