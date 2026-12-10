import SwiftUI
import ZoopData

struct AnnualRecap: Decodable {
  let year: Int
  let currentYear: Int
  let through: String?
  let recordedDays: Int
  let calendar: [Bool]
  let stepRecord: Steps?
  let greenStreak: Streak?
  let biggestDay: Peak?
  let sleep: Sleep?
  let training: Training?

  struct Steps: Decodable {
    let date: String
    let steps, days: Int
    let series: [Int?]
  }
  struct Streak: Decodable {
    let start, end: String
    let days: Int
    let calendar: [String?]
  }
  struct Peak: Decodable {
    let date: String
    let load: Double
    let sessions: [Session]
    let nextRecovery: Int?
  }
  struct Session: Decodable {
    let kind: String
    let seconds: Int
  }
  struct Bedtimes: Decodable { let weeknightMinute, weekendMinute: Int }
  struct Sleep: Decodable {
    let meanSeconds, nights: Int
    let bedtimes: Bedtimes?
  }
  struct Training: Decodable {
    let workouts, days: Int
    let monthly: [Int]
    let topSports: [Session]?
    let busiestMonth: Int?
  }
}

struct WrappedView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var year: Int?
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var picked: String?
  @State private var page = 0
  @State private var recap: AnnualRecap?
  @State private var error: String?
  @State private var retry = 0
  @State private var export: WrappedExport?
  @State private var exportFailed = false
  private var scope: Request {
    Request(
      device: model.dataDevice, connection: Settings.connectionID, year: year,
      retry: retry)
  }
  private struct Request: Equatable {
    let device, connection: String
    let year: Int?
    let retry: Int
  }
  @State private var loaded: Request?

  var body: some View {
    let shownYear = year ?? recap?.year
    VStack(spacing: 0) {
      HStack {
        Button {
          dismiss()
        } label: {
          Image(systemName: "xmark").frame(width: 44, height: 44)
        }.accessibilityLabel("Close Wrapped")
        Spacer()
        Button {
          if let shownYear { year = shownYear - 1 }
        } label: {
          Image(systemName: "chevron.left").frame(width: 44, height: 44)
        }
        .disabled(shownYear == nil || shownYear == 1900).accessibilityLabel("Previous year")
        Text(shownYear.map(String.init) ?? "—").font(ZoopType.headline).monospacedDigit()
        Button {
          if let shownYear { year = shownYear + 1 }
        } label: {
          Image(systemName: "chevron.right").frame(width: 44, height: 44)
        }
        .disabled(recap == nil || shownYear == recap?.currentYear).accessibilityLabel("Next year")
      }.padding(.horizontal, 12)
      if let error, loaded == scope {
        Spacer()
        Text(error).multilineTextAlignment(.center).padding()
        Button("Retry") { retry += 1 }.frame(minHeight: 44)
        Spacer()
      } else if let recap, loaded == scope {
        if recap.recordedDays == 0 {
          Spacer()
          Text("No recorded days in \(String(recap.year)).").font(ZoopType.title)
            .multilineTextAlignment(.center).padding()
          Spacer()
        } else {
          stories(recap)
        }
      } else {
        Spacer()
        ProgressView().accessibilityLabel("Loading Wrapped")
        Spacer()
      }
    }
    .background(Color.black.ignoresSafeArea()).foregroundStyle(.white).tint(.white)
    .preferredColorScheme(.dark)
    .task(id: scope) { await load(scope) }
    .sheet(item: $export) { WrappedShareSheet(image: $0.image) }
    .alert("Couldn’t create the card", isPresented: $exportFailed) { Button("OK") {} }
  }

  private func stories(_ recap: AnnualRecap) -> some View {
    let cards = WrappedStory.cards(recap)
    let dates = recap.stepRecord.map { recordDates($0, year: recap.year) } ?? []
    let quizPending = picked == nil && dates.count > 1
    let stepSelected: Bool = {
      if case .steps = cards[page] { return true }
      return false
    }()
    let last = page == cards.count - 1
    return VStack(spacing: 8) {
      LazyVGrid(
        columns: Array(
          repeating: GridItem(.flexible(), spacing: 5),
          count: typeSize.isAccessibilitySize
            ? min(2, cards.count) : (cards.count > 4 ? 3 : cards.count)),
        spacing: 2
      ) {
        ForEach(cards.indices, id: \.self) { i in
          Button {
            move(to: i)
          } label: {
            VStack(spacing: 5) {
              Capsule().frame(height: 3)
              Text(cards[i].chapter).font(ZoopType.footnote)
            }.foregroundStyle(i == page ? Color.white : .secondary)
              .frame(maxWidth: .infinity, minHeight: 44)
          }
          .accessibilityLabel("Go to " + cards[i].chapter)
          .accessibilityAddTraits(i == page ? .isSelected : [])
        }
      }.padding(.horizontal, 18)
      TabView(selection: $page) {
        ForEach(Array(cards.enumerated()), id: \.offset) { index, card in
          GeometryReader { area in
            ScrollView {
              Group {
                if case .steps = card, quizPending {
                  quiz(card, dates: dates)
                } else {
                  WrappedCard(
                    story: card, year: recap.year, active: index == page,
                    feedback: feedback(for: card))
                }
              }.clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 12).frame(minHeight: area.size.height)
            }
          }.tag(index)
        }
      }.tabViewStyle(.page(indexDisplayMode: .never))
      HStack {
        Button {
          move(to: max(0, page - 1))
        } label: {
          Image(systemName: "chevron.left").frame(width: 44, height: 44)
        }.disabled(page == 0).accessibilityLabel("Previous card")
        Spacer()
        if stepSelected, quizPending {
          Button("Show record") { picked = "skip" }.frame(minHeight: 44)
        } else {
          Button {
            share(cards[page], year: recap.year)
          } label: {
            Label("Share card", systemImage: "square.and.arrow.up").frame(minHeight: 44)
          }.accessibilityIdentifier("shareWrappedCard")
        }
        Spacer()
        Button {
          if last { picked = nil }
          move(to: last ? 0 : page + 1)
        } label: {
          Image(systemName: last ? "arrow.counterclockwise" : "chevron.right").frame(
            width: 44, height: 44)
        }.accessibilityLabel(last ? "Replay Wrapped" : "Next card")
      }.font(ZoopType.headline).padding(.horizontal, 18)
    }
  }

  private func move(to index: Int) {
    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { page = index }
  }

  private func feedback(for card: WrappedStory) -> String {
    guard case .steps(let record) = card, let picked, picked != "skip" else { return "" }
    return picked == record.date ? "You remembered." : "Here’s the record."
  }

  private func recordDates(_ record: AnnualRecap.Steps, year: Int) -> [String] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else {
      return []
    }
    let others = record.series.enumerated().compactMap { offset, count -> String? in
      guard let count, count >= 0, count < record.steps,
        let day = calendar.date(byAdding: .day, value: offset, to: start)
      else { return nil }
      return DayKey.string(day, timeZone: .gmt)
    }
    guard !others.isEmpty else { return [] }
    return Set([others[others.count / 4], record.date, others[others.count * 3 / 4]]).sorted()
  }

  private func quiz(_ card: WrappedStory, dates: [String]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("zoop wrapped").font(ZoopType.title2)
      Text("Which day took you furthest?")
        .font(ZoopType.font(size: 39, weight: .semibold, relativeTo: .largeTitle))
        .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
      Text("Your step record was on one of these days.").font(ZoopType.headline).foregroundStyle(
        .secondary)
      ForEach(dates, id: \.self) { date in
        Button {
          picked = date
        } label: {
          Text(DayKey.date(date)?.formatted(.dateTime.month(.abbreviated).day()) ?? date)
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(card.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(card.accent.opacity(0.45)))
        }.buttonStyle(.plain).accessibilityIdentifier("wrappedGuess-" + date)
      }
    }.padding(26).frame(maxWidth: .infinity, minHeight: 434, alignment: .leading)
      .background { WrappedBackdrop(story: card) }
  }

  private func load(_ request: Request) async {
    guard request == scope else { return }
    recap = nil
    error = nil
    page = 0
    picked = nil
    export = nil
    loaded = nil
    guard !request.device.isEmpty, !request.connection.isEmpty else {
      error = "Connect a strap to see your year."
      loaded = request
      return
    }
    do {
      let result: AnnualRecap = try await ZoopAPI.get(
        "v1/devices/\(request.device)/wrapped/\(request.year.map(String.init) ?? "current")")
      guard !Task.isCancelled, request == scope, request.year == nil || result.year == request.year
      else { return }
      recap = result
      loaded = request
    } catch {
      guard !Task.isCancelled, request == scope else { return }
      switch error {
      case ZoopAPI.Failure.http(404), ZoopAPI.Failure.server(404, _):
        self.error = "Wrapped is unavailable on this server."
      default: self.error = "Couldn’t load your year."
      }
      loaded = request
    }
  }

  private func share(_ story: WrappedStory, year: Int) {
    let content = WrappedCard(story: story, year: year)
      .frame(width: 360, height: 460).background(story.ink)
      .environment(\.colorScheme, .dark).environment(\.dynamicTypeSize, .medium)
    let renderer = ImageRenderer(content: content)
    renderer.scale = 3
    if let image = renderer.uiImage {
      export = WrappedExport(image: image)
    } else {
      exportFailed = true
    }
  }
}

private struct WrappedExport: Identifiable {
  let id = UUID()
  let image: UIImage
}

private struct WrappedShareSheet: UIViewControllerRepresentable {
  let image: UIImage
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [image], applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
