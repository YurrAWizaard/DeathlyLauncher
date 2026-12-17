import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct GuildEvent: Codable, Equatable, Sendable {
    public let kind: String
    public let name: String
    public let unixTimestamp: Int64
    private let guildName: String?
    private let eventDuration: String?
    private let linkText: String?

    enum CodingKeys: String, CodingKey {
        case kind, name
        case unixTimestamp = "unix_ts"
        case guildName = "guild"
        case eventDuration = "duration"
        case linkText = "link"
    }

    public var date: Date { Date(timeIntervalSince1970: TimeInterval(unixTimestamp)) }
    public var guild: String? { Self.displayValue(guildName) }
    public var duration: String? { Self.displayValue(eventDuration) }

    public var link: URL? {
        guard let linkText,
              let parsed = URLComponents(string: linkText),
              parsed.scheme?.lowercased() == "https",
              let host = parsed.host, !host.isEmpty,
              parsed.user == nil, parsed.password == nil else { return nil }
        return parsed.url
    }

    public func formattedDate(timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE MMM d jm")
        return formatter.string(from: date)
    }

    private static func displayValue(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value.caseInsensitiveCompare("Unknown") != .orderedSame else {
            return nil
        }
        return value
    }
}

public enum EventsWarning: String, Error, Codable, Sendable {
    case cacheUnreadable = "The saved guild events could not be read."
    case cacheUnwritable = "The guild events cache could not be saved."
    case offline = "Guild events are unavailable while offline."
    case timedOut = "The guild events request timed out."
    case invalidResponse = "The guild events service returned an invalid response."
    case requestFailed = "The guild events request failed."
}

public struct EventsResult: Equatable, Sendable {
    public let events: [GuildEvent]
    public let warnings: [EventsWarning]
}

struct EventWeek: Decodable {
    let weekStart: Int64?
    let events: [GuildEvent?]?

    enum CodingKeys: String, CodingKey {
        case weekStart = "week_start"
        case events
    }

    func joined(with next: EventWeek?) -> [GuildEvent] {
        let current = events?.compactMap { $0 } ?? []
        guard let weekStart, let nextStart = next?.weekStart, nextStart > weekStart else {
            return current
        }
        return current + (next?.events?.compactMap { $0 } ?? [])
    }
}

private struct EventsCache: Codable {
    // Keep event rows usable when a cache from an earlier run lacks valid timestamps.
    var fetchedAt: String?
    var attemptedAt: String?
    var events: [GuildEvent]?
    var failure: EventsWarning?
}

public actor EventsStore {
    public typealias Fetch = @Sendable (URL) async throws -> Data

    private static let currentWeekURL = URL(string: "https://fullstackprogrammer.net/api/events")!
    private static let nextWeekURL = URL(string: "https://fullstackprogrammer.net/api/events?week_offset=1")!
    private static let refreshInterval: TimeInterval = 24 * 60 * 60

    private let cacheURL: URL
    private let clock: @Sendable () -> Date
    private let fetch: Fetch
    private var inFlight: Task<EventsResult, Never>?
    private var unsavedCache: EventsCache?

    public init(cacheURL: URL, clock: @escaping @Sendable () -> Date = { Date() }, fetch: Fetch? = nil) {
        self.cacheURL = cacheURL
        self.clock = clock
        self.fetch = fetch ?? { try await Self.download($0) }
    }

    public func refresh() async -> EventsResult {
        if let inFlight { return await inFlight.value }
        let task = Task { await refreshOnce() }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }

    private func refreshOnce() async -> EventsResult {
        var warnings: [EventsWarning] = []
        var cache: EventsCache
        if let unsavedCache {
            cache = unsavedCache
        } else {
            do {
                cache = try JSONDecoder().decode(EventsCache.self, from: Data(contentsOf: cacheURL))
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                cache = EventsCache()
            } catch {
                cache = EventsCache()
                warnings.append(.cacheUnreadable)
            }
        }

        let now = clock()
        if Self.isFresh(cache.attemptedAt, now: now) || Self.isFresh(cache.fetchedAt, now: now) {
            if let failure = cache.failure { warnings.append(failure) }
            if unsavedCache != nil { warnings.append(.cacheUnwritable) }
            return EventsResult(events: cache.events ?? [], warnings: warnings)
        }

        // Write the gate before starting either request so an interrupted refresh
        // or a network failure cannot trigger another request on the next launch.
        cache.attemptedAt = Self.timestamp(now)
        cache.failure = .requestFailed
        do {
            try save(cache)
            unsavedCache = nil
        } catch {
            warnings.append(.cacheUnwritable)
            return EventsResult(events: cache.events ?? [], warnings: warnings)
        }

        do {
            async let current = week(at: Self.currentWeekURL)
            async let next = week(at: Self.nextWeekURL)
            let (currentWeek, nextWeek) = try await (current, next)
            cache.events = currentWeek.joined(with: nextWeek)
            cache.fetchedAt = Self.timestamp(clock())
            cache.failure = nil
        } catch {
            let warning = Self.warning(for: error)
            cache.failure = warning
            warnings.append(warning)
        }
        do {
            try save(cache)
        } catch {
            unsavedCache = cache
            warnings.append(.cacheUnwritable)
        }
        return EventsResult(events: cache.events ?? [], warnings: warnings)
    }

    static func isFresh(_ timestamp: String?, now: Date) -> Bool {
        guard let timestamp else { return false }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = formatter.date(from: timestamp)
        if date == nil {
            formatter.formatOptions = [.withInternetDateTime]
            date = formatter.date(from: timestamp)
        }
        guard let date else { return false }
        let age = now.timeIntervalSince(date)
        return age >= 0 && age < refreshInterval
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private func save(_ cache: EventsCache) throws {
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
    }

    private func week(at url: URL) async throws -> EventWeek {
        let data = try await fetch(url)
        do {
            return try JSONDecoder().decode(EventWeek.self, from: data)
        } catch {
            throw EventsWarning.invalidResponse
        }
    }

    private static func warning(for error: Error) -> EventsWarning {
        if let warning = error as? EventsWarning { return warning }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost: return .offline
        case .timedOut: return .timedOut
        default: return .requestFailed
        }
    }

    private static func download(_ url: URL) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 5
        let session = URLSession(configuration: config, delegate: NoEventsRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let (body, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw EventsWarning.invalidResponse
        }
        return body
    }
}

private final class NoEventsRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
