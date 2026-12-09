import SwiftUI

/// The Today prompt is optional. The private journal remains available in Morning insights.
struct MorningCheckInView: View {
    enum Placement { case prompt, journal }
    private enum Feeling: String, Codable, CaseIterable {
        case fine, off
        var title: String { self == .fine ? "Feel fine" : "Feel off" }
        var recorded: String { self == .fine ? "Felt fine" : "Felt off" }
    }
    private struct Entry: Decodable { let feeling: Feeling? }
    let scope: MorningInsightsStore.Scope
    let placement: Placement
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage private var hiddenDay: String
    @State private var entry: Entry?
    @State private var saving = false
    @State private var failed = false
    private var day: String { ZoopAPI.SleepSession.day(scope.day, timezone: scope.timezone) }
    private var today: Bool { day == ZoopAPI.SleepSession.day(Date(), timezone: scope.timezone) }
    private var path: String { "v1/devices/\(scope.device)/days/\(day)/morning-check-in" }

    init(scope: MorningInsightsStore.Scope, placement: Placement) {
        self.scope = scope
        self.placement = placement
        let accountDevice = Settings.healthScope(device: scope.device)
        _hiddenDay = AppStorage(wrappedValue: "", Settings.morningCheckInHiddenDayKey(accountDevice))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let entry {
                if placement == .prompt {
                    if today && hiddenDay != day && entry.feeling == nil { prompt }
                } else if today {
                    Menu {
                        ForEach(Feeling.allCases, id: \.self) { feeling in
                            Button(feeling.title) { Task { await save(feeling) } }
                        }
                    } label: {
                        HStack {
                            Text("Morning check-in")
                            Spacer()
                            if saving { ProgressView().controlSize(.small) }
                            else { Text(entry.feeling?.recorded ?? "Add") }
                            Image(systemName: "chevron.up.chevron.down").font(ZoopType.caption)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .disabled(saving)
                    .accessibilityIdentifier("morningJournal")
                } else if let feeling = entry.feeling {
                    Label(feeling.recorded, systemImage: "checkmark")
                }
                if failed { Text("Couldn’t save. Tap your choice to retry.").font(ZoopType.footnote) }
            } else if failed && placement == .journal {
                Button("Couldn’t load your check-in. Retry") { Task { await load() } }.frame(minHeight: 44)
            }
        }
        .font(ZoopType.subheadline).foregroundStyle(ZoopStyle.secondary).buttonStyle(.plain)
        .task { await load() }
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack {
                Text("How are you feeling?")
                Spacer()
                if saving { ProgressView().controlSize(.small).accessibilityLabel("Saving check-in") }
                Button("Skip") { failed = false; hiddenDay = day }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Skip today’s check-in").accessibilityIdentifier("skipMorningCheckIn")
            }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ForEach(Feeling.allCases, id: \.self) { feeling in
                    Button { Task { await save(feeling) } } label: {
                        Text(feeling.title).font(ZoopType.headline).frame(maxWidth: .infinity, minHeight: 44)
                            .overlay { RoundedRectangle(cornerRadius: 10).stroke(ZoopStyle.secondary.opacity(0.45), lineWidth: 0.8) }
                    }.accessibilityIdentifier("morningFeeling-" + feeling.rawValue)
                }
            }
        }.disabled(saving)
    }

    private func load() async {
        guard !scope.device.isEmpty, Settings.connectionID == scope.connection,
              placement == .journal || (today && hiddenDay != day) else { return }
        do {
            let response: Entry = try await ZoopAPI.get(path)
            guard !Task.isCancelled, Settings.connectionID == scope.connection else { return }
            entry = response; failed = false
        } catch {
            guard !Task.isCancelled, Settings.connectionID == scope.connection else { return }
            switch error {
            case ZoopAPI.Failure.http(404), ZoopAPI.Failure.server(404, _): entry = nil; failed = false
            default: failed = true
            }
        }
    }

    private func save(_ feeling: Feeling) async {
        guard !saving, today, Settings.connectionID == scope.connection else { return }
        saving = true; failed = false
        defer { saving = false }
        do {
            let response: Entry = try await ZoopAPI.send(path, method: "PUT", body: ["feeling": feeling.rawValue, "timezone": scope.timezone])
            guard Settings.connectionID == scope.connection else { return }
            guard response.feeling == feeling else { failed = true; return }
            entry = response
            hiddenDay = day
        } catch { if Settings.connectionID == scope.connection { failed = true } }
    }
}
