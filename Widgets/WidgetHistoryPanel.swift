import SwiftUI
import WidgetKit

struct WidgetHistoryPanel: View {
    let entry: ZoopWidgetEntry
    private var calendar: Calendar { entry.data.reportingCalendar }
    private let muted = Color(white: 0.63)
    private let loadColors = [0x202c37, 0x25445c, 0x315e85, 0x397caf, 0x418fce, 0x479eea]

    private var days: [Date] {
        WidgetHistory.heatmapDays(through: entry.date, calendar: calendar)
    }

    var body: some View {
        let dates = days
        let history = entry.data.activity
        let loads = history?.zone == calendar.timeZone.identifier ? history?.loads ?? [:] : [:]
        let hasReadings = dates.contains { loads[$0] != nil }
        Group {
            if hasReadings {
                Canvas { context, size in
                    drawHeatmap(context, size, dates, loads)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Every day, \(WidgetHistory.weeks) weeks")
                .accessibilityChildren {
                    ForEach(dates, id: \.self) { date in
                        if let load = loads[date] {
                            Text("\(date.formatted(entry.data.dayStyle)), load \(load.formatted())")
                        }
                    }
                }
            } else {
                Text("No activity readings yet")
                    .font(.subheadline).foregroundStyle(muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(.primary).environment(\.colorScheme, .dark)
    }

    private func color(_ rgb: Int) -> Color {
        Color(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    struct Grid {
        let bounds: CGRect
        let side: CGFloat
        private let columnPitch: CGFloat
        private let rowPitch: CGFloat

        init(size: CGSize) {
            let columns = CGFloat(WidgetHistory.weeks), rows: CGFloat = 7
            // Keep the tiles square. Shorter widgets can tighten the row gaps slightly.
            let gapRatio: CGFloat = 0.25, minimumRowGapRatio: CGFloat = 0.20
            side = min(size.width / (columns + (columns - 1) * gapRatio),
                       size.height / (rows + (rows - 1) * minimumRowGapRatio))
            columnPitch = side * (1 + gapRatio)
            rowPitch = min(columnPitch, (size.height - side) / (rows - 1))
            let width = (columns - 1) * columnPitch + side
            let height = (rows - 1) * rowPitch + side
            bounds = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2,
                            width: width, height: height)
        }

        func tile(at index: Int) -> CGRect {
            CGRect(x: bounds.minX + CGFloat(index / 7) * columnPitch,
                   y: bounds.minY + CGFloat(index % 7) * rowPitch, width: side, height: side)
        }
    }

    private func drawHeatmap(_ context: GraphicsContext, _ size: CGSize, _ dates: [Date], _ loads: [Date: Double]) {
        let grid = Grid(size: size)
        var context = context
        context.clip(to: Path(roundedRect: grid.bounds, cornerRadius: grid.side * 0.8))
        for (i, date) in dates.enumerated() where date <= entry.date {
            let tile = Path(roundedRect: grid.tile(at: i), cornerRadius: grid.side * 0.12)
            if let load = loads[date] {
                context.fill(tile, with: .color(color(loadColors[WidgetHistory.loadLevel(load)])))
            } else {
                context.fill(tile, with: .color(Color(white: 0.125)))
                context.stroke(tile, with: .color(Color(white: 0.2)), lineWidth: 0.6)
            }
        }
    }
}
