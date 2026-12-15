import Combine
import ZoopData
import ZoopProtocol
import SwiftUI

struct TodayView: View {
    let openSleep: (ZoopAPI.Night?) -> Void
    let openActivity: (Date) -> Void
    var initialMorningDay: Date? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    @State private var now = Date()
    /// Nil follows today across midnight; a chosen past day stays fixed.
    @State private var selectedDay: Date?
    @State private var loadedDay: Date?
    @State private var loading = false
    @State private var loadID = UUID()
    @State private var minutes: [ZoopAPI.Minute] = []
    @State private var days: [ZoopAPI.Day] = []
    @State private var nights: [ZoopAPI.Night] = []
    private var workouts: [ZoopAPI.Workout] { model.activity.items }
    @State private var steps: ZoopAPI.StepsDay?
    @State private var path = NavigationPath()
    @State private var historyFailed = false
    @State private var morning = MorningInsightsStore()
    private var zone: ReportingZone { model.reportingZone }
    private var calendar: Calendar { zone.calendar }
    private var dateStyle: Date.FormatStyle { .init(calendar: calendar, timeZone: zone.timeZone) }
    private var insights: MorningInsights? { morning.value(for: insightScope) }
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    DateNavigation(title: dayLabel, canGoBack: canStepBack, canGoForward: !isViewingToday,
                                   previousLabel: "Previous day", nextLabel: "Next day",
                                   previous: { stepDay(-1) }, next: { stepDay(1) },
                                   reset: { selectedDay = nil }, canReset: !isViewingToday)
                    overview.padding(.top, 12)
                    outlookStatus.padding(.bottom, 12)
                    sectionHeading("Activity")
                    stepsCard
                    if historyFailed {
                        Button { Task { await loadHistory() } } label: {
                            Label("Couldn’t update your day. Retry", systemImage: "arrow.clockwise")
                                .font(ZoopType.footnote).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                    }
                    if !selectedWorkouts.isEmpty { sessions.padding(.top, 8) }
                    if isViewingToday {
                        sectionHeading("Weight").padding(.top, 8)
                        WeightCheckIn().padding(.bottom, 12)
                    }
                    if !currentMinutes.isEmpty {
                        sectionHeading("Daily timeline").padding(.top, 14)
                        DayTimeline(minutes: currentMinutes, day: viewedDay, now: isViewingToday ? Date() : nil,
                                    sessions: selectedWorkouts, walkingHours: currentSteps?.walkingHours, calendar: calendar)
                            .id(viewedDay)
                    } else if isViewingToday {
                        TodayLiveMetric(kind: .heartRate, isViewingToday: true, summary: selectedSummary, history: []).zoopCard()
                    }
                    healthMetrics.padding(.top, 16)
                }
                .padding(.horizontal, ZoopStyle.gutter)
                .padding(.bottom, 24)
            }
            .mainScreenChrome(screenTitle)
            .zoopLoading(loading, label: "Loading day")
            .onAppear { visible = true }
            .onDisappear { visible = false; morning.stop() }
            .navigationDestination(for: ZoopAPI.Workout.self) { WorkoutDetailView(workout: $0) }
            .navigationDestination(for: StepsView.Scope.self) { StepsView(initialScope: $0, day: viewedDay) }
            .onAppear(perform: applyDemoRoute)
            .task(id: initialMorningDay) {
                if let day = initialMorningDay { selectedDay = calendar.isDateInToday(day) ? nil : calendar.startOfDay(for: day) }
            }
            .refreshable { await loadHistory() }
        }
        .onChange(of: model.sleep.changeToken) { _, _ in Task { await loadHistory() } }
        .onChange(of: model.analysisRevision) { _, _ in Task { await loadHistory() } }
        .onChange(of: model.activity.changeToken) { _, _ in Task { await loadHistory() } }
        .onReceive(clock) { if !calendar.isDate(now, inSameDayAs: $0) { now = $0 } }
        .task(id: "\(sleepGoalScope)-\(scenePhase == .active)") {
            guard scenePhase == .active else { return }
            let expected = sleepGoalScope
            await model.sleepGoal.load(expected) { sleepGoalScope == expected }
        }
        .onChange(of: zone) { previous, current in
            if let selectedDay { self.selectedDay = current.date(previous.key(selectedDay)) }
        }
        .task(id: insightScope) { await loadHistory() }
        .task(id: MorningInsightsStore.FollowKey(scope: insightScope, active: visible && scenePhase == .active)) {
            guard visible, scenePhase == .active, Settings.isConfigured else {
                morning.stop(clear: !Settings.isConfigured); return
            }
            let scope = insightScope
            await morning.follow(scope) { visible && scenePhase == .active && insightScope == scope }
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(300)) } catch { return }
                await loadHistory()
            }
        }
        .onAppear { model.strap.setRealtimeHeartRate(true) }
        .onDisappear { model.strap.setRealtimeHeartRate(false) }
        .onChange(of: model.strap.state) { _, state in
            if state == .ready { model.strap.setRealtimeHeartRate(true) }
        }
    }

    private var overview: some View {
        let sleepGoal = model.sleepGoal.value(for: sleepGoalScope)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 24))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            NavigationLink { SleepView(selected: .constant(nil), day: selectedNight?.endTs ?? viewedDay, detail: true) } label: {
                TodaySummaryRing(title: "Sleep", value: selectedNight.map {
                    "\($0.metrics.window.asleepS / 3600)h \(($0.metrics.window.asleepS % 3600) / 60)m"
                } ?? "—", color: ZoopStyle.sleep, progress: selectedNight.flatMap { sleepGoal?.progress(asleepSeconds: $0.metrics.window.asleepS) }, isLoading: loading || model.sleepGoal.loading)
            }
            .buttonStyle(.plain)
            .accessibilityValue(selectedNight.map {
                let seconds = $0.metrics.window.asleepS
                return "\(seconds / 3600)h \((seconds % 3600) / 60)m" + (sleepGoal.map { ", \($0.percentage(asleepSeconds: seconds)) of \($0.title) goal" } ?? "") + (loading ? ", updating" : "")
            } ?? (loading ? "Loading" : "No reading"))
            .accessibilityIdentifier("openSleepSummary").accessibilityHint("Opens this night in Sleep")
            NavigationLink { RecoveryDetailView(day: viewedDay) } label: {
                TodaySummaryRing(title: "Recovery", value: insights?.recovery?.value ?? "—",
                                 color: RecoveryTone.color(insights?.recovery),
                                 progress: insights?.recovery?.progress,
                                 isLoading: morning.loading || insights?.recovery?.isCalculating == true,
                                 waitingLabel: insights?.recovery?.isWaitingForSync == true ? "Waiting for sync" : nil)
            }
            .buttonStyle(.plain).accessibilityIdentifier("openRecoverySummary")
            .accessibilityHint("Opens recovery and its readings")
            NavigationLink { ActivityView(selectedDay: .constant(viewedDay), requestID: loadID, detail: true, initialSummary: selectedSummary) } label: {
                TodaySummaryRing(title: "Load", value: selectedSummary?.load.map {
                    $0.formatted(.number.precision(.fractionLength(1)))
                } ?? "—", color: ZoopStyle.load, progress: selectedSummary?.load.map { $0 / LoadRing.maximum } ?? 0, isLoading: loading)
            }
            .buttonStyle(.plain).accessibilityHint("Opens this day’s load and activity").accessibilityIdentifier("openDayActivity")
        }.frame(maxWidth: .infinity)
            .background {
                Canvas { context, size in
                    for x in stride(from: 8.0, to: size.width, by: 20) {
                        for y in stride(from: 8.0, to: size.height - 28, by: 20) {
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                                         with: .color(ZoopStyle.secondary.opacity(0.12)))
                        }
                    }
                }.accessibilityHidden(true).allowsHitTesting(false)
            }
    }

    private var stepCount: Int? {
        ZoopAPI.StepsDay.displayedCount(on: zone.key(viewedDay), details: steps, summary: selectedSummary)
    }
    private var stepTarget: Int? { CutTargets.steps(goal: model.weeklyWeight.goal, day: viewedDay, now: now) }

    private var outlookStatus: some View {
        let updating = insights?.state == "updating" || insights?.state == "awaiting_sync" || (morning.loading && insights == nil)
        let title = insights?.outlookTitle ?? (morning.failed(for: insightScope) ? "Retry" : "—")
        let unusual = morning.showsOvernightNotice(for: insightScope)
        let spokenTitle = updating && title == "—" ? "Loading" : title
        return VStack(alignment: .leading, spacing: 8) {
            NavigationLink { MorningInsightsView(day: viewedDay) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "sunrise").foregroundStyle(unusual ? ZoopStyle.typical : ZoopStyle.secondary)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(unusual ? (isViewingToday ? "Consider an easier day" : "Unusual overnight readings") : "Morning outlook")
                            .font(ZoopType.title3)
                        if unusual {
                            Text("Resting heart rate and wrist temperature rose. HRV dipped.")
                                .font(ZoopType.subheadline).foregroundStyle(ZoopStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    if !unusual {
                        if updating { ProgressView().controlSize(.mini) }
                        else { Text(title).font(ZoopType.subheadline).foregroundStyle(outlookColor) }
                    }
                    Image(systemName: "chevron.right").font(ZoopType.caption).foregroundStyle(ZoopStyle.secondary)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore).accessibilityLabel("Outlook")
                .accessibilityValue(unusual ? "\(spokenTitle). Three readings were unusual overnight." : spokenTitle)
            }
            .buttonStyle(.plain).accessibilityIdentifier("openMorningInsights")
            .accessibilityHint("Opens your nightly comparisons")
            if unusual && isViewingToday {
                MorningCheckInView(scope: insightScope, placement: .prompt).id(insightScope)
            }
        }.zoopCard(padding: 14)
    }

    private var outlookColor: Color {
        switch insights?.outlook?.state {
        case "good": ZoopStyle.favourable
        case "average", "mixed": ZoopStyle.typical
        case "low": ZoopStyle.unfavourable
        default: ZoopStyle.secondary
        }
    }

    private var stepsCard: some View {
        NavigationLink(value: StepsView.Scope.day) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    metricLabel("Steps", icon: "shoeprints.fill")
                    Spacer()
                    Text(stepCount?.formatted() ?? "—").font(ZoopType.title2).monospacedDigit()
                    Image(systemName: "chevron.right").font(ZoopType.font(size: 12, weight: .medium, relativeTo: .caption)).foregroundStyle(ZoopStyle.secondary)
                }
                if let steps = currentSteps {
                    HourlyStepsChart(hours: steps.walkingHours, day: viewedDay, compact: true)
                        .frame(height: 164).padding(.top, 8).accessibilityHidden(true)
                } else {
                    Color.clear.frame(height: 164).padding(.top, 8)
                        .overlay { if loading { ProgressView().controlSize(.small) } }
                        .accessibilityHidden(true)
                }
                if let target = stepTarget {
                    StepGoalProgress(steps: stepCount, target: target, isLoading: loading)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .zoopCard()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityIdentifier("openSteps")
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens steps by hour and by day")
    }

    private var sessions: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Workouts").font(ZoopType.caption).foregroundStyle(ZoopStyle.secondary)
                Spacer()
                Button("See all") { openActivity(viewedDay) }.font(ZoopType.caption).frame(minHeight: 44)
            }
            ForEach(selectedWorkouts) { workout in
                NavigationLink(value: workout) { WorkoutRow(workout: workout) }.buttonStyle(PressableCardStyle())
            }
        }
    }

    private var healthMetrics: some View {
        TodayHealthMetrics(insights: insights, physiology: selectedNight?.metrics.physiology,
                           day: viewedDay, isToday: isViewingToday,
                           isLoading: loading || morning.loading,
                           openSleep: { openSleep(selectedNight) })
    }

    private func metricLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(ZoopType.font(size: 12, weight: .medium, relativeTo: .caption)).foregroundStyle(ZoopStyle.secondary)
    }

    private func sectionHeading(_ title: String) -> some View {
        HStack(spacing: 12) {
            Text(title).font(ZoopStyle.sectionTitle).foregroundStyle(ZoopStyle.secondary)
            Rectangle().fill(ZoopStyle.separator).frame(height: 0.5)
        }.accessibilityAddTraits(.isHeader)
    }

    private var selectedWorkouts: [ZoopAPI.Workout] {
        workouts.filter { $0.startTs < (calendar.date(byAdding: .day, value: 1, to: viewedDay) ?? viewedDay) && $0.endTs > viewedDay }.sorted { $0.startTs > $1.startTs }
    }

    private var selectedSummary: ZoopAPI.Day? {
        let key = zone.key(viewedDay)
        return days.last { $0.day == key }
    }

    private var currentSteps: ZoopAPI.StepsDay? {
        guard let steps, steps.day == zone.key(viewedDay) else { return nil }
        guard steps.walking > 0 || selectedSummary != nil else { return nil }
        return steps
    }

    private func applyDemoRoute() {
        #if targetEnvironment(simulator)
        switch UserDefaults.standard.string(forKey: "demoScreen") {
        case "yesterday":
            selectedDay = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))
        case "steps": path.append(StepsView.Scope.day)
        case "steps7d", "stepsday": path.append(StepsView.Scope.week)
        case "steps30d": path.append(StepsView.Scope.month)
        default: break
        }
        #endif
    }

    private func loadHistory() async {
        guard !model.dataDevice.isEmpty, Settings.isConfigured else { return }
        let day = viewedDay, zone = self.zone, calendar = self.calendar
        let serial = model.dataDevice
        let requestID = UUID()
        loadID = requestID
        loading = true
        defer { if loadID == requestID { loading = false } }
        let scope = insightScope
        async let brief: Void = morning.reload(scope) { insightScope == scope && visible && scenePhase == .active }
        async let d = ZoopAPI.days(deviceId: serial, limit: 30, zone: zone)
        async let n = ZoopAPI.nights(deviceId: serial, limit: 30)
        async let m = ZoopAPI.minutes(deviceId: serial, day: day, zone: zone)
        async let w: Void = model.activity.reload(device: serial, from: day, to: calendar.date(byAdding: .day, value: 1, to: day))
        async let s = ZoopAPI.steps(deviceId: serial, day: day, zone: zone)
        await brief
        let fetchedDays = try? await d
        let fetchedNights = try? await n
        let fetchedMinutes = try? await m
        let fetchedWorkouts: Void? = try? await w
        let fetchedSteps = try? await s
        // A slow response from a previous tap must never replace the chosen day.
        guard !Task.isCancelled, loadID == requestID, insightScope == scope else { return }
        if let fetchedDays { days = fetchedDays }
        if let fetchedNights { nights = fetchedNights }

        minutes = fetchedMinutes ?? []
        steps = fetchedSteps
        if let fetchedSteps { model.stepsReminder.receive(fetchedSteps, scope: model.health.reminderScope) }
        loadedDay = day
        historyFailed = fetchedDays == nil || fetchedNights == nil || fetchedMinutes == nil
            || fetchedWorkouts == nil || fetchedSteps == nil
    }

    private var sleepGoalScope: SleepGoalStore.Scope { .init(device: model.dataDevice, connection: Settings.connectionID) }

    private var viewedDay: Date { selectedDay ?? calendar.startOfDay(for: now) }
    private var insightScope: MorningInsightsStore.Scope {
        .init(device: model.dataDevice, day: viewedDay, connection: Settings.connectionID, timezone: zone.identifier)
    }
    private var isViewingToday: Bool { calendar.isDate(viewedDay, inSameDayAs: now) }
    private var currentMinutes: [ZoopAPI.Minute] { loadedDay == viewedDay ? minutes : [] }

    private var selectedNight: ZoopAPI.Night? {
        nights.first { calendar.isDate($0.metrics.window.offset, inSameDayAs: viewedDay) }
    }

    private var screenTitle: String {
        if isViewingToday { return "Today" }
        if calendar.isDateInYesterday(viewedDay) { return "Yesterday" }
        return viewedDay.formatted(dateStyle.weekday(.wide))
    }

    private var dayLabel: String {
        viewedDay.formatted(dateStyle.day().month(.wide).year())
    }

    private var canStepBack: Bool {
        let zone = self.zone
        guard let oldest = days.compactMap({ zone.date($0.day) }).min() else { return false }
        return viewedDay > oldest
    }

    private func stepDay(_ delta: Int) {
        guard delta < 0 ? canStepBack : !isViewingToday,
              let day = calendar.date(byAdding: .day, value: delta, to: viewedDay) else { return }
        selectedDay = calendar.isDate(day, inSameDayAs: now) ? nil : day
        historyFailed = false
    }


}
