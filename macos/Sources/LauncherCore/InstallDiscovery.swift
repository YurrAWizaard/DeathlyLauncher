import Foundation

/// Candidates are for display in Settings only. A name and plist are not proof
/// of publisher identity, server region, or permission to execute anything.
public enum InstallStatus: Equatable, Sendable {
    case unsupported
    case notFound
    case invalidSelection
    case candidate(URL)
    case choose([URL])
    case savedLocationUnavailable(alternatives: [URL])
}

public struct InstallDiscovery: Sendable {
    private let roots: [URL]

    public init(roots: [URL] = FileManager.default.urls(
        for: .applicationDirectory, in: [.localDomainMask, .userDomainMask]
    )) {
        self.roots = roots
    }

    public func status(for version: GameVersion, saved: URL? = nil) -> InstallStatus {
        guard version.hasOfficialMacClient else { return .unsupported }
        if let saved {
            guard LauncherSettings.isLocalInstallLocation(saved) else { return .invalidSelection }
            if FileManager.default.fileExists(atPath: saved.path) {
                return validate(saved, for: version)
            }
        }
        let candidates = discover(version)
        if saved != nil { return .savedLocationUnavailable(alternatives: candidates) }
        switch candidates.count {
        case 0: return .notFound
        case 1: return .candidate(candidates[0])
        default: return .choose(candidates)
        }
    }

    public func validate(_ url: URL, for version: GameVersion) -> InstallStatus {
        guard version.hasOfficialMacClient else { return .unsupported }
        guard LauncherSettings.isLocalInstallLocation(url) else { return .invalidSelection }
        let bundle = url.standardizedFileURL.resolvingSymlinksInPath()
        guard bundle.pathExtension.lowercased() == "app" else { return .invalidSelection }
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard isRegularChild(plist, of: bundle),
              let handle = try? FileHandle(forReadingFrom: plist) else { return .invalidSelection }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 1_048_577), data.count <= 1_048_576,
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundlePackageType"] as? String == "APPL",
              let name = info["CFBundleName"] as? String ?? info["CFBundleDisplayName"] as? String,
              name.caseInsensitiveCompare(version.game) == .orderedSame,
              let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty,
              let executable = info["CFBundleExecutable"] as? String,
              !executable.isEmpty, !executable.contains("/"), !executable.utf8.contains(0)
        else { return .invalidSelection }
        let binary = bundle.appendingPathComponent("Contents/MacOS").appendingPathComponent(executable)
        guard isRegularChild(binary, of: bundle),
              FileManager.default.isExecutableFile(atPath: binary.path) else { return .invalidSelection }
        return .candidate(bundle)
    }

    private func isRegularChild(_ file: URL, of bundle: URL) -> Bool {
        let resolved = file.resolvingSymlinksInPath()
        return resolved.path.hasPrefix(bundle.path + "/") &&
            (try? resolved.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    private func discover(_ version: GameVersion) -> [URL] {
        var matches = Set<URL>()
        for root in roots where LauncherSettings.isLocalInstallLocation(root) {
            guard let entries = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in entries {
                guard url.pathExtension.lowercased() == "app" else { continue }
                entries.skipDescendants()
                if case let .candidate(bundle) = validate(url, for: version) {
                    matches.insert(bundle)
                }
            }
        }
        return matches.sorted { $0.path < $1.path }
    }
}
