import SwiftUI
import Charts
import UserNotifications

/// The fasting tracker's colour, kept apart from the accent the way water has cyan.
private let fastTint = Color.indigo

/// Today's fast: a bar towards the goal with start and end buttons. Shown once fasting is switched on in Settings.
/// On an earlier day it shows the fasts that ended that day.
struct FastingRow: View {
    @Environment(AppStore.self) private var store
    /// The day being looked at on Today.
    let date: Date
    @State private var open = false

    var body: some View {
        if Fasting.isOn(store.data) {
            Group {
                if Calendar.current.isDateInToday(date) {
                    TimelineView(.periodic(from: .now, by: 30)) { context in live(now: context.date) }
                } else {
                    past
                }
            }
            .padding(.vertical, 4)
            .sheet(isPresented: $open) { FastingView() }
            .onChange(of: Fasting.current(store.data), initial: true) { FastingAlert.refresh(store.data) }
        }
    }

    private func header(_ detail: String) -> some View {
        Button { open = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "timer").font(.title2).foregroundStyle(fastTint).frame(width: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Fasting").font(.roboto(.headline))
                    Text(detail).font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the fast timer, plan and history")
    }

    @ViewBuilder private func live(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let fast = Fasting.current(store.data) {
                let length = fast.length(at: now)
                header(String(localized: "\(Fasting.text(length)) of \(Fasting.planName(fast.goalHours)) · \(Fasting.stage(hours: fast.hours(at: now)).title)"))
                ProgressView(value: min(1, length / (fast.goalHours * 3600))).tint(fastTint)
                    .accessibilityLabel("Fast").accessibilityValue("\(Fasting.text(length)) of \(Int(fast.goalHours)) hours")
                if let food = Fasting.foodDuring(fast, in: store.data, now: now) {
                    Text("Food logged at \(food.formatted(date: .omitted, time: .shortened)) during this fast.")
                        .font(.roboto(.caption)).foregroundStyle(.secondary)
                    chips {
                        Button("End at \(food.formatted(date: .omitted, time: .shortened))") { store.endFast(at: food) }
                        Button("End now") { store.endFast() }
                    }
                } else {
                    if length > Fasting.checkAfter {
                        Text("This fast has gone over 48 hours. Check the start time, or end it.").font(.roboto(.caption)).foregroundStyle(.orange)
                    } else if fast.reachedGoal(at: now) {
                        Text("Goal reached at \(fast.goalTime.formatted(date: .omitted, time: .shortened)). End the fast when you eat.")
                            .font(.roboto(.caption)).foregroundStyle(.secondary)
                    } else {
                        Text("Goal at \(fast.goalTime.formatted(date: .omitted, time: .shortened))").font(.roboto(.caption)).foregroundStyle(.secondary)
                    }
                    chips { Button("End fast") { store.endFast() } }
                }
            } else {
                header(idleDetail(now: now))
                chips {
                    Button("Start now") { store.startFast() }
                    if let planned = Fasting.missedStart(store.data, now: now) {
                        Button("From \(planned.formatted(date: .omitted, time: .shortened))") { store.startFast(at: planned) }
                    } else if let food = Fasting.lastFood(store.data, now: now) {
                        Button("From last food, \(food.formatted(date: .omitted, time: .shortened))") { store.startFast(at: food) }
                    }
                }
            }
        }
    }

    private func idleDetail(now: Date) -> String {
        let plan = Fasting.planName(Fasting.goal(store.data))
        let start = Fasting.startMinute(store.data)
        let end = Fasting.endMinute(start: start, hours: Fasting.goal(store.data))
        return String(localized: "\(plan) · fast \(Fasting.clockText(start)) to \(Fasting.clockText(end))")
    }

    @ViewBuilder private var past: some View {
        let key = dayKey(date)
        let fasts = Fasting.finished(store.data).filter { $0.end.map(dayKey) == key }
        if !fasts.isEmpty {
            header(fasts.map { fast in
                fast.reachedGoal(at: Date()) ? String(localized: "Fasted \(Fasting.text(fast.length(at: Date()))), goal reached")
                    : String(localized: "Fasted \(Fasting.text(fast.length(at: Date())))")
            }.joined(separator: " · "))
        }
    }

    private func chips<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) { content() }
            .font(.roboto(.subheadline, weight: .medium)).monospacedDigit().lineLimit(1)
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).tint(fastTint)
    }
}

/// The fast timer, the plan, what's happening in the body, the last week, the history and what the research says.
struct FastingView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Fast?
    @State private var adding = false

    var body: some View {
        NavigationStack {
            LeanrList {
                timer
                FastingPlanSection()
                stages
                week
                history
                FastingFacts()
            }
            .navigationTitle("Fasting").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $editing) { fast in FastEditor(fast: fast) }
            .sheet(isPresented: $adding) { FastEditor(fast: nil) }
        }
    }

    /// The ring ticks every second; the rows and buttons under it every 30 seconds. Each sits in its own row, since a
    /// TimelineView around a whole section would make the list treat it as one row.
    @ViewBuilder private var timer: some View {
        let fast = Fasting.current(store.data)
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                FastDial(fast: fast, goal: Fasting.goal(store.data), now: context.date, start: Fasting.startMinute(store.data))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            if let fast {
                Button { editing = fast } label: {
                    LabeledContent("Started", value: fast.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Change when this fast started")
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    LabeledContent(fast.reachedGoal(at: context.date) ? "Goal reached" : "Goal",
                                   value: fast.goalTime.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                }
            }
        } footer: {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                actions(fast, now: context.date)
            }
        }
    }

    private func actions(_ fast: Fast?, now: Date) -> some View {
        VStack(spacing: 8) {
            if let fast {
                Button { store.endFast() } label: { Text("End fast").frame(maxWidth: .infinity) }
                if let food = Fasting.foodDuring(fast, in: store.data, now: now) {
                    Button("End at \(food.formatted(date: .omitted, time: .shortened)), when food was logged") { store.endFast(at: food) }
                        .font(.roboto(.subheadline))
                }
            } else {
                Button { store.startFast() } label: { Text("Start fast").frame(maxWidth: .infinity) }
                if let planned = Fasting.missedStart(store.data, now: now) {
                    Button("Start from \(planned.formatted(date: .omitted, time: .shortened)), your planned start") { store.startFast(at: planned) }
                        .font(.roboto(.subheadline))
                } else if let food = Fasting.lastFood(store.data, now: now) {
                    Button("Start from last food, \(food.formatted(date: .omitted, time: .shortened))") { store.startFast(at: food) }
                        .font(.roboto(.subheadline))
                }
            }
        }
        .buttonStyle(.borderedProminent).controlSize(.large).tint(fastTint)
        .padding(.top, 8)
    }

    private var stages: some View {
        let hours = Fasting.current(store.data)?.hours(at: Date())
        let goal = Fasting.current(store.data)?.goalHours ?? Fasting.goal(store.data)
        return Section {
            ForEach(Fasting.stages) { stage in
                let now = hours.map { Fasting.stage(hours: $0).from == stage.from } ?? false
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(Int(stage.from)) h").font(.roboto(.subheadline, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(now ? fastTint : .secondary).frame(minWidth: 40, alignment: .leading).fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stage.title).font(.roboto(.subheadline, weight: now ? .semibold : .regular))
                        Text(stage.detail).font(.roboto(.caption)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if now { Text("Now").font(.roboto(.caption, weight: .semibold)).foregroundStyle(fastTint) }
                }
                .accessibilityElement(children: .combine)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(Int(goal)) h").font(.roboto(.subheadline, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .leading).fixedSize()
                Text("Your goal").font(.roboto(.subheadline))
            }
        } header: { Text("During a fast") } footer: {
            Text("Rough timings from fasting research. When the switch happens depends on what you last ate and how active you've been.")
        }
    }

    @ViewBuilder private var week: some View {
        let summary = Fasting.week(store.data)
        let recent = Array(Fasting.finished(store.data).prefix(14).reversed())
        if summary.count > 0 || !recent.isEmpty {
            Section("Last 7 days") {
                LabeledContent("Fasts", value: "\(summary.count)")
                LabeledContent("Goal reached", value: String(localized: "\(summary.reached) of \(summary.count)"))
                if let average = summary.averageHours { LabeledContent("Average", value: Fasting.text(average * 3600)) }
                if let longest = summary.longestHours { LabeledContent("Longest", value: Fasting.text(longest * 3600)) }
                let streak = Fasting.streak(store.data)
                if streak > 0 { LabeledContent("Streak", value: String(localized: "\(streak) days")) }
                if recent.count >= 2 {
                    Chart {
                        ForEach(recent) { fast in
                            BarMark(x: .value("Fast", fast.start, unit: .day), y: .value("Hours", fast.hours(at: Date())))
                                .foregroundStyle(fast.reachedGoal(at: Date()) ? fastTint : fastTint.opacity(0.35))
                                .cornerRadius(3)
                        }
                        RuleMark(y: .value("Goal", Fasting.goal(store.data)))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.secondary)
                    }
                    .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
                    .chartXAxis { AxisMarks(values: .stride(by: .day, count: max(1, recent.count / 5))) { AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                    .frame(height: 140)
                    .accessibilityLabel("Hours fasted for your last \(recent.count) fasts, against your goal")
                }
            }
        }
    }

    private var history: some View {
        Section {
            ForEach(Fasting.finished(store.data).prefix(60)) { fast in
                Button { editing = fast } label: { FastHistoryRow(fast: fast).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .swipeActions { Button("Delete", role: .destructive) { store.deleteFast(fast.id) } }
            }
            Button { adding = true } label: { Label("Add a past fast", systemImage: "plus") }
        } header: { Text("History") } footer: {
            if !Fasting.finished(store.data).isEmpty { Text("Tap a fast to change its times. Swipe to delete.") }
        }
    }
}

/// The ring for the running fast, or the plan when there isn't one.
struct FastDial: View {
    let fast: Fast?
    let goal: Double
    let now: Date
    /// When the planned fast starts, in minutes after midnight, shown under the plan when no fast is going.
    var start: Int? = nil
    @ScaledMetric(relativeTo: .title) private var size = 200.0

    var body: some View {
        let length = fast?.length(at: now) ?? 0
        let target = (fast?.goalHours ?? goal) * 3600
        let reached = length >= target && fast != nil
        ZStack {
            Circle().stroke(fastTint.opacity(0.14), lineWidth: 14)
            Circle().trim(from: 0, to: min(1, length / max(target, 1)))
                .stroke(fastTint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: min(1, length / max(target, 1)))
            VStack(spacing: 4) {
                if fast != nil {
                    Text(reached ? "Goal reached" : "Fasting").font(.roboto(.caption, weight: .medium)).foregroundStyle(reached ? fastTint : .secondary)
                    Text(Duration.seconds(length).formatted(.time(pattern: .hourMinuteSecond)))
                        .font(.display(size: 40)).monospacedDigit().minimumScaleFactor(0.6)
                    Text(reached ? String(localized: "\(Fasting.text(length - target)) past \(Fasting.planName(goal))")
                         : String(localized: "\(Fasting.text(target - length)) to go"))
                        .font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                } else {
                    Text(Fasting.planName(goal)).font(.display(size: 44))
                    Text("Fast \(Int(goal)) hours, eat in \(24 - Int(goal))").font(.roboto(.caption)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    if let start {
                        Text("\(Fasting.clockText(start)) to \(Fasting.clockText(Fasting.endMinute(start: start, hours: goal)))")
                            .font(.roboto(.caption)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            .lineLimit(1).padding(24)
        }
        .frame(width: min(size, 280), height: min(size, 280))
        .accessibilityElement(children: .combine)
    }
}

struct FastHistoryRow: View {
    let fast: Fast
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(fast.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.roboto(.subheadline)).foregroundStyle(.primary)
                if let end = fast.end {
                    Text("\(fast.start.formatted(date: .omitted, time: .shortened)) to \(end.formatted(date: .omitted, time: .shortened))")
                        .font(.roboto(.caption)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Fasting.text(fast.length(at: Date()))).font(.roboto(.subheadline, weight: .medium)).monospacedDigit().foregroundStyle(.primary)
            Image(systemName: fast.reachedGoal(at: Date()) ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(fast.reachedGoal(at: Date()) ? fastTint : .secondary)
                .accessibilityLabel(fast.reachedGoal(at: Date()) ? "Goal reached" : "Goal not reached")
        }
        .accessibilityElement(children: .combine)
    }
}

/// A 24 hour clock with the planned fast as an arc. Drag the moon to change when the fast starts, and the fork and knife
/// to change when it ends, which changes the plan's hours.
struct FastingClock: View {
    @Environment(AppStore.self) private var store
    @State private var draggingStart: Int?
    @State private var draggingHours: Double?
    @ScaledMetric(relativeTo: .body) private var size = 250.0
    private let ring = 26.0

    var body: some View {
        let start = draggingStart ?? Fasting.startMinute(store.data)
        let hours = draggingHours ?? Fasting.goal(store.data)
        let end = Fasting.endMinute(start: start, hours: hours)
        let side = min(size, 300)
        let radius = side / 2 - ring / 2 - 18
        ZStack {
            Circle().stroke(Color.orange.opacity(0.18), lineWidth: ring).frame(width: radius * 2, height: radius * 2)
            arc(from: Double(start) / 1440, length: hours / 24)
                .stroke(fastTint, style: StrokeStyle(lineWidth: ring, lineCap: .butt))
                .frame(width: radius * 2, height: radius * 2)
            ForEach(0..<24, id: \.self) { hour in
                Capsule().fill(.secondary.opacity(hour % 6 == 0 ? 0.6 : 0.25))
                    .frame(width: hour % 6 == 0 ? 2 : 1, height: hour % 6 == 0 ? 8 : 5)
                    .offset(y: -(radius - ring / 2 - 10))
                    .rotationEffect(.degrees(Double(hour) * 15))
            }
            ForEach([0, 6, 12, 18], id: \.self) { hour in
                Text(Fasting.clockText(hour * 60).replacingOccurrences(of: ":00", with: ""))
                    .font(.roboto(.caption2)).foregroundStyle(.secondary).fixedSize()
                    .offset(point(minute: hour * 60, radius: radius - ring / 2 - 28))
            }
            VStack(spacing: 3) {
                Text("Fasting").font(.roboto(.caption, weight: .medium)).foregroundStyle(fastTint)
                Text("\(Fasting.clockText(start)) to \(Fasting.clockText(end))").font(.roboto(.subheadline, weight: .semibold))
                Text("Eating").font(.roboto(.caption, weight: .medium)).foregroundStyle(.orange).padding(.top, 6)
                Text(hours >= 24 ? String(localized: "No eating window") : String(localized: "\(Fasting.clockText(end)) to \(Fasting.clockText(start))"))
                    .font(.roboto(.subheadline))
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(width: radius * 1.25)
            handle(icon: "moon.fill", minute: start, radius: radius, filled: true)
                .gesture(drag { minute in
                    draggingStart = ((Int((Double(minute) / 15).rounded()) * 15) % 1440)
                } done: {
                    if let draggingStart { store.setFastStart(draggingStart) }
                    draggingStart = nil
                })
                .accessibilityLabel("Fast starts")
                .accessibilityValue(Fasting.clockText(start))
                .accessibilityAdjustableAction { direction in
                    store.setFastStart(start + (direction == .increment ? 15 : -15))
                }
            handle(icon: "fork.knife", minute: end, radius: radius, filled: false)
                .gesture(drag { minute in
                    let span = Double((minute - start + 1440) % 1440) / 60
                    let whole = span.rounded() == 0 ? 24 : span.rounded()
                    draggingHours = min(max(whole, Fasting.goalRange.lowerBound), Fasting.goalRange.upperBound)
                } done: {
                    if let draggingHours { store.setFastGoal(draggingHours) }
                    draggingHours = nil
                })
                .accessibilityLabel("Eating starts")
                .accessibilityValue(Fasting.clockText(end))
                .accessibilityAdjustableAction { direction in
                    store.setFastGoal(hours + (direction == .increment ? 1 : -1))
                }
        }
        .frame(width: side, height: side)
        .coordinateSpace(.named("clock"))
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: draggingStart)
        .sensoryFeedback(.selection, trigger: draggingHours)
    }

    /// An arc from a fraction of the day, wrapping past midnight. Midnight is at the top.
    private func arc(from: Double, length: Double) -> some Shape {
        ArcShape(start: from, length: min(length, 1))
    }

    private func point(minute: Int, radius: Double) -> CGSize {
        let angle = Double(minute) / 1440 * 2 * .pi
        return CGSize(width: sin(angle) * radius, height: -cos(angle) * radius)
    }

    private func handle(icon: String, minute: Int, radius: Double, filled: Bool) -> some View {
        Image(systemName: icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(filled ? .white : fastTint)
            .frame(width: 34, height: 34)
            .background(Circle().fill(filled ? fastTint : Color(.systemBackground)))
            .overlay(Circle().stroke(fastTint, lineWidth: 2))
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .contentShape(Circle().inset(by: -10))
            .offset(point(minute: minute, radius: radius))
            .accessibilityElement(children: .ignore)
    }

    /// Turns a drag on a handle into the minute of the day under the finger.
    private func drag(_ changed: @escaping (Int) -> Void, done: @escaping () -> Void) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("clock"))
            .onChanged { value in
                let side = min(size, 300)
                let x = value.location.x - side / 2, y = value.location.y - side / 2
                var angle = atan2(x, -y)
                if angle < 0 { angle += 2 * .pi }
                changed(Int(angle / (2 * .pi) * 1440) % 1440)
            }
            .onEnded { _ in done() }
    }
}

/// Part of a ring, starting at a fraction of a turn from the top and running clockwise.
private struct ArcShape: Shape {
    let start: Double
    let length: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let begin = Angle.degrees(start * 360 - 90)
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                    startAngle: begin, endAngle: begin + .degrees(length * 360), clockwise: false)
        return path
    }
}

/// The fasting window on a clock, then the plan: the usual plans, a stepper for anything from 10 to 24 hours, and what
/// the research found for fasts of that length.
struct FastingPlanSection: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let goal = Fasting.goal(store.data)
        let note = Fasting.note(hours: goal)
        Section {
            FastingClock().padding(.vertical, 6)
        } header: { Text("Your fasting window") } footer: {
            Text("Drag the moon to change when you stop eating, and the fork and knife to change when you start again. \(Fasting.timingNote(startMinute: Fasting.startMinute(store.data)))")
        }
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Fasting.plans, id: \.self) { hours in
                        Button(Fasting.planName(hours)) { store.setFastGoal(hours) }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            .tint(goal == hours ? fastTint : .secondary)
                            .fontWeight(goal == hours ? .semibold : .regular)
                            .accessibilityAddTraits(goal == hours ? .isSelected : [])
                    }
                }
                .font(.roboto(.subheadline)).monospacedDigit()
            }
            Stepper(value: Binding(get: { goal }, set: { store.setFastGoal($0) }), in: Fasting.goalRange, step: 1) {
                Text("Fast for \(Int(goal)) hours").monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(note.title).font(.roboto(.headline))
                Text("Good for: \(note.goodFor)").font(.roboto(.subheadline, weight: .medium)).foregroundStyle(fastTint)
                ForEach(note.evidence, id: \.self) { line in
                    Text(line).font(.roboto(.subheadline)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .animation(.smooth, value: note)
            .accessibilityElement(children: .combine)
        } header: { Text("Plan") } footer: {
            Text("Fast for \(Int(goal)) hours and eat within the other \(24 - Int(goal)). Changing the plan also changes the fast that's going.")
        }
    }
}

/// Changes a fast's times, or logs one that has already ended.
struct FastEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Nil to log a past fast.
    let fast: Fast?
    @State private var start = Date()
    @State private var end = Date()
    @State private var loaded = false

    private var running: Bool { fast != nil && fast?.end == nil }
    private var length: TimeInterval { (running ? Date() : end).timeIntervalSince(start) }
    private var valid: Bool { start <= Date() && (running || (end > start && end <= Date())) && length <= Fasting.longestFast && length >= Fasting.shortest }

    var body: some View {
        NavigationStack {
            LeanrList {
                Section {
                    DatePicker("Started", selection: $start, in: ...Date())
                    if !running { DatePicker("Ended", selection: $end, in: start...Date()) }
                    LabeledContent("Length", value: length > 0 ? Fasting.text(length) : "–")
                } footer: {
                    if !valid { Text("A fast ends after it starts, can't be in the future and lasts up to a week.") }
                }
                if let fast {
                    Section {
                        Button("Delete fast", role: .destructive) { store.deleteFast(fast.id); dismiss() }
                    }
                }
            }
            .navigationTitle(fast == nil ? "Add a past fast" : running ? "Change start" : "Change fast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid) }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let fast { start = fast.start; end = fast.end ?? Date() }
            else {
                // Midday, today if it has passed or else yesterday, and before any fast that's going.
                let calendar = Calendar.current, now = Date()
                let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
                let base = noon <= now ? noon : calendar.date(byAdding: .day, value: -1, to: noon) ?? noon
                end = min(base, Fasting.current(store.data)?.start.addingTimeInterval(-60) ?? now)
                start = end.addingTimeInterval(-Fasting.goal(store.data) * 3600)
            }
        }
    }

    private func save() {
        let saved: Bool
        if let fast { saved = store.editFast(fast.id, start: start, end: running ? nil : end) }
        else { saved = store.addFast(start: start, end: end, goal: Fasting.goal(store.data)) }
        if saved { dismiss() } else { store.refuse(String(localized: "That fast overlaps another one. Check the times.")) }
    }
}

/// What the research says, who shouldn't fast, and the sources. Shown under the timer and from Settings.
struct FastingFacts: View {
    var body: some View {
        Section {
            ForEach(Fasting.summary, id: \.self) { line in
                Label { Text(line) } icon: { Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(fastTint) }
                    .labelStyle(SummaryLabelStyle())
            }
        } header: { Text("The research in short") }
        Section {
            Text("In a review of 99 trials (BMJ 2025), every kind of intermittent fasting led to some weight loss compared with eating as usual, about the same as cutting calories every day. Alternate-day fasting did a little better in short trials, about 1.3 kg more, which the authors judged too small to matter.")
            Text("In a 12-month trial of 139 adults (NEJM 2022), people who cut calories and ate only between 8 am and 4 pm lost 8.0 kg, and people who only cut calories lost 6.3 kg. The gap wasn't statistically clear. An eating window mostly helps by making it easier to eat less.")
            Text("In a 12-week trial of 16:8 with no other changes (JAMA Internal Medicine 2020), weight loss was no better than eating three meals a day, and the fasting group lost a little more lean mass. Keep an eye on your protein target in your eating window.")
            Text("Timing may matter for blood sugar. In a small 5-week trial of 8 men with prediabetes (Cell Metabolism 2018), eating within 6 hours and finishing before 3 pm improved insulin sensitivity and blood pressure without any weight loss.")
            Text("After about 12 hours without food the body switches from glucose to fat and ketones. Researchers think this switch drives many of fasting's effects, but most of that evidence comes from animals and short human trials.")
        } header: { Text("What the research says") }
        Section {
            Text("Intermittent fasting isn't recommended for children and teenagers, older adults, or anyone who is underweight, pregnant or breastfeeding, has or has had an eating disorder, or takes daily medicine that must be taken with food.")
            Text("If you take diabetes medicines or are having cancer treatment, talk to your doctor first.")
            Text("You can drink water at any time, including while fasting. Expect to feel hungry at first, and maybe get headaches.")
            Text("Stop and see a doctor if you feel weak, anxious or irritable, can't concentrate, or can't do your usual activities.")
        } header: { Text("Before you fast") } footer: {
            Text("From healthdirect, the Australian Government's health advice service. Leanrrr isn't medical advice.")
        }
        Section("Sources") {
            ForEach(Fasting.sources, id: \.url) { source in
                Link(destination: source.url) { Label(source.title, systemImage: "doc.text") }
            }
        }
    }
}

/// A small dot lined up with the first line of the text, for the research summary.
private struct SummaryLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon.alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
            configuration.title
        }
    }
}

/// Switches the tracker on or off, sets the plan and the goal alert. The tracker is for adults only.
struct FastingSettings: View {
    @Environment(AppStore.self) private var store
    @AppStorage(FastingAlert.onKey) private var alert = true
    @AppStorage(AgeCheck.categoryKey) private var age = ""

    private var adult: Bool { AgeCategory(rawValue: age).map { $0 == .adult } ?? true }

    var body: some View {
        LeanrList {
            Section {
                Toggle(isOn: Binding(get: { Fasting.isOn(store.data) && adult }, set: { on in
                    store.setFasting(on: on)
                    FastingAlert.refresh(store.data)
                })) { Label("Fasting on Today", systemImage: "timer") }
                .disabled(!adult)
            } footer: {
                Text(adult ? "Adds a fast timer to Today, between water and steps. Fasts never change your calories or targets."
                     : "The fasting tracker is for adults (18 and over).")
            }
            if Fasting.isOn(store.data) && adult {
                FastingPlanSection()
                Section {
                    Toggle("Tell me when I reach my goal", isOn: $alert)
                        .onChange(of: alert) { FastingAlert.refresh(store.data) }
                }
            }
            FastingFacts()
        }
        .navigationTitle("Fasting")
    }
}

/// One notification when the running fast reaches its goal. Rebooked whenever the fast changes.
@MainActor enum FastingAlert {
    static let onKey = "fasting.alert"
    static let id = "fasting.goal"
    static var isOn: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }

    static func refresh(_ data: AppData) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard isOn, Fasting.isOn(data), let fast = Fasting.current(data), fast.goalTime.timeIntervalSinceNow > 5 else { return }
        let plan = Fasting.planName(fast.goalHours)
        Task {
            guard await MealReminders.requestPermission() else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Fast complete")
            content.body = String(localized: "You've fasted \(Int(fast.goalHours)) hours, your \(plan) goal. End the fast in Leanrrr when you eat.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(5, fast.goalTime.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
