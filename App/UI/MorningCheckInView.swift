import SwiftUI

/// A voluntary, private entry for the selected wake date. The server acknowledges each choice.
struct MorningCheckInView: View {
    private enum Feeling: String, Codable, CaseIterable {
        case fine, off
        var title: String { self == .fine ? "Feel fine" : "Feel off" }
    }
    private struct Entry: Decodable { let feeling: Feeling? }
    let scope: MorningInsightsStore.Scope
    let today: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var entry: Entry?
    @State private var busy = false
    @State private var unavailable = false
    @State private var failed = false
    private var day: String { ZoopAPI.SleepSession.day(scope.day, timezone: scope.timezone) }
    private var path: String { "v1/devices/\(scope.device)/days/\(day)/morning-check-in" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !unavailable && !scope.device.isEmpty && (today || entry?.feeling != nil) {
                Divider()
                if today {
                    HStack {
                        Text("How are you feeling?").font(ZoopType.subheadline)
                        Spacer()
                        if busy || (entry == nil && !failed) { ProgressView().controlSize(.small).accessibilityLabel("Updating check-in") }
                    }
                    if entry != nil {
                        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
                        layout {
                            ForEach(Feeling.allCases, id: \.self) { feeling in
                                Button { Task { await save(feeling) } } label: {
                                    HStack(spacing: 6) {
                                        if entry?.feeling == feeling { Image(systemName: "checkmark") }
                                        Text(feeling.title)
                                    }.font(ZoopType.headline).frame(maxWidth: .infinity, minHeight: 44)
                                    .background(entry?.feeling == feeling ? ZoopStyle.track : .clear, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay { RoundedRectangle(cornerRadius: 10).stroke(ZoopStyle.secondary.opacity(0.45), lineWidth: 0.8) }
                                }
                                .disabled(busy)
                                .accessibilityAddTraits(entry?.feeling == feeling ? .isSelected : [])
                                .accessibilityIdentifier("morningFeeling-" + feeling.rawValue)
                            }
                        }
                    }
                    if failed {
                        if entry == nil {
                            Button("Couldn’t load your check-in. Retry") { Task { await load() } }
                                .font(ZoopType.footnote).frame(minHeight: 44)
                        } else { Text("Couldn’t save. Tap your choice to retry.").font(ZoopType.footnote) }
                    }
                } else if let feeling = entry?.feeling {
                    Label(feeling == .fine ? "You felt fine" : "You felt off", systemImage: "checkmark")
                        .font(ZoopType.subheadline)
                }
            }
        }
        .foregroundStyle(ZoopStyle.secondary).buttonStyle(.plain)
        .task { await load() }
    }

    private func load() async {
        guard !scope.device.isEmpty, Settings.connectionID == scope.connection else { return }
        do {
            let response: Entry = try await ZoopAPI.get(path)
            guard !Task.isCancelled, Settings.connectionID == scope.connection else { return }
            entry = response; failed = false
        } catch {
            guard !Task.isCancelled, Settings.connectionID == scope.connection else { return }
            // Older self-hosted servers do not expose this journal yet.
            switch error {
            case ZoopAPI.Failure.http(404), ZoopAPI.Failure.server(404, _): unavailable = true
            default: failed = true
            }
        }
    }

    private func save(_ feeling: Feeling) async {
        guard !busy, today, Settings.connectionID == scope.connection,
              day == ZoopAPI.SleepSession.day(Date(), timezone: scope.timezone) else { return }
        busy = true; failed = false
        defer { busy = false }
        do {
            let response: Entry = try await ZoopAPI.send(path, method: "PUT", body: ["feeling": feeling.rawValue, "timezone": scope.timezone])
            guard Settings.connectionID == scope.connection else { return }
            entry = response
        } catch { if Settings.connectionID == scope.connection { failed = true } }
    }
}
