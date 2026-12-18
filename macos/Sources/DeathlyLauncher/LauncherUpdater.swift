#if os(macOS)
import AppKit
import LauncherCore
import Sparkle
import SwiftUI

@MainActor
final class LauncherUpdater: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var availableVersion: String?
    @Published private(set) var message: String?
    private var release: MacRelease?
    private var verifiedSignature: String?
    private var controller: SPUStandardUpdaterController?
    private var busy = false
    private let defaults = UserDefaults.standard

    // Cache only GitHub's public version metadata. Revalidate before starting a download.
    func check() async {
        guard !busy, let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32 else { return }
        busy = true
        defer { busy = false }
        do {
            release = try await MacRelease.daily(installed: installed, defaults: defaults)
            availableVersion = release?.version
        } catch {
            message = "Could not check for launcher updates."
        }
    }

    func install() {
        guard !busy, let release,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String else { return }
        busy = true
        availableVersion = nil
        message = "Downloading launcher update..."
        Task {
            do {
                verifiedSignature = try await release.verifiedSignature(publicKey: key)
                if controller == nil {
                    let candidate = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
                    try candidate.updater.start()
                    controller = candidate
                }
                guard let updater = controller?.updater, updater.canCheckForUpdates else {
                    throw MacRelease.Failure.unavailable
                }
                updater.checkForUpdates()
            } catch {
                finish(failed: true)
            }
        }
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        // Sparkle downloads from HTTPS itself. Pin the exact Ed25519 signature
        // validated over the size- and SHA-checked GitHub bytes. Sparkle verifies
        // this signature again before extraction, so changed bytes cannot install.
        guard busy, let verifiedSignature, let release,
              let enclosure = item.propertiesDictionary["enclosure"] as? [String: Any],
              release.matchesFeed(url: item.fileURL, version: item.displayVersionString,
                                  size: item.contentLength, signature: enclosure["sparkle:edSignature"] as? String,
                                  verified: verifiedSignature)
        else { throw MacRelease.Failure.invalidDownload }
    }

    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate item: SUAppcastItem) -> Bool { false }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        finish(failed: error != nil)
    }

    private func finish(failed: Bool) {
        verifiedSignature = nil
        busy = false
        availableVersion = release?.version
        message = failed ? "The launcher update failed. Your current version is still installed." : "Ready."
    }
}
#endif
