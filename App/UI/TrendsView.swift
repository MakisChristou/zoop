import ZoopData
import Charts
import SwiftUI

/// Longitudinal view. One hero chart whose metric you switch, a 7-day rolling average
/// behind the daily points, an 8-week heat-strip of sleep, and weekday patterns.
/// Sections say what they need instead of drawing a line through one point.
struct TrendsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var history = TrendStore()
    @State private var recoveryRefresh = 0
    @State private var metric: TrendMetric? = .sleep
    @State private var heatmapNight: ZoopAPI.Night?
    @State private var detailDay: Date?
    @State private var detailNight: ZoopAPI.Night?
    @State private var showNight = false
    @State private var showWrapped = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Button { showWrapped = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "calendar").foregroundStyle(ZoopStyle.steps)
                            Text("Zoop Wrapped").font(ZoopStyle.sectionTitle)
                            Spacer()
                            Image(systemName: "chevron.right").font(ZoopType.caption).foregroundStyle(ZoopStyle.secondary)
                        }.zoopCard()
                    }.buttonStyle(.plain).accessibilityIdentifier("openWrapped")
                    chips
                    if metric == nil {
                        RecoveryHistoryView(refreshID: recoveryRefresh)
                    }
                    if history.loading && nights.isEmpty && days.isEmpty {
                        Color.clear.frame(height: 300).accessibilityHidden(true)
                    } else {
                        if let metric { TrendHistoryView(snapshot: history.snapshot, metric: metric, open: openReading) }
                        TrendSleepHeatStrip(byDay: sleepByDay, today: Calendar.current.startOfDay(for: Date()), calendar: .current, selected: heatmapNight?.endTs) { date in
                            heatmapNight = nights.first { Calendar.current.isDate($0.endTs, inSameDayAs: date) }
                        }
                    }
                    NavigationLink { HealthProgressView() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.bar.fill").font(.system(size: 18)).foregroundStyle(ZoopStyle.steps).accessibilityHidden(true)
                            Text("Your progress").font(ZoopStyle.sectionTitle).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(ZoopStyle.secondary).accessibilityHidden(true)
                        }.foregroundStyle(ZoopStyle.text).zoopCard()
                    }.buttonStyle(.plain).accessibilityIdentifier("openProgress")
                    if let error = history.error { Text(error).font(ZoopType.footnote).foregroundStyle(.red) }
                }
                .padding(.horizontal, ZoopStyle.gutter)
                .padding(.bottom, 24)
            }
            .navigationTitle("Trends")
            .mainScreenChrome("Trends")
            .zoopLoading(history.loading, label: "Loading trends")
            .navigationDestination(item: $detailDay) { day in
                DayStepsView(day: day, summary: days.first { DayKey.date($0.day) == day }, summariesLoaded: true)
            }
            .navigationDestination(isPresented: $showNight) {
                if let detailNight { TrendSleepDetailView(summary: detailNight) }
            }
            .navigationDestination(for: ZoopAPI.Workout.self) { WorkoutDetailView(workout: $0) }
            .fullScreenCover(isPresented: $showWrapped) { WrappedView() }
            .sheet(item: $heatmapNight) { night in
                SleepHeatmapDetail(night: night) {
                    heatmapNight = nil; detailNight = night; showNight = true
                }
            }
            .refreshable { await ZoopAPI.invalidateReads(); recoveryRefresh += 1; await load() }
            .task(id: "\(model.dataDevice)-\(Settings.connectionID.hashValue)-\(model.sleep.changeToken)-\(model.analysisRevision)-\(scenePhase)") {
                if scenePhase == .active { await load() }
            }
        }
    }

    // All ranges come from one prepared snapshot. A picker tap only selects a value.
    private var nights: [ZoopAPI.Night] { history.snapshot.nights }
    private var days: [ZoopAPI.Day] { history.snapshot.days }
    private var sleepByDay: [Date: Double] { history.snapshot.sleepByDay }

    // MARK: - Sections

    private var chips: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { metric = nil } label: {
                        Text("Recovery")
                            .font(ZoopType.font(size: 14, weight: .medium, relativeTo: .subheadline))
                            .padding(.horizontal, 8).frame(minHeight: 44)
                            .foregroundStyle(metric == nil ? ZoopStyle.text : ZoopStyle.secondary)
                            .overlay(alignment: .bottom) {
                                if metric == nil { Rectangle().fill(ZoopStyle.text).frame(height: 2) }
                            }
                    }.buttonStyle(.plain).accessibilityAddTraits(metric == nil ? .isSelected : [])
                    ForEach(TrendMetric.allCases) { m in
                        Button { metric = m } label: {
                            Text(m.rawValue)
                                .font(ZoopType.font(size: 14, weight: .medium, relativeTo: .subheadline))
                                .padding(.horizontal, 8).frame(minHeight: 44)
                                .foregroundStyle(metric == m ? ZoopStyle.text : ZoopStyle.secondary)
                                .overlay(alignment: .bottom) {
                                    if metric == m { Rectangle().fill(ZoopStyle.text).frame(height: 2) }
                                }
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: metric)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(metric == m ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func openReading(_ point: TrendPoint) {
        if metric == .steps { detailDay = point.date }
        else if let night = nights.first(where: { $0.endTs == point.date }) {
            detailNight = night; showNight = true
        }
    }

    private func load() async {
        let device = model.dataDevice, connection = Settings.connectionID
        await history.reload(device: device, connection: connection) {
            model.dataDevice == device && Settings.connectionID == connection
        }
    }
}
