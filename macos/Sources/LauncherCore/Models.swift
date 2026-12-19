import Foundation

public enum AppScale: Int, Codable, CaseIterable, Sendable {
    case system = 0, percent90 = 90, percent100 = 100
    case percent110 = 110, percent125 = 125, percent150 = 150

    public var label: String { self == .system ? "Follow macOS" : "\(rawValue)%" }
}

public enum GameVersion: String, Codable, CaseIterable, Sendable {
    case wizardUS, wizardEU, pirateUS

    public var game: String { self == .pirateUS ? "Pirate101" : "Wizard101" }
    public var region: String { self == .wizardEU ? "EU" : "US" }
    public var label: String { "\(game) \(region)" }
    public var hasOfficialMacClient: Bool { self != .wizardEU }
}
