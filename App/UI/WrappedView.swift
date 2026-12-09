import SwiftUI
import ZoopData

struct AnnualRecap: Decodable {
  let year: Int
  let currentYear: Int
  let through: String?
  let recordedDays: Int
  let calendar: [Bool]
  let stepRecord: Steps?
  let sleep: Sleep?
  let training: Training?

  struct Steps: Decodable {
    let date: String
    let steps, days: Int
    let series: [Int?]
  }
  struct Sleep: Decodable { let meanSeconds, nights: Int }
  struct Training: Decodable {
    let workouts, days: Int
    let monthly: [Int]
  }
}

struct WrappedView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var year: Int?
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
    return VStack(spacing: 8) {
      HStack(spacing: 4) {
        ForEach(cards.indices, id: \.self) { i in
          Capsule().fill(i == page ? Color.white : Color.white.opacity(0.23)).frame(height: 3)
        }
      }.padding(.horizontal, 26).accessibilityHidden(true)
      TabView(selection: $page) {
        ForEach(Array(cards.enumerated()), id: \.offset) { index, card in
          GeometryReader { area in
            ScrollView {
              WrappedCard(story: card, year: recap.year)
                .frame(minHeight: area.size.height)
            }
          }.tag(index)
        }
      }.tabViewStyle(.page(indexDisplayMode: .never))
      HStack {
        Button {
          page = max(0, page - 1)
        } label: {
          Image(systemName: "chevron.left").frame(width: 44, height: 44)
        }
        .disabled(page == 0).accessibilityLabel("Previous card")
        Spacer()
        Button {
          share(cards[page], year: recap.year)
        } label: {
          Label("Share card", systemImage: "square.and.arrow.up").frame(minHeight: 44)
        }
        .accessibilityIdentifier("shareWrappedCard")
        Spacer()
        Button {
          page = min(cards.count - 1, page + 1)
        } label: {
          Image(systemName: "chevron.right").frame(width: 44, height: 44)
        }
        .disabled(page == cards.count - 1).accessibilityLabel("Next card")
      }.font(ZoopType.headline).padding(.horizontal, 18)
    }
  }

  private func load(_ request: Request) async {
    guard request == scope else { return }
    recap = nil
    error = nil
    page = 0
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
      guard !Task.isCancelled, request == scope, request.year == nil || result.year == request.year else { return }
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
      .frame(width: 360, height: 520).background(Color.black)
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
