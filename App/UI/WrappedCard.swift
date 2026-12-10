import SwiftUI
import ZoopData

enum WrappedStory {
  case cover(AnnualRecap)
  case steps(AnnualRecap.Steps)
  case streak(AnnualRecap.Streak)
  case load(AnnualRecap.Peak)
  case sleep(AnnualRecap.Sleep)
  case training(AnnualRecap.Training)

  static func cards(_ recap: AnnualRecap) -> [Self] {
    [
      .cover(recap), recap.stepRecord.map(Self.steps), recap.sleep.map(Self.sleep),
      recap.greenStreak.map(Self.streak), recap.biggestDay.map(Self.load),
      recap.training.map(Self.training),
    ].compactMap { $0 }
  }

  var chapter: String {
    switch self {
    case .streak: "Streak"
    case .load: "Load"
    case .cover: "Year"
    case .steps: "Steps"
    case .sleep: "Sleep"
    case .training: "Training"
    }
  }

  var ink: Color {
    switch self {
    case .cover: Color(red: 0.063, green: 0.098, blue: 0.133)
    case .steps, .load: Color(red: 0.063, green: 0.11, blue: 0.145)
    case .sleep: Color(red: 0.102, green: 0.094, blue: 0.149)
    case .training, .streak: Color(red: 0.063, green: 0.125, blue: 0.098)
    }
  }

  var accent: Color {
    switch self {
    case .sleep: ZoopStyle.sleep
    case .training, .streak: ZoopStyle.favourable
    default: ZoopStyle.steps
    }
  }
}

struct WrappedCard: View {
  let story: WrappedStory
  let year: Int
  var active: Bool? = nil  // Exports are always drawn in their final state.
  var feedback = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var entered = false

  init(story: WrappedStory, year: Int, active: Bool? = nil, feedback: String = "") {
    self.story = story
    self.year = year
    self.active = active
    self.feedback = feedback
  }

  private var revealed: Bool { active != true || reduceMotion || entered }
  private func dateLabel(_ key: String) -> String {
    DayKey.date(key)?.formatted(.dateTime.month(.abbreviated).day()) ?? key
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("zoop wrapped").font(ZoopType.title2).foregroundStyle(.white)
      switch story {
      case .cover(let recap):
        headline("Your year in motion.")
        number(String(year))
        calendar(recap.calendar.map { $0 ? story.accent : nil }).mask(alignment: .leading) {
          Rectangle().scaleEffect(x: revealed ? 1 : 0, anchor: .leading)
        }
        Text("\(recap.recordedDays) recorded \(recap.recordedDays == 1 ? "day" : "days")")
        if let through = recap.through {
          Text("Through \(dateLabel(through))").font(ZoopType.footnote).foregroundStyle(.secondary)
        }
      case .steps(let record):
        if !feedback.isEmpty {
          Text(feedback).font(ZoopType.footnote).foregroundStyle(story.accent)
        }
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
        if let times = sleep.bedtimes {
          readouts([
            ("Sun–Thu bedtime", clock(times.weeknightMinute)),
            ("Fri–Sat bedtime", clock(times.weekendMinute)),
          ])
        } else {
          moon.opacity(revealed ? 1 : 0).offset(y: revealed ? 0 : 10).accessibilityHidden(true)
        }
        Text("\(sleep.nights) nights · \(String(year))").font(ZoopType.footnote).foregroundStyle(
          .secondary)
      case .streak(let streak):
        headline("Your green streak")
        number("\(streak.days) \(streak.days == 1 ? "day" : "days")")
        Text(
          streak.start == streak.end
            ? dateLabel(streak.start) : "\(dateLabel(streak.start)) – \(dateLabel(streak.end))")
        calendar(
          streak.calendar.map { band in
            switch band {
            case "high": ZoopStyle.favourable
            case "moderate": Color(red: 1, green: 0.79, blue: 0.29)
            case "low": Color(red: 1, green: 0.36, blue: 0.4)
            default: nil
            }
          })
        footnote("Longest run of green mornings · \(String(year))")
      case .load(let peak):
        headline("Your biggest day")
        number(peak.load.formatted(.number.precision(.fractionLength(0...1))))
        Text("Daily load on \(dateLabel(peak.date))")
        readouts(peakRows(peak.sessions))
        footnote(peak.nextRecovery.map { "Next morning’s recovery · \($0)%" } ?? String(year))
      case .training(let training):
        headline("You made time to train.")
        number(training.workouts.formatted())
        Text(
          "\(training.workouts == 1 ? "workout" : "workouts") across \(training.days) \(training.days == 1 ? "day" : "days")"
        )
        if let sports = training.topSports, !sports.isEmpty {
          readouts(sports.map(sessionRow))
        } else {
          bars(training.monthly.map(Optional.some), highlight: nil)
        }
        if let month = training.busiestMonth, (1...12).contains(month) {
          footnote("Most workouts · " + DateFormatter().monthSymbols[month - 1])
        } else {
          footnote("Workouts by month · \(String(year))")
        }
      }
    }.font(ZoopType.title2).foregroundStyle(.white)
      .padding(26).frame(maxWidth: .infinity, minHeight: 434, alignment: .leading)
      .background { WrappedBackdrop(story: story) }
      .task(id: active) {
        entered = false
        guard active == true, !reduceMotion else { return }
        await Task.yield()
        guard !Task.isCancelled else { return }
        withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.55)) { entered = true }
      }
  }
  private func footnote(_ text: String) -> some View {
    Text(text).font(ZoopType.footnote).foregroundStyle(.secondary)
  }
  private func clock(_ minute: Int) -> String {
    String(format: "%02d:%02d", minute / 60, minute % 60)
  }
  private func sessionRow(_ session: AnnualRecap.Session) -> (String, String) {
    let minutes = (session.seconds + 30) / 60
    return (
      (ActivityKind(rawValue: session.kind) ?? .activity).name,
      minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    )
  }
  private func peakRows(_ sessions: [AnnualRecap.Session]) -> [(String, String)] {
    if sessions.isEmpty { return [("Recorded workouts", "0")] }
    var rows = sessions.prefix(2).map(sessionRow)
    if sessions.count > 2 { rows.append(("More workouts", String(sessions.count - 2))) }
    return rows
  }
  private func readouts(_ rows: [(String, String)]) -> some View {
    VStack(spacing: 8) {
      ForEach(rows.indices, id: \.self) { i in
        HStack {
          Text(rows[i].0).foregroundStyle(.secondary)
          Spacer()
          Text(rows[i].1).monospacedDigit()
        }.accessibilityElement(children: .combine)
      }
    }.font(ZoopType.body)
  }
  private func headline(_ text: String) -> some View {
    Text(text).font(ZoopType.font(size: 39, weight: .semibold, relativeTo: .largeTitle)).fixedSize(
      horizontal: false, vertical: true)
  }
  private func number(_ text: String) -> some View {
    Text(text).font(ZoopType.font(size: 64, weight: .bold, relativeTo: .largeTitle))
      .foregroundStyle(story.accent).lineLimit(1).minimumScaleFactor(0.45)
      .opacity(revealed ? 1 : 0).offset(y: revealed ? 0 : 9)
  }
  private func calendar(_ slots: [Color?]) -> some View {
    // Use Monday-first weeks on both platforms, including a partial first week.
    let calendar = Calendar(identifier: .gregorian)
    let january = calendar.date(from: DateComponents(year: year, month: 1, day: 1))
    let weekday = january.map { calendar.component(.weekday, from: $0) } ?? calendar.firstWeekday
    let offset = (weekday - 2 + 7) % 7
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
          with: .color(present ?? .white.opacity(0.13)))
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
    }.frame(height: 108).scaleEffect(y: revealed ? 1 : 0, anchor: .bottom).accessibilityHidden(true)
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

struct WrappedBackdrop: View {
  let story: WrappedStory

  var body: some View {
    story.ink.overlay(alignment: .topTrailing) {
      Canvas { context, size in
        let scale = size.width / 360
        context.scaleBy(x: scale, y: scale)
        for i in 0..<10 {
          var line = Path()
          var layer = context
          if case .cover = story {
            layer.translateBy(x: 330, y: 12)
            layer.rotate(by: .degrees(-32))
            let factor = 0.35 + CGFloat(i) * 0.095
            layer.scaleBy(x: factor, y: factor)
            line.addEllipse(in: CGRect(x: -128, y: -106, width: 256, height: 212))
          } else {
            layer.translateBy(x: 300, y: -44 + CGFloat(i) * 9)
            switch story {
            case .steps, .load:
              line.addLines([
                CGPoint(x: -150, y: 94), .init(x: -56, y: 0), .init(x: -24, y: 32),
                .init(x: 94, y: -86), .init(x: 150, y: -30),
              ])
            case .sleep, .streak:
              line.move(to: .init(x: -122, y: -26))
              line.addCurve(
                to: .init(x: 122, y: -16), control1: .init(x: -62, y: 80),
                control2: .init(x: 38, y: 110))
            case .training:
              line.move(to: .init(x: -140, y: 86))
              line.addLine(to: .init(x: -72, y: 18))
              line.addQuadCurve(to: .init(x: -10, y: -10), control: .init(x: -44, y: -10))
              line.addLine(to: .init(x: 4, y: -10))
              line.addQuadCurve(to: .init(x: 66, y: -38), control: .init(x: 38, y: -10))
              line.addLine(to: .init(x: 140, y: -112))
            case .cover: break
            }
          }
          layer.stroke(line, with: .color(story.accent.opacity(0.34)), lineWidth: 1.6)
        }
      }.allowsHitTesting(false)
    }.clipped().accessibilityHidden(true)
  }
}
