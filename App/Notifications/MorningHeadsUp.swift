import Foundation
import Observation
import UserNotifications
import ZoopData

/// Checks today's authoritative brief whenever iOS gives Zoop time to run.
@MainActor @Observable final class MorningHeadsUp {
    private let defaults: UserDefaults
    private let center: ReminderNotificationClient
    private let clock: () -> Date
    private let zone: () -> TimeZone
    private let fetch: (String, Date, String) async throws -> MorningInsights
    private var revision = 0
    @ObservationIgnored private var currentTask: Task<Void, Never>?
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var activeScope: String?
    static let freshWindow: TimeInterval = 3 * 3600

    init(defaults: UserDefaults = .standard, center: ReminderNotificationClient = .live,
         clock: @escaping () -> Date = Date.init, zone: @escaping () -> TimeZone = { .current },
         fetch: @escaping (String, Date, String) async throws -> MorningInsights = { try await ZoopAPI.morningInsights(deviceId: $0, day: $1, timezone: $2) }) {
        self.defaults = defaults; self.center = center; self.clock = clock; self.zone = zone; self.fetch = fetch
    }

    private func key(_ scope: String) -> String { "morningHeadsUp." + scope }
    private func since(_ scope: String) -> Date? { defaults.object(forKey: key(scope)) as? Date }
    func enabled(_ scope: String) -> Bool {
        _ = revision
        return !scope.isEmpty && since(scope) != nil
    }
    func setEnabled(_ value: Bool, scope: String) {
        guard !scope.isEmpty, enabled(scope) != value else { return }
        currentTask?.cancel(); currentTask = nil; lastAttempt = nil
        if value { defaults.set(clock(), forKey: key(scope)) }
        else { defaults.removeObject(forKey: key(scope)); clearNotification(scope) }
        revision += 1
    }
    private func clearNotification(_ scope: String) {
        let ids = ["zoop.morning." + scope]
        center.removePending(ids); center.removeDelivered(ids)
    }
    func erase(_ scope: String) {
        setEnabled(false, scope: scope)
        defaults.removeObject(forKey: key(scope) + ".lastNight")
        defaults.removeObject(forKey: key(scope) + ".quietDay")
    }

    func refresh(device: String, scope: String, isCurrent: @escaping () -> Bool) {
        if activeScope != scope {
            if let previous = activeScope { clearNotification(previous) }
            activeScope = scope; currentTask?.cancel(); currentTask = nil; lastAttempt = nil
        }
        let now = clock()
        guard !device.isEmpty, !scope.isEmpty, let optedIn = since(scope), currentTask == nil,
              lastAttempt.map({ now.timeIntervalSince($0) >= 300 || now < $0 }) ?? true else { return }
        let timezone = zone()
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timezone
        let today = DayKey.string(now, timeZone: timezone)
        guard (5..<15).contains(calendar.component(.hour, from: now)),
              defaults.string(forKey: key(scope) + ".quietDay") != today else { return }
        if let sent = defaults.object(forKey: key(scope) + ".lastNight") as? Date,
           calendar.isDate(sent, inSameDayAs: now) { return }
        lastAttempt = now
        currentTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { currentTask = nil } }
            @MainActor func valid() -> Bool { !Task.isCancelled && isCurrent() && since(scope) == optedIn && zone() == timezone }
            do {
                guard valid() else { return }
                let brief = try await fetch(device, now, timezone.identifier)
                guard valid(), let wake = brief.overnightWakeAt, brief.state == "ready",
                      brief.timezone == timezone.identifier, brief.day == DayKey.string(wake, timeZone: timezone),
                      Self.fresh(wake, now: clock(), since: optedIn, calendar: calendar) else { return }
                let quiet = key(scope) + ".quietDay"
                guard brief.unusualOvernight == true else {
                    defaults.set(brief.day, forKey: quiet)
                    return
                }
                // A historical correction may change a settled morning from quiet to unusual.
                guard defaults.string(forKey: quiet) != brief.day else { return }
                let receipt = key(scope) + ".lastNight"
                if let last = defaults.object(forKey: receipt) as? Date {
                    if calendar.isDate(last, inSameDayAs: wake) || last > wake { return }
                    if let yesterday = calendar.date(byAdding: .day, value: -1, to: wake),
                       calendar.isDate(last, inSameDayAs: yesterday) {
                        defaults.set(wake, forKey: receipt)
                        return
                    }
                }
                let permission = await center.authorization()
                guard valid(), permission == .authorized || permission == .provisional,
                      Self.fresh(wake, now: clock(), since: optedIn, calendar: calendar) else { return }
                let content = UNMutableNotificationContent()
                content.title = "Check your morning readings"
                content.userInfo = ["destination": "morning", "scope": scope, "id": Int64(wake.timeIntervalSince1970)]
                let identifier = "zoop.morning." + scope
                try await center.add(.init(identifier: identifier, content: content, trigger: nil))
                guard valid() else { clearNotification(scope); return }
                defaults.set(wake, forKey: receipt)
            } catch { /* Retry on the next sync or foreground check. */ }
        }
    }

    func settled() async { await currentTask?.value }

    static func fresh(_ wake: Date, now: Date, since: Date, calendar: Calendar) -> Bool {
        let age = now.timeIntervalSince(wake)
        return wake >= since && age >= 0 && age <= freshWindow && calendar.isDate(wake, inSameDayAs: now)
            && (5..<15).contains(calendar.component(.hour, from: now))
    }
}
