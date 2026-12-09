import SwiftUI
import ZoopData

enum WrappedStory {
  case cover(AnnualRecap)
  case steps(AnnualRecap.Steps)
  case sleep(AnnualRecap.Sleep)
  case training(AnnualRecap.Training)

  static func cards(_ recap: AnnualRecap) -> [Self] {
    [
      .cover(recap), recap.stepRecord.map(Self.steps), recap.sleep.map(Self.sleep),
      recap.training.map(Self.training),
    ].compactMap { $0 }
  }

  var accent: Color {
    switch self {
    case .sleep: ZoopStyle.sleep
    case .training: ZoopStyle.favourable
    default: ZoopStyle.steps
    }
  }
}

struct WrappedCard: View {
  let story: WrappedStory
  let year: Int
  private func dateLabel(_ key: String) -> String {
    DayKey.date(key)?.formatted(.dateTime.month(.abbreviated).day()) ?? key
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("zoop").font(ZoopType.title2).foregroundStyle(.white)
      switch story {
      case .cover(let recap):
        headline("Zoop Wrapped")
        number(String(year))
        calendar(recap.calendar)
        Text("\(recap.recordedDays) recorded \(recap.recordedDays == 1 ? "day" : "days")")
        if let through = recap.through {
          Text("Through \(dateLabel(through))").font(ZoopType.footnote).foregroundStyle(.secondary)
        }
      case .steps(let record):
        headline("Your biggest step day")
        number(record.steps.formatted())
        Text("steps on \(dateLabel(record.date))")
        stepBars(record)
        Text("\(record.days) days with step counts · \(String(year))").font(ZoopType.footnote)
          .foregroundStyle(.secondary)
      case .sleep(let sleep):
        headline("Your sleep rhythm")
        let minutes = (sleep.meanSeconds + 30) / 60
        number("\(minutes / 60)h \(minutes % 60)m")
        Text("per recorded night")
        moon.accessibilityHidden(true)
        Text("\(sleep.nights) nights · \(String(year))").font(ZoopType.footnote).foregroundStyle(
          .secondary)
      case .training(let training):
        headline("Your year in training")
        number(training.workouts.formatted())
        Text(
          "\(training.workouts == 1 ? "workout" : "workouts") across \(training.days) \(training.days == 1 ? "day" : "days")"
        )
        bars(training.monthly.map(Optional.some), highlight: nil)
        Text("Workouts by month · \(String(year))").font(ZoopType.footnote).foregroundStyle(
          .secondary)
      }
    }.font(ZoopType.title2).foregroundStyle(.white)
      .frame(maxWidth: .infinity, alignment: .leading).padding(26)
  }
  private func headline(_ text: String) -> some View {
    Text(text).font(ZoopType.font(size: 39, weight: .semibold, relativeTo: .largeTitle)).fixedSize(
      horizontal: false, vertical: true)
  }
  private func number(_ text: String) -> some View {
    Text(text).font(ZoopType.font(size: 64, weight: .bold, relativeTo: .largeTitle))
      .foregroundStyle(story.accent).lineLimit(1).minimumScaleFactor(0.45)
  }
  private func calendar(_ slots: [Bool]) -> some View {
    // Align weeks to the viewer's first weekday, including a partial first week.
    let calendar = Calendar(identifier: .gregorian)
    let january = calendar.date(from: DateComponents(year: year, month: 1, day: 1))
    let weekday = january.map { calendar.component(.weekday, from: $0) } ?? calendar.firstWeekday
    let offset = (weekday - Calendar.current.firstWeekday + 7) % 7
    return Canvas { context, size in
      let columns = max(1, (offset + slots.count + 6) / 7)
      let pitch = min(size.width / CGFloat(columns), size.height / 7)
      let side = pitch * 0.79
      for (index, present) in slots.enumerated() {
        let position = offset + index
        let rect = CGRect(
          x: CGFloat(position / 7) * pitch, y: CGFloat(position % 7) * pitch, width: side,
          height: side)
        context.fill(
          Path(roundedRect: rect, cornerRadius: side * 0.18),
          with: .color(present ? story.accent : .white.opacity(0.13)))
      }
    }.frame(height: 90).accessibilityHidden(true)
  }
  private func stepBars(_ record: AnnualRecap.Steps) -> some View {
    // Trim leading and trailing unknown days for a legible chart of the actual recording period.
    let first = record.series.firstIndex { $0 != nil } ?? 0
    let last = record.series.lastIndex { $0 != nil }
    let samples = last.map { Array(record.series[first...$0]) } ?? []
    return bars(samples, highlight: samples.firstIndex(of: record.steps))
  }
  private func bars(_ samples: [Int?], highlight: Int?) -> some View {
    Canvas { context, size in
      let maxValue = CGFloat(max(1, samples.compactMap { $0 }.max() ?? 1))
      let pitch = size.width / CGFloat(max(1, samples.count))
      for (i, sample) in samples.enumerated() {
        guard let sample, sample > 0 else { continue }
        let height = max(1, CGFloat(sample) / maxValue * size.height)
        let rect = CGRect(
          x: CGFloat(i) * pitch, y: size.height - height, width: pitch * 0.77, height: height)
        context.fill(
          Path(roundedRect: rect, cornerRadius: min(2, pitch * 0.3)),
          with: .color(story.accent.opacity(highlight == nil || highlight == i ? 1 : 0.53)))
      }
    }.frame(height: 108).accessibilityHidden(true)
  }
  private var moon: some View {
    Canvas { context, size in
      let radius = min(size.height / 2, size.width / 2)
      for i in 0..<13 {
        let y = radius * (CGFloat(i) + 0.5) / 6.5 - radius
        let half = sqrt(max(0, radius * radius - y * y))
        let bite = abs(y) < radius * 0.83 ? sqrt(max(0, pow(radius * 0.88, 2) - y * y)) : 0
        let width = max(radius * 0.08, min(2 * half, half + radius * 0.38 - bite))
        let rect = CGRect(x: radius - half, y: y + radius, width: width, height: radius * 0.075)
        context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(story.accent))
      }
    }.frame(height: 108)
  }
}
