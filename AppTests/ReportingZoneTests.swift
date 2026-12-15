import XCTest
@testable import Zoop

@MainActor final class ReportingZoneTests: XCTestCase {
    func testAthensAndNicosiaAreDifferentAnalysisKeysEvenWithIdenticalMidnight() throws {
        let athens = try XCTUnwrap(TimeZone(identifier: "Europe/Athens"))
        let home = ReportingZone("Asia/Nicosia", fallback: athens)
        let local = ReportingZone(fallback: athens)
        let day = try XCTUnwrap(home.date("2026-12-15"))
        XCTAssertEqual(day, local.date("2026-12-15"))
        XCTAssertNotEqual(home, local)
        XCTAssertEqual(home.identifier, "Asia/Nicosia")
        XCTAssertEqual(home.key(day), "2026-12-15")
        XCTAssertEqual(ReportingZone("UTC").identifier, "UTC")
    }

    func testDayBoundaryFollowsTheSavedCalendarWhileAbroad() throws {
        let phone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let zone = ReportingZone("Asia/Nicosia", fallback: phone)
        let midnight = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-15T22:00:00Z"))
        XCTAssertEqual(zone.key(midnight.addingTimeInterval(-1)), "2026-12-15")
        XCTAssertEqual(zone.key(midnight), "2026-12-16")
        XCTAssertEqual(ReportingZone(fallback: phone).key(midnight), "2026-12-15")
        XCTAssertEqual(zone.calendar.startOfDay(for: midnight), midnight)
        for (day, hours) in [("2026-03-29", 23), ("2026-10-25", 25)] {
            let start = try XCTUnwrap(zone.date(day))
            let end = try XCTUnwrap(zone.calendar.date(byAdding: .day, value: 1, to: start))
            XCTAssertEqual(end.timeIntervalSince(start), Double(hours * 3600))
        }
    }

    func testScopeAndFailureHandling() async {
        let store = ReportingZoneStore()
        await store.reload(scope: "one") { "Asia/Nicosia" }
        await store.reload(scope: "one") { throw URLError(.timedOut) }
        XCTAssertEqual(store.zone(for: "one").identifier, "Asia/Nicosia")
        XCTAssertEqual(store.zone(for: "two"), ReportingZone())
        await store.reload(scope: "two") { throw URLError(.timedOut) }
        XCTAssertEqual(store.zone(for: "one"), ReportingZone())
        await store.reload(scope: "two") { "UTC" }
        await store.reload(scope: "two") { nil }
        XCTAssertEqual(store.zone(for: "two"), ReportingZone())
    }

    func testLateProfileCannotReplaceNewerAccount() async {
        let store = ReportingZoneStore()
        await store.reload(scope: "first") {
            await store.reload(scope: "second") { "America/New_York" }
            return "Asia/Nicosia"
        }
        XCTAssertEqual(store.zone(for: "first"), ReportingZone())
        XCTAssertEqual(store.zone(for: "second").identifier, "America/New_York")
    }
}
