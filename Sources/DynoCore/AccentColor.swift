import Foundation

public struct AccentColor: Codable, Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public static let hotRed = AccentColor(hex: 0xFF3150)
    public static let black = AccentColor(hex: 0x000000)
    public static let white = AccentColor(hex: 0xFFFFFF)

    public init(red: Double, green: Double, blue: Double) {
        func channel(_ value: Double) -> Double {
            (min(1, max(0, value.isFinite ? value : 0)) * 255).rounded() / 255
        }
        self.red = channel(red)
        self.green = channel(green)
        self.blue = channel(blue)
    }

    public init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        guard value.count == 7, value.first == "#", value.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit }), let hex = UInt32(value.dropFirst(), radix: 16) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected an accent colour in #RRGGBB format.")
        }
        self.init(hex: hex)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexString)
    }

    public var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    public func contrast(with background: AccentColor) -> Double {
        (max(luminance, background.luminance) + 0.05) / (min(luminance, background.luminance) + 0.05)
    }

    public var foreground: AccentColor { contrast(with: .white) > contrast(with: .black) ? .white : .black }

    public func readable(on background: AccentColor) -> AccentColor {
        guard contrast(with: background) < 4.5 else { return self }
        let target = background.foreground
        var lower: Double = 0
        var upper: Double = 1
        var result = target
        for _ in 0..<20 {
            let amount = (lower + upper) / 2
            let candidate = AccentColor(red: red + (target.red - red) * amount, green: green + (target.green - green) * amount, blue: blue + (target.blue - blue) * amount)
            if candidate.contrast(with: background) >= 4.5 { result = candidate; upper = amount }
            else { lower = amount }
        }
        return result
    }
}

public enum AccentPreset: String, CaseIterable, Identifiable, Sendable {
    case hotRed = "Hot red", orange = "Orange", amber = "Amber", green = "Green", blue = "Blue", violet = "Violet", pink = "Pink"
    public var id: String { rawValue }
    public var color: AccentColor {
        switch self {
        case .hotRed: return .hotRed
        case .orange: return AccentColor(hex: 0xFF791F)
        case .amber: return AccentColor(hex: 0xFFC433)
        case .green: return AccentColor(hex: 0x35CC83)
        case .blue: return AccentColor(hex: 0x398BFF)
        case .violet: return AccentColor(hex: 0xA478FF)
        case .pink: return AccentColor(hex: 0xF450A1)
        }
    }
}
