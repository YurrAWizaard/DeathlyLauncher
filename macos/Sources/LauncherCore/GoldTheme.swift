import Foundation

public struct GoldTheme: Codable, Equatable, Sendable {
    public static let defaultAccentHex = "#C9A04F"
    public static let defaultHoverHex = "#D8B062"
    public static let backgroundOpacity = 0.45

    public var accentHex: String
    public var backgroundImage: URL?
    public var logoImage: URL?

    public init(accentHex: String = Self.defaultAccentHex, backgroundImage: URL? = nil, logoImage: URL? = nil) {
        self.accentHex = accentHex
        self.backgroundImage = backgroundImage
        self.logoImage = logoImage
    }

    public static func normalizedAccentHex(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("#") ? trimmed.dropFirst() : trimmed[...]
        guard digits.utf8.count == 6, digits.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return "#" + digits.uppercased()
    }

    public var resolvedAccentHex: String {
        Self.normalizedAccentHex(accentHex) ?? Self.defaultAccentHex
    }

    public var hoverHex: String {
        let accent = resolvedAccentHex
        guard accent != Self.defaultAccentHex else { return Self.defaultHoverHex }
        let channels = Self.channels(for: accent).map { channel in
            channel + Int((Double(255 - channel) * 0.18).rounded(.toNearestOrEven))
        }
        return "#" + channels.map { String(format: "%02X", $0) }.joined()
    }

    // A custom button fill can be too dark for small text on the launcher cards.
    public var accentTextHex: String {
        let accent = resolvedAccentHex
        let ratio = (Self.luminance(of: accent) + 0.05) / (Self.luminance(of: "#242723") + 0.05)
        return ratio >= 4.5 ? accent : Self.defaultAccentHex
    }

    public var onAccentHex: String { Self.foregroundHex(on: resolvedAccentHex) }
    public var onHoverHex: String { Self.foregroundHex(on: hoverHex) }

    public func effective(unlocked: Bool) -> Self {
        guard unlocked else { return Self() }
        return Self(
            accentHex: resolvedAccentHex,
            backgroundImage: Self.readableImage(backgroundImage),
            logoImage: Self.readableImage(logoImage)
        )
    }

    private static func readableImage(_ url: URL?) -> URL? {
        guard let url, LauncherSettings.isLocalInstallLocation(url),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        return url
    }

    private static func channels(for hex: String) -> [Int] {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0
        return [(value >> 16) & 255, (value >> 8) & 255, value & 255]
    }

    private static func luminance(of hex: String) -> Double {
        let linear = channels(for: hex).map { channel in
            let fraction = Double(channel) / 255
            return fraction <= 0.04045 ? fraction / 12.92 : pow((fraction + 0.055) / 1.055, 2.4)
        }
        return linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
    }

    private static func foregroundHex(on background: String) -> String {
        let backgroundLuminance = luminance(of: background)

        func contrast(_ foreground: String) -> Double {
            let foregroundLuminance = luminance(of: foreground)
            return (max(backgroundLuminance, foregroundLuminance) + 0.05)
                / (min(backgroundLuminance, foregroundLuminance) + 0.05)
        }

        let dark = "#1B1D1A"
        let light = "#F5F4EA"
        let preferred = contrast(dark) >= contrast(light) ? dark : light
        if contrast(preferred) >= 4.5 { return preferred }
        return contrast("#000000") >= contrast("#FFFFFF") ? "#000000" : "#FFFFFF"
    }
}

public enum GoldThemeStoreError: Error, Equatable {
    case corrupt
    case readFailed
    case writeFailed
}

public struct GoldThemeStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var file: URL { directory.appendingPathComponent("gold-theme.json") }

    public func load() throws -> GoldTheme? {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw GoldThemeStoreError.readFailed
        }
        do {
            let theme = try JSONDecoder().decode(GoldTheme.self, from: data)
            guard validLocations(theme) else { throw GoldThemeStoreError.corrupt }
            return theme
        } catch {
            throw GoldThemeStoreError.corrupt
        }
    }

    private func validLocations(_ theme: GoldTheme) -> Bool {
        [theme.backgroundImage, theme.logoImage].compactMap { $0 }
            .allSatisfy(LauncherSettings.isLocalInstallLocation)
    }

    public func save(_ theme: GoldTheme) throws {
        guard validLocations(theme) else { throw GoldThemeStoreError.writeFailed }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(theme).write(to: file, options: .atomic)
        } catch {
            throw GoldThemeStoreError.writeFailed
        }
    }
}
