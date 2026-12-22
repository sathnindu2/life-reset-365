import LifeResetCore
import SwiftUI

enum Theme {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.055)
    static let card = Color(red: 0.085, green: 0.085, blue: 0.12)
    static let raised = Color(red: 0.135, green: 0.135, blue: 0.185)
    static let purple = Color(red: 0.60, green: 0.43, blue: 1.0)
    static let blue = Color(red: 0.25, green: 0.60, blue: 1.0)
    static let green = Color(red: 0.25, green: 0.80, blue: 0.55)
    static let amber = Color(red: 1.0, green: 0.72, blue: 0.30)
    static let red = Color(red: 1.0, green: 0.42, blue: 0.45)
    static let secondary = Color(red: 0.66, green: 0.66, blue: 0.74)

    static let accent = LinearGradient(colors: [purple, blue], startPoint: .leading, endPoint: .trailing)

    static func color(_ category: TaskCategory) -> Color {
        switch category {
        case .study, .revision, .pastPaper: return purple
        case .lesson, .appointment: return blue
        case .project, .business: return amber
        case .fitness, .selfCare: return green
        case .personal: return Color(red: 0.95, green: 0.55, blue: 0.80)
        case .travel, .meal, .rest: return secondary
        case .leisure: return Color(red: 0.35, green: 0.85, blue: 0.90)
        }
    }

    static func icon(_ category: TaskCategory) -> String {
        switch category {
        case .study: return "book.fill"
        case .revision: return "arrow.triangle.2.circlepath"
        case .pastPaper: return "doc.text.fill"
        case .project: return "folder.fill"
        case .business: return "briefcase.fill"
        case .fitness: return "figure.strengthtraining.traditional"
        case .selfCare: return "sparkles"
        case .personal: return "person.fill"
        case .lesson: return "graduationcap.fill"
        case .appointment: return "calendar"
        case .travel: return "car.fill"
        case .meal: return "fork.knife"
        case .rest: return "cup.and.saucer.fill"
        case .leisure: return "gamecontroller.fill"
        }
    }

    static func color(_ status: PaceStatus) -> Color {
        switch status {
        case .ahead, .onTrack: return green
        case .slightlyBehind: return amber
        case .significantlyBehind: return red
        }
    }
}

// MARK: - Building blocks

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct Ring: View {
    /// 0–1. Nil draws an empty ring with a dash.
    var value: Double?
    var label: String
    var size: CGFloat = 72

    var body: some View {
        ZStack {
            Circle().stroke(Theme.raised, lineWidth: size / 9)
            Circle()
                .trim(from: 0, to: min(1, max(0, value ?? 0)))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: size / 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(label)
                .font(.system(size: size / 3.6, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .padding(size / 7)
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.4), value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

struct Bar: View {
    var value: Double
    var color: Color = Theme.purple
    /// Draws a marker where progress should be by now.
    var marker: Double?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.raised)
                Capsule().fill(color)
                    .frame(width: geometry.size.width * min(1, max(0, value)))
                if let marker {
                    Rectangle().fill(.white)
                        .frame(width: 2)
                        .offset(x: max(0, geometry.size.width * min(1, max(0, marker)) - 1))
                }
            }
        }
        .frame(height: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int((value * 100).rounded())) percent")
    }
}

struct PrimaryButton: View {
    var title: String
    var icon: String?
    var action: () -> Void

    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.purple.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// Dark scrolling page used by every dashboard.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 14) { content }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
        }
        .background(Theme.background)
    }
}

extension View {
    /// Forms and lists on the app's dark background.
    func themedForm() -> some View {
        scrollContentBackground(.hidden).background(Theme.background)
    }

    func secondaryText() -> some View {
        font(.subheadline).foregroundStyle(Theme.secondary)
    }
}

// MARK: - Inputs

/// Picks a time of day stored as minutes after midnight.
struct TimeField: View {
    var title: String
    @Binding var minutes: Int

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { Date.now.startOfDay.addingTimeInterval(TimeInterval((minutes % DayTime.day) * 60)) },
            set: { minutes = $0.minutesIntoDay }
        ), displayedComponents: .hourAndMinute)
    }
}

struct DurationStepper: View {
    var title: String
    @Binding var minutes: Int
    var range: ClosedRange<Int> = 0...480
    var step = 15

    var body: some View {
        Stepper(value: $minutes, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(minutes == 0 ? "None" : DayTime.duration(minutes))
                    .foregroundStyle(Theme.secondary)
                    .monospacedDigit()
            }
        }
    }
}

struct WeekdayPicker: View {
    @Binding var mask: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Weekdays.all, id: \.self) { day in
                let isOn = Weekdays.contains(mask, weekday: day)
                Button {
                    mask ^= (1 << day)
                } label: {
                    Text(String(Weekdays.short(day).prefix(2)))
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? Theme.purple.opacity(0.85) : Theme.raised,
                                    in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(isOn ? .white : Theme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Weekdays.short(day))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

struct RatingPicker: View {
    var title: String
    @Binding var value: Int
    var low: String
    var high: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            Picker(title, selection: $value) {
                ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .font(.caption)
            .foregroundStyle(Theme.secondary)
        }
    }
}

struct PriorityPicker: View {
    @Binding var raw: Int

    var body: some View {
        Picker("Priority", selection: $raw) {
            ForEach(PriorityLevel.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
        }
    }
}
