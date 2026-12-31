import AppKit

/// Native surfaces from omp's `graphite-amber` theme
/// (~/.omp/agent/themes/graphite-amber.json); Resources/inject/theme.css paints
/// Messenger with the same values.
enum Theme {
    static let base = NSColor(hex: 0x1C1E22)    // graphiteBase
    static let amber = NSColor(hex: 0xF0B27A)   // amber
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
