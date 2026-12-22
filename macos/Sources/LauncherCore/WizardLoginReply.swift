import Foundation

/// Reads complete lines written after the submission boundary. Both games use
/// the login response format recognized by the Windows quick sign-in route.
struct WizardLoginReply: Sendable {
    enum Result: Equatable {
        case accepted
        case refused
        case outdated
    }

    private static let limit: UInt64 = 4 * 1024 * 1024
    private let snapshot: ClientLogSnapshot

    init?(log: URL) {
        guard let snapshot = ClientLogSnapshot(log: log) else { return nil }
        self.snapshot = snapshot
    }

    init?(bin: URL, game: GameVersion) {
        guard let snapshot = ClientLogSnapshot(bin: bin, game: game), snapshot.hasFiles else { return nil }
        self.snapshot = snapshot
    }

    func result() -> Result? {
        guard let streams = snapshot.freshLines(limit: Self.limit, allowReset: false) else { return nil }
        var results: [Result] = []
        for lines in streams {
            var code: Int?
            var outdated = false
            for line in lines {
                if line.range(of: "client is out of date", options: .caseInsensitive) != nil {
                    outdated = true
                }
                if let match = line.range(of: #"LOGIN RESPONSE: Error=[0-9]+\b"#, options: .regularExpression),
                   let value = Int(line[match].split(separator: "=").last ?? "") {
                    // Within one stream, refusal wins over success. An update
                    // message takes precedence over either login response.
                    if code == nil || code == 0 { code = value }
                }
            }
            if outdated { results.append(.outdated) }
            else if let code { results.append(code == 0 ? .accepted : .refused) }
        }
        // Separate log streams cannot be tied to a single submission.
        return results.count == 1 ? results[0] : nil
    }
}
