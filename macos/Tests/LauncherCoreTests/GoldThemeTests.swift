import Foundation
import XCTest
@testable import LauncherCore

final class GoldThemeTests: XCTestCase {
    func testAccentNormalizationPreviewAndFallback() {
        XCTAssertEqual(GoldTheme.normalizedAccentHex("  1b2C3d\n"), "#1B2C3D")
        for invalid in ["", "#123", "##112233", "11223G", "+11223", "１２３４５６"] {
            XCTAssertNil(GoldTheme.normalizedAccentHex(invalid))
            let theme = GoldTheme(accentHex: invalid)
            XCTAssertEqual(theme.resolvedAccentHex, "#C9A04F")
            XCTAssertEqual(theme.hoverHex, "#D8B062")
        }

        let custom = GoldTheme(accentHex: "#00ff80")
        XCTAssertEqual(custom.resolvedAccentHex, "#00FF80")
        XCTAssertEqual(custom.hoverHex, "#2EFF97")
        XCTAssertEqual(GoldTheme.backgroundOpacity, 0.45)
    }

    func testCardTextKeepsReadableAccentsWithoutChangingButtonFills() {
        XCTAssertEqual(GoldTheme(accentHex: "#00FF80").accentTextHex, "#00FF80")
        XCTAssertEqual(GoldTheme(accentHex: "#000000").accentTextHex, GoldTheme.defaultAccentHex)
        XCTAssertEqual(GoldTheme(accentHex: "#000000").resolvedAccentHex, "#000000")
        for accent in ["#000000", "#242723", "#777777", "#0000FF", "#FFFFFF", "#C9A04F"] {
            XCTAssertGreaterThanOrEqual(contrast(GoldTheme(accentHex: accent).accentTextHex, "#242723"), 4.5)
        }
    }

    func testContrastAcrossAccentAndHover() {
        XCTAssertEqual(GoldTheme().onAccentHex, "#1B1D1A")
        XCTAssertEqual(GoldTheme(accentHex: "#000000").onAccentHex, "#F5F4EA")
        for accent in ["#000000", "#FFFFFF", "#777777", "#757575", "#FF0000", "#0000FF", "#BBBB00", "#C9A04F"] {
            let theme = GoldTheme(accentHex: accent)
            XCTAssertGreaterThanOrEqual(contrast(theme.resolvedAccentHex, theme.onAccentHex), 4.5, accent)
            XCTAssertGreaterThanOrEqual(contrast(theme.hoverHex, theme.onHoverHex), 4.5, theme.hoverHex)
        }
    }

    func testLockUsesDefaultAndUnlockRestoresThemeWithExistingImages() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let background = directory.appendingPathComponent("background.png")
        let logo = directory.appendingPathComponent("logo.png")
        try Data().write(to: background)
        try Data().write(to: logo)

        let saved = GoldTheme(accentHex: "00ff00", backgroundImage: background, logoImage: logo)
        XCTAssertEqual(saved.effective(unlocked: false), GoldTheme())
        XCTAssertEqual(
            saved.effective(unlocked: true),
            GoldTheme(accentHex: "#00FF00", backgroundImage: background, logoImage: logo)
        )

        try FileManager.default.removeItem(at: logo)
        XCTAssertNil(saved.effective(unlocked: true).logoImage)
        XCTAssertEqual(saved.effective(unlocked: true).backgroundImage, background)
        XCTAssertEqual(saved.logoImage, logo)
        let remoteLogo = try XCTUnwrap(URL(string: "https://example.com/logo.png"))
        XCTAssertEqual(
            GoldTheme(backgroundImage: directory, logoImage: remoteLogo).effective(unlocked: true),
            GoldTheme()
        )
    }

    func testStoreRoundTripsAndReplacesTheme() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = GoldThemeStore(directory: directory.appendingPathComponent("Theme"))
        XCTAssertNil(try store.load())

        let saved = GoldTheme(accentHex: "#AB12EF", logoImage: directory.appendingPathComponent("logo.png"))
        try store.save(saved)
        XCTAssertEqual(try store.load(), saved)

        let unsafe = URL(string: "file:///picture.png?private=fixture")!
        XCTAssertThrowsError(try store.save(GoldTheme(logoImage: unsafe)))
        XCTAssertThrowsError(try store.save(GoldTheme(backgroundImage: unsafe)))
        XCTAssertEqual(try store.load(), saved)
        try store.save(GoldTheme())
        XCTAssertEqual(try store.load(), GoldTheme())

        try Data("invalid".utf8).write(to: store.directory.appendingPathComponent("gold-theme.json"))
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? GoldThemeStoreError, .corrupt)
        }
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func contrast(_ first: String, _ second: String) -> Double {
        func luminance(_ hex: String) -> Double {
            let number = UInt32(hex.dropFirst(), radix: 16)!
            let weights = [0.2126, 0.7152, 0.0722]
            let shifts = [16, 8, 0]
            return zip(shifts, weights).reduce(0) { result, channel in
                let (shift, weight) = channel
                let fraction = Double((number >> shift) & 0xFF) / 255
                let linear = fraction <= 0.04045 ? fraction / 12.92 : pow((fraction + 0.055) / 1.055, 2.4)
                return result + linear * weight
            }
        }
        let values = [luminance(first), luminance(second)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }
}
