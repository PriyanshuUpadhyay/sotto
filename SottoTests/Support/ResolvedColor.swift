import AppKit
import SwiftUI

extension Color {
    func resolvedNSColor(in appearance: NSAppearance.Name = .darkAqua) -> NSColor {
        var resolved = NSColor.clear
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            resolved = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
        }
        return resolved
    }
}
