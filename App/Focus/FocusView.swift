import Foundation
import LifeResetCore
import SwiftData
import SwiftUI
import UserNotifications

/// The running session. Saved outside the view so it survives a locked phone or a closed app.
struct ActiveFocus: Codable, Equatable {
    var title: String
    var categoryRaw: String
    var subject: String
    var linkedID: UUID?
    var taskID: UUID?
    var lessonID: UUID?
    var plannedMinutes: Int
    var startedAt: Date
    /// Start of the current stretch. Nil while paused.
    var runningSince: Date?
    var earlierSeconds: TimeInterval = 0
    var distractions = 0

    private static let key = "activeFocus"

    static func load() -> ActiveFocus? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(ActiveFocus.self, from: $0) }
    }

    static func store(_ focus: ActiveFocus?) {
        UserDefaults.standard.set(focus.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }

    /// Never runs past the planned time, so a forgotten timer cannot add hours.
    func elapsed(at date: Date) -> TimeInterval {
        let current = runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0
        return min(earlierSeconds + current, TimeInterval(plannedMinutes * 60))
    }

    func remaining(at date: Date) -> TimeInterval { TimeInterval(plannedMinutes * 60) - elapsed(at: date) }
}

struct FocusView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var title: String
    var category: TaskCategory
    var subject = ""
    var linkedID: UUID?
    var taskID: UUID?
    var lessonID: UUID?
    var suggestedMinutes = 45

    @State private var active: ActiveFocus?
    @State private var minutes = 45
    @State private var savedMinutes: Int?
    /// A finished study session waiting for its details before it is saved.
    @State private var pending: SessionDraft?

    var body: some View {
        NavigationStack {
            if let pending {
                SessionSaveForm(draft: pending) { saved in
                    savedMinutes = saved
                    self.pending = nil
                }
            } else {
            VStack(spacing: 28) {
                Spacer()
                VStack(spacing: 6) {
                    Text(category.label).secondaryText()
                    Text(active?.title ?? title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                }
                if let savedMinutes {
                    finished(savedMinutes)
                } else if let active {
                    TimelineView(.periodic(from: .now, by: 1)) { timeline in
                        running(active, now: timeline.date)
                    }
                } else {
                    setup
                }
                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FocusBackdrop().ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(active == nil ? "Close" : "Hide") { dismiss() }
                }
            }
            }
        }
        .interactiveDismissDisabled(pending != nil)
        .onAppear {
            minutes = min(max(suggestedMinutes, 5), 120)
            active = ActiveFocus.load()
            if pending == nil { pending = SessionDraft.load() }
        }
    }

    // MARK: States

    private var setup: some View {
        VStack(spacing: 20) {
            FocusRing(progress: 0, time: "\(minutes):00", caption: "Focus time", size: 190)
            Picker("Length", selection: $minutes) {
                ForEach([25, 45, 50, 60], id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            DurationStepper(title: "Length", minutes: $minutes, range: 5...120, step: 5)
            Text("This app can't block other apps. Turn on a Focus in Control Centre to silence them.")
                .secondaryText()
                .multilineTextAlignment(.center)
            Button {
                update(ActiveFocus(title: title, categoryRaw: category.rawValue, subject: subject, linkedID: linkedID,
                                   taskID: taskID, lessonID: lessonID, plannedMinutes: minutes, startedAt: .now,
                                   runningSince: .now))
            } label: {
                Image(systemName: "play.fill")
                    .font(.title.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(Theme.accent, in: Circle())
                    .shadow(color: Theme.purple.opacity(0.7), radius: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start")
            QuoteCard()
        }
    }

    private func running(_ focus: ActiveFocus, now: Date) -> some View {
        let left = max(0, Int(focus.remaining(at: now).rounded(.up)))
        let share = focus.elapsed(at: now) / TimeInterval(max(focus.plannedMinutes, 1) * 60)
        return VStack(spacing: 24) {
            FocusRing(progress: share, time: String(format: "%d:%02d", left / 60, left % 60),
                      caption: focus.runningSince == nil ? "Paused" : "Focus time")
            if left == 0 {
                Text("Time's up. Take a 10 minute break.").font(.headline)
                PrimaryButton("Save session", icon: "checkmark") { finish(focus, at: now) }
                Button("Keep going for 15 more minutes") {
                    var next = focus
                    next.earlierSeconds = focus.elapsed(at: now)
                    next.runningSince = .now
                    next.plannedMinutes += 15
                    update(next)
                }
            } else {
                HStack(spacing: 12) {
                    Button {
                        var next = focus
                        if focus.runningSince == nil {
                            next.runningSince = .now
                        } else {
                            next.earlierSeconds = focus.elapsed(at: .now)
                            next.runningSince = nil
                        }
                        update(next)
                    } label: {
                        Label(focus.runningSince == nil ? "Resume" : "Pause",
                              systemImage: focus.runningSince == nil ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    Button {
                        finish(focus, at: .now)
                    } label: {
                        Label("Finish", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .buttonStyle(.bordered)
                Button {
                    var next = focus
                    next.distractions += 1
                    update(next)
                } label: {
                    Label(focus.distractions == 0 ? "I got distracted" : "Distracted \(focus.distractions)×",
                          systemImage: "hand.raised")
                }
                .secondaryText()
            }
        }
    }

    private func finished(_ minutes: Int) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 64)).foregroundStyle(Theme.green)
            Text(minutes == 0 ? "Under a minute, so nothing was saved." : "\(DayTime.duration(minutes)) saved").font(.headline)
            if minutes > 0, let task = openTask {
                PrimaryButton("Mark this task as done", icon: "checkmark") {
                    TaskActions.complete(task, in: context)
                    dismiss()
                }
            }
            BreakTimer()
            Button("Close") { dismiss() }
        }
    }

    private var openTask: PlanTask? {
        guard let taskID else { return nil }
        return Records.all(PlanTask.self, in: context).first { $0.uid == taskID && $0.status == .planned }
    }

    // MARK: Actions

    private func update(_ focus: ActiveFocus?) {
        active = focus
        ActiveFocus.store(focus)

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["focus-end"])
        guard let focus, focus.runningSince != nil else { return }
        let left = focus.remaining(at: .now)
        guard left > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Focus session finished"
        content.body = "\(focus.title): take a break."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "focus-end", content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }

    private func finish(_ focus: ActiveFocus, at date: Date) {
        let worked = Int(focus.elapsed(at: date) / 60)
        update(nil)
        guard worked > 0 else {
            savedMinutes = 0
            return
        }
        // Study counts towards the hour budget, so its details are confirmed before saving.
        if (TaskCategory(rawValue: focus.categoryRaw) ?? .study).isAcademic {
            let draft = SessionDraft(focus: focus, measuredMinutes: worked)
            SessionDraft.store(draft)
            pending = draft
            return
        }
        savedMinutes = worked

        let session = FocusSession(start: focus.startedAt, plannedMinutes: focus.plannedMinutes, minutes: worked,
                                   category: TaskCategory(rawValue: focus.categoryRaw) ?? .study, title: focus.title)
        session.subjectName = focus.subject
        session.linkedID = focus.linkedID
        session.taskID = focus.taskID
        session.distractions = focus.distractions
        context.insert(session)
        TaskActions.topic(focus.linkedID, in: context)?.lastStudied = .now
        try? context.save()

        if worked >= 25 {
            XP.award(.timedFocus, key: "timer-\(Int(focus.startedAt.timeIntervalSince1970))", note: focus.title, in: context)
        }
        XP.syncFocus(on: focus.startedAt, in: context)
        TaskActions.syncProject(focus.linkedID, in: context)
        try? context.save()
    }
}

/// A short break after a focus session, with a notification when it's over.
private struct BreakTimer: View {
    @State private var length = 10
    @State private var endsAt: Date?

    var body: some View {
        if let endsAt {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let left = max(0, Int(endsAt.timeIntervalSince(timeline.date)))
                Text(left == 0 ? "Break's over" : String(format: "Break: %d:%02d", left / 60, left % 60))
                    .font(.title3.monospacedDigit())
            }
        } else {
            HStack {
                Picker("Break", selection: $length) {
                    ForEach([5, 10, 15, 20], id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.segmented)
                Button("Start break") {
                    let end = Date.now.addingTimeInterval(TimeInterval(length * 60))
                    endsAt = end
                    let content = UNMutableNotificationContent()
                    content.title = "Break's over"
                    content.body = "Back to it when you're ready."
                    content.sound = .default
                    UNUserNotificationCenter.current().add(UNNotificationRequest(
                        identifier: "break-end", content: content,
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(length * 60), repeats: false)))
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

/// The big glowing timer ring.
struct FocusRing: View {
    var progress: Double
    var time: String
    var caption: String
    var size: CGFloat = 250

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Theme.purple.opacity(0.28), Theme.background.opacity(0.2)], center: .center,
                                     startRadius: 10, endRadius: size / 2))
            Circle().stroke(Theme.raised.opacity(0.7), lineWidth: 10)
            Circle()
                .trim(from: 0, to: min(1, max(0.001, progress)))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: Theme.lilac.opacity(0.8), radius: 12)
            Circle().stroke(Theme.lilac.opacity(0.25), lineWidth: 1).padding(-14)
            VStack(spacing: 6) {
                Text(time)
                    .font(.system(size: size * 0.24, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(caption).font(.headline).foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.4), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(caption), \(time) left")
    }
}

struct QuoteCard: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bolt.fill").font(.title3).foregroundStyle(Theme.amber)
            Text("Small steps make big changes.").font(.subheadline)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Theme.card.opacity(0.8), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.stroke))
    }
}

/// Night sky with two small planets and a wave, behind the timer.
struct FocusBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                NovaBackground()
                Circle()
                    .fill(LinearGradient(colors: [Theme.raised, Theme.card], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 70, height: 70)
                    .position(x: geo.size.width * 0.08, y: geo.size.height * 0.62)
                Circle()
                    .fill(LinearGradient(colors: [Theme.purple.opacity(0.7), Theme.deep.opacity(0.4)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 22, height: 22)
                    .position(x: geo.size.width * 0.9, y: geo.size.height * 0.48)
                WaveShape()
                    .fill(LinearGradient(colors: [Theme.purple.opacity(0.35), Theme.deep.opacity(0.15)], startPoint: .top, endPoint: .bottom))
                    .frame(height: geo.size.height * 0.22)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}
