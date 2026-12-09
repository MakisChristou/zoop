import XCTest
import UserNotifications
@testable import Zoop

@MainActor final class MorningHeadsUpTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func testFreshnessUsesWakeTimeAndLocalWakeDate() {
        let wake = at("2026-03-29T08:30:00Z")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        XCTAssertTrue(MorningHeadsUp.fresh(wake, now: wake, since: wake, calendar: calendar))
        XCTAssertTrue(MorningHeadsUp.fresh(wake, now: wake.addingTimeInterval(10800), since: wake, calendar: calendar))
        for interval in [-1, 10801, 86400] {
            XCTAssertFalse(MorningHeadsUp.fresh(wake, now: wake.addingTimeInterval(Double(interval)), since: wake, calendar: calendar))
        }
        XCTAssertFalse(MorningHeadsUp.fresh(wake, now: wake, since: wake.addingTimeInterval(1), calendar: calendar))
        let beforeMidnight = at("2026-03-28T23:59:00Z")
        XCTAssertFalse(MorningHeadsUp.fresh(beforeMidnight, now: beforeMidnight.addingTimeInterval(120), since: beforeMidnight, calendar: calendar))
    }

    func testOnlyQualifiedFreshNightsNotifyOnceAcrossReloads() async throws {
        let name = "MorningHeadsUpTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        var now = at("2026-12-01T07:00:00Z")
        var wake = now
var state = "ready", unusual = true, day = "2026-12-01", zone = utc.identifier
        var issued: [UNNotificationRequest] = []
        var current = true
        var authorization = UNAuthorizationStatus.authorized
        let center = ReminderNotificationClient(authorization: { authorization }, pending: { [] }, delivered: { [] },
                                                add: { issued.append($0) }, removePending: { _ in }, removeDelivered: { _ in })
        func make() -> MorningHeadsUp {
            MorningHeadsUp(defaults: defaults, center: center, clock: { now }, zone: { self.utc }) { _,_,_ in
                let json: [String: Any] = ["version": 1, "day": day, "timezone": zone, "state": state,
                    "metrics": [], "observations": [], "timing": ["count": 0], "unusual_overnight": unusual,
                    "overnight_wake_at": ISO8601DateFormatter().string(from: wake)]
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                decoder.dateDecodingStrategy = .iso8601
                return try decoder.decode(MorningInsights.self, from: JSONSerialization.data(withJSONObject: json))
            }
        }
        var store = make()
        func poll() async {
            store.refresh(device: "strap", scope: "a") { current }
            await store.settled()
            now.addTimeInterval(301)
        }
        await poll()
        XCTAssertTrue(issued.isEmpty)
        store.setEnabled(true, scope: "a")
        await poll() // An old wake synced immediately after opting in.
        XCTAssertTrue(issued.isEmpty)
        wake = now; state = "updating"; await poll()
        state = "awaiting_sync"; unusual = false; await poll()
        state = "ready"
        unusual = true; day = "2026-11-30"; await poll()
        day = "2026-12-01"; zone = "America/New_York"; await poll()
        zone = utc.identifier; current = false; await poll()
        current = true; authorization = .denied; await poll()
        XCTAssertTrue(issued.isEmpty)
        authorization = .authorized; await poll()
        XCTAssertEqual(issued.count, 1)
        XCTAssertEqual(issued.first?.content.title, "Check your morning readings")
        XCTAssertEqual(issued.first?.content.userInfo["scope"] as? String, "a")
        store = make(); await poll()
        XCTAssertEqual(issued.count, 1)
        now = at("2026-12-02T08:00:00Z"); wake = now; day = "2026-12-02"; await poll()
        XCTAssertEqual(issued.count, 1)
        now = at("2026-12-04T08:00:00Z"); day = "2026-12-04"
        await poll() // A backfill arrives with a new response date but an old wake.
        XCTAssertEqual(issued.count, 1)
        wake = now; await poll()
        XCTAssertEqual(issued.count, 2)
        now = at("2026-12-06T08:00:00Z"); wake = now; day = "2026-12-06"
        unusual = false; await poll()
        unusual = true; await poll() // An old baseline correction changes today's settled result.
        XCTAssertEqual(issued.count, 2)
        XCTAssertFalse(store.enabled("b"))
        store.erase("a"); XCTAssertFalse(store.enabled("a"))
    }
}
