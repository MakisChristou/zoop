import Foundation
import Observation
import ZoopData

/// Daily analysis is keyed by the profile's exact timezone name, even for
/// zones with the same offset. Keep the server name alongside Foundation's zone.
struct ReportingZone: Equatable, Sendable {
    let identifier: String
    let timeZone: TimeZone

    init(_ name: String? = nil, fallback: TimeZone = .current) {
        if let name, let zone = TimeZone(identifier: name) {
            identifier = name
            timeZone = zone
        } else {
            identifier = fallback.identifier
            timeZone = fallback
        }
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = Calendar.current.firstWeekday
        calendar.timeZone = timeZone
        return calendar
    }

    func key(_ date: Date) -> String { DayKey.string(date, timeZone: timeZone) }
    func date(_ key: String) -> Date? { DayKey.date(key, timeZone: timeZone) }
}

@MainActor @Observable final class ReportingZoneStore {
    private var scope = ""
    private var name: String?
    @ObservationIgnored private var request = UUID()

    func zone(for scope: String) -> ReportingZone {
        ReportingZone(self.scope == scope ? name : nil)
    }

    func reload(scope: String, fetch: () async throws -> String?) async {
        let id = UUID()
        request = id
        if self.scope != scope {
            self.scope = scope
            name = nil
        }
        guard !scope.isEmpty else { return }
        do {
            let result = try await fetch()
            guard request == id, !Task.isCancelled else { return }
            name = result
        } catch {
            // A transient failure shouldn't move an existing account to another day.
        }
    }
}
