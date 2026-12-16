import Foundation

/// An sRGB colour with 8-bit channels, and the rule for text that reads on paper.
///
/// The rule is WCAG's contrast ratio: `(L1 + 0.05) / (L2 + 0.05)` over the two colours' relative luminance. Text on a coloured
/// fill is black or white, whichever contrasts more with the fill. One of the two always reaches at least 4.58 to 1 (the worst
/// case is a mid grey, where they tie), so text chosen this way passes ``minimumTextContrast`` on any background. A printed
/// heat map's cell text is the motivating case: white on a pale blue cell is about 1.4 to 1, black on it is better than 14.
///
/// ```swift
/// let fill = PrintColor(hex: 0xB3DBFF)
/// let text = PrintColor.readableText(on: fill)   // black
/// text.contrastRatio(with: fill)                 // > 14
/// ```
public struct PrintColor: Sendable, Hashable, Codable {
    /// The red channel, 0 to 255.
    public var red: UInt8
    /// The green channel, 0 to 255.
    public var green: UInt8
    /// The blue channel, 0 to 255.
    public var blue: UInt8

    /// The least contrast ratio text needs to be called readable: 4.5 to 1 (WCAG AA for body text).
    public static let minimumTextContrast = 4.5

    /// Opaque black.
    public static let black = PrintColor(red: 0, green: 0, blue: 0)
    /// Opaque white.
    public static let white = PrintColor(red: 255, green: 255, blue: 255)

    /// Creates a colour from its channels.
    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Creates a colour from `0xRRGGBB`. Bits above the low 24 are ignored.
    public init(hex: UInt32) {
        self.init(red: UInt8((hex >> 16) & 0xFF), green: UInt8((hex >> 8) & 0xFF), blue: UInt8(hex & 0xFF))
    }

    /// The WCAG relative luminance: 0 for black, 1 for white.
    public var relativeLuminance: Double {
        func linear(_ channel: UInt8) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// The contrast ratio between this colour and another: 1 (identical) to 21 (black and white). Symmetric.
    public func contrastRatio(with other: PrintColor) -> Double {
        let first = relativeLuminance
        let second = other.relativeLuminance
        // Both terms are at least 0.05, so the divisor is never zero.
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    /// Black or white, whichever reads better on this colour as a background. Always at least 4.58 to 1.
    public static func readableText(on background: PrintColor) -> PrintColor {
        // Black's contrast is (L + 0.05) / 0.05 and white's is 1.05 / (L + 0.05); black is at least as good exactly when
        // (L + 0.05)^2 >= 1.05 * 0.05, which compares them without dividing.
        let lifted = background.relativeLuminance + 0.05
        return lifted * lifted >= 1.05 * 0.05 ? .black : .white
    }

    /// A preferred ink if it reads on the background, otherwise black or white.
    ///
    /// - Parameters:
    ///   - preferred: The colour the design wants (a brand ink, a dark grey).
    ///   - background: What the text is printed over.
    /// - Returns: `preferred` when its contrast with `background` is at least ``minimumTextContrast``; otherwise
    ///   ``readableText(on:)``.
    public static func readableText(preferring preferred: PrintColor, on background: PrintColor) -> PrintColor {
        preferred.contrastRatio(with: background) >= minimumTextContrast ? preferred : readableText(on: background)
    }

    /// This colour moved toward another, channel by channel, in encoded sRGB (as a charting gradient does).
    ///
    /// - Parameters:
    ///   - other: The colour at `amount` 1.
    ///   - amount: 0 is this colour, 1 is `other`. Out-of-range values are clamped; a non-finite value is 0.
    public func mixed(with other: PrintColor, amount: Double) -> PrintColor {
        let fraction = amount.isFinite ? min(max(amount, 0), 1) : 0
        func mix(_ from: UInt8, _ to: UInt8) -> UInt8 {
            UInt8((Double(from) + (Double(to) - Double(from)) * fraction).rounded())
        }
        return PrintColor(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }
}
