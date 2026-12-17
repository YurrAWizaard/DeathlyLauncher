import Foundation
import XCTest
@testable import LauncherCore

final class EventsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_789_948_800)
    private let cachedEvent = """
        {"kind":"raid","name":"Cabal's Revenge Raid","unix_ts":1789430400,"guild":"Deathly Warriors",
         "duration":"1.5h","link":"https://discord.com/channels/1/2/3"}
        """
    private let raid = """
        {"kind":"raid","name":"Blighted Veil Raid","unix_ts":1789946100}
        """
    private let goldKey = """
        {"kind":"goldkey","name":"Darkmoor Gold Key","unix_ts":1790200800}
        """

    func testCacheFreshness() {
        XCTAssertFalse(EventsStore.isFresh(nil, now: now))
        XCTAssertFalse(EventsStore.isFresh("not a date", now: now))
        XCTAssertTrue(EventsStore.isFresh(timestamp(hoursAgo: 1), now: now))
        XCTAssertTrue(EventsStore.isFresh(timestamp(hoursAgo: 23.5), now: now))
        XCTAssertFalse(EventsStore.isFresh(timestamp(hoursAgo: 24), now: now))
        XCTAssertFalse(EventsStore.isFresh(timestamp(hoursAgo: 25), now: now))
        XCTAssertFalse(EventsStore.isFresh(timestamp(hoursAgo: -1), now: now))
        XCTAssertTrue(EventsStore.isFresh("2026-09-20T23:59:59.1234567Z", now: now))
    }

    func testJoiningWeeksPreservesOrderAndRejectsUnverifiedNextWeek() throws {
        let current = try week("""
            {"week_start":1789344000,"week_end":1789948799,"events":[\(raid),null]}
            """)
        let next = try week("""
            {"week_start":1789948800,"week_end":1790553599,"events":[\(goldKey)]}
            """)
        XCTAssertEqual(current.joined(with: next).map(\.name), ["Blighted Veil Raid", "Darkmoor Gold Key"])
        XCTAssertEqual(current.joined(with: current).map(\.name), ["Blighted Veil Raid"])
        let missingStart = try week("{\"events\":[\(goldKey)]}")
        XCTAssertEqual(current.joined(with: missingStart).map(\.name), ["Blighted Veil Raid"])
        let earlierStart = try week("{\"week_start\":1,\"events\":[\(goldKey)]}")
        XCTAssertEqual(current.joined(with: earlierStart).map(\.name), ["Blighted Veil Raid"])
        let emptyNext = try week(#"{"week_start":1789948800,"events":[]}"#)
        XCTAssertEqual(current.joined(with: emptyNext).map(\.name), ["Blighted Veil Raid"])
        let emptyCurrent = try week(#"{"week_start":1789344000,"events":[]}"#)
        XCTAssertEqual(emptyCurrent.joined(with: next).map(\.name), ["Darkmoor Gold Key"])
        let missingEvents = try week(#"{"week_start":1}"#)
        XCTAssertTrue(missingEvents.joined(with: nil).isEmpty)
        XCTAssertEqual(missingStart.joined(with: next).map(\.name), ["Darkmoor Gold Key"])
    }

    func testCacheRoundTripAndFreshCacheSkipsRequestsAndWrites() async throws {
        let cache = try temporaryCache()
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.path))
        let requests = Network { url in
            if url.query == nil { return "{\"week_start\":1,\"events\":[\(self.cachedEvent)]}" }
            return #"{"week_start":2,"events":[]}"#
        }
        let result = await store(cache, requests: requests).refresh()
        XCTAssertTrue(result.warnings.isEmpty)
        XCTAssertEqual(result.events.map(\.name), ["Cabal's Revenge Raid"])
        XCTAssertEqual(result.events.first?.guild, "Deathly Warriors")
        XCTAssertEqual(result.events.first?.duration, "1.5h")
        XCTAssertEqual(result.events.first?.link?.absoluteString, "https://discord.com/channels/1/2/3")
        XCTAssertFalse(try Data(contentsOf: cache).starts(with: [0xEF, 0xBB, 0xBF]))

        let recordedDate = Date(timeIntervalSince1970: 1_000)
        try FileManager.default.setAttributes([.modificationDate: recordedDate], ofItemAtPath: cache.path)
        let nextRun = await store(cache, requests: requests).refresh()
        XCTAssertEqual(nextRun, result)
        let attributes = try FileManager.default.attributesOfItem(atPath: cache.path)
        XCTAssertEqual(attributes[.modificationDate] as? Date, recordedDate)
        let urls = await requests.urls
        XCTAssertEqual(Set(urls.map(\.absoluteString)), [
            "https://fullstackprogrammer.net/api/events",
            "https://fullstackprogrammer.net/api/events?week_offset=1"
        ])
        XCTAssertEqual(urls.count, 2)
    }

    func testOfflineFallbackAndPersistentRateLimit() async throws {
        let cache = try temporaryCache()
        let stale = "{\"fetchedAt\":\"\(timestamp(hoursAgo: 72))\",\"events\":[\(cachedEvent)]}"
        try Data(stale.utf8).write(to: cache)
        let requests = Network { _ in throw URLError(.notConnectedToInternet) }
        let initial = await store(cache, requests: requests).refresh()
        XCTAssertEqual(initial.events.map(\.name), ["Cabal's Revenge Raid"])
        XCTAssertEqual(initial.warnings, [.offline])

        let withinCap = await store(cache, requests: requests, at: now.addingTimeInterval(23.5 * 3_600)).refresh()
        XCTAssertEqual(withinCap, initial)
        let firstAttempt = await requests.urls
        XCTAssertEqual(firstAttempt.count, 2)

        let afterCap = await store(cache, requests: requests, at: now.addingTimeInterval(24 * 3_600)).refresh()
        XCTAssertEqual(afterCap, initial)
        let retry = await requests.urls
        XCTAssertEqual(retry.count, 4)
    }

    func testOfflineWithoutCacheAndCorruptCache() async throws {
        let cache = try temporaryCache()
        let requests = Network { _ in throw URLError(.notConnectedToInternet) }

        let noCache = await store(cache, requests: requests).refresh()
        XCTAssertTrue(noCache.events.isEmpty)
        XCTAssertEqual(noCache.warnings, [.offline])

        try Data("{ this is not json".utf8).write(to: cache)
        let corrupt = await store(cache, requests: requests).refresh()
        XCTAssertTrue(corrupt.events.isEmpty)
        XCTAssertEqual(corrupt.warnings, [.cacheUnreadable, .offline])
    }

    func testMissingOrInvalidTimestampStillPreservesCachedEventsOnFailure() async throws {
        let cache = try temporaryCache()
        let requests = Network { _ in throw URLError(.timedOut) }
        let legacyFiles = [
            "{\"events\":[\(cachedEvent)]}",
            "{\"fetchedAt\":\"not a date\",\"events\":[\(cachedEvent)]}"
        ]
        for legacyFile in legacyFiles {
            try Data(legacyFile.utf8).write(to: cache)
            let result = await store(cache, requests: requests).refresh()
            XCTAssertEqual(result.events.map(\.name), ["Cabal's Revenge Raid"])
            XCTAssertEqual(result.warnings, [.timedOut])
        }
        let urls = await requests.urls
        XCTAssertEqual(urls.count, 4)
    }

    func testMalformedPayloadIsReportedWithoutRawResponse() async throws {
        let cache = try temporaryCache()
        let requests = Network { _ in "{nonpublic server details" }
        let result = await store(cache, requests: requests).refresh()
        XCTAssertTrue(result.events.isEmpty)
        XCTAssertEqual(result.warnings, [.invalidResponse])
    }

    func testConcurrentRefreshesShareThePairOfParallelRequests() async throws {
        let cache = try temporaryCache()
        let requests = Network(delay: true) { _ in "{}" }
        let events = store(cache, requests: requests)
        async let first = events.refresh()
        async let second = events.refresh()
        let (firstResult, secondResult) = await (first, second)
        XCTAssertEqual(firstResult, secondResult)
        XCTAssertTrue(firstResult.warnings.isEmpty)
        let urls = await requests.urls
        let peak = await requests.peak
        XCTAssertEqual(urls.count, 2)
        XCTAssertEqual(peak, 2)
    }

    func testAttemptIsPersistedBeforeRequestsStart() async throws {
        let cache = try temporaryCache()
        let firstRequests = Network(suspended: true) { _ in "{}" }
        let reopenedRequests = Network { _ in "{}" }
        let firstStore = store(cache, requests: firstRequests)

        let refresh = Task { await firstStore.refresh() }
        await firstRequests.waitUntilStarted()
        let reopened = await store(cache, requests: reopenedRequests).refresh()
        let urls = await reopenedRequests.urls
        XCTAssertTrue(urls.isEmpty)
        XCTAssertEqual(reopened.warnings, [.requestFailed])
        await firstRequests.resume()
        let completed = await refresh.value
        XCTAssertTrue(completed.warnings.isEmpty)
    }

    func testUnwritableCacheDoesNotSendUngatedRequests() async throws {
        let cache = try temporaryCache()
        let directoryBlock = cache.deletingLastPathComponent().appendingPathComponent("file")
        try Data().write(to: directoryBlock)
        let requests = Network { _ in "{}" }
        let result = await store(directoryBlock.appendingPathComponent("events.json"), requests: requests).refresh()
        XCTAssertTrue(result.warnings.contains(.cacheUnwritable))
        let urls = await requests.urls
        XCTAssertTrue(urls.isEmpty)
    }

    func testHTTPSLinksAndLocalDates() throws {
        let dates = try week("""
            {"events":[{"kind":"raid","name":"Time","unix_ts":1767227400,"guild":"Unknown","duration":"unknown"}]}
            """)
        let event = try XCTUnwrap(dates.events?.first ?? nil)
        let locale = Locale(identifier: "en_US")
        let utc = TimeZone(secondsFromGMT: 0)!
        let california = TimeZone(identifier: "America/Los_Angeles")!
        XCTAssertTrue(event.formattedDate(timeZone: utc, locale: locale).contains("Jan 1"))
        XCTAssertTrue(event.formattedDate(timeZone: california, locale: locale).contains("Dec 31"))
        XCTAssertNil(event.guild)
        XCTAssertNil(event.duration)

        for link in ["http://example.org", "file:///tmp/events", "javascript:alert(1)", "https:///no-host",
                     "https://user:password@example.org", "//example.org"] {
            let payload = """
                {"events":[{"kind":"raid","name":"Link","unix_ts":1,"link":"\(link)"}]}
                """
            let event = try XCTUnwrap(week(payload).events?.first ?? nil)
            XCTAssertNil(event.link, link)
        }
    }

    private func timestamp(hoursAgo: Double) -> String {
        ISO8601DateFormatter().string(from: now.addingTimeInterval(-hoursAgo * 3_600))
    }

    private func week(_ json: String) throws -> EventWeek {
        try JSONDecoder().decode(EventWeek.self, from: Data(json.utf8))
    }

    private func temporaryCache() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("events.json")
    }

    private func store(_ cache: URL, requests: Network, at date: Date? = nil) -> EventsStore {
        let time = date ?? now
        return EventsStore(cacheURL: cache, clock: { time }, fetch: { try await requests.fetch($0) })
    }
}

private actor Network {
    private(set) var urls: [URL] = []
    private(set) var peak = 0
    private var active = 0
    private let delay: Bool
    private let response: (URL) throws -> String
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var suspended: Bool
    private var requestWaiters: [CheckedContinuation<Void, Never>] = []

    init(delay: Bool = false, suspended: Bool = false, response: @escaping (URL) throws -> String) {
        self.delay = delay
        self.suspended = suspended
        self.response = response
    }

    func fetch(_ url: URL) async throws -> Data {
        urls.append(url)
        for waiter in startWaiters { waiter.resume() }
        startWaiters.removeAll()
        active += 1
        peak = max(peak, active)
        defer { active -= 1 }
        if delay { try await Task.sleep(nanoseconds: 100_000_000) }
        if suspended { await withCheckedContinuation { requestWaiters.append($0) } }
        return Data(try response(url).utf8)
    }

    func waitUntilStarted() async {
        guard urls.isEmpty else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func resume() {
        suspended = false
        for waiter in requestWaiters { waiter.resume() }
        requestWaiters.removeAll()
    }
}
