import LifeResetCore
import SwiftUI

/// Deep night purple, after the dashboard picture you chose.
enum Theme {
    static let background = Color(red: 0.043, green: 0.035, blue: 0.118)
    static let backgroundTop = Color(red: 0.090, green: 0.063, blue: 0.220)
    static let card = Color(red: 0.090, green: 0.078, blue: 0.180)
    static let cardTop = Color(red: 0.125, green: 0.106, blue: 0.250)
    static let raised = Color(red: 0.165, green: 0.145, blue: 0.300)
    static let stroke = Color.white.opacity(0.08)
    static let purple = Color(red: 0.545, green: 0.361, blue: 0.965)
    static let lilac = Color(red: 0.725, green: 0.635, blue: 1.0)
    static let deep = Color(red: 0.400, green: 0.200, blue: 0.850)
    static let blue = Color(red: 0.25, green: 0.60, blue: 1.0)
    static let green = Color(red: 0.25, green: 0.80, blue: 0.55)
    static let amber = Color(red: 1.0, green: 0.72, blue: 0.30)
    static let red = Color(red: 1.0, green: 0.42, blue: 0.45)
    static let secondary = Color(red: 0.66, green: 0.64, blue: 0.80)

    static let accent = LinearGradient(colors: [deep, purple, lilac], startPoint: .leading, endPoint: .trailing)
    static let cardFill = LinearGradient(colors: [cardTop, card], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let glowFill = LinearGradient(colors: [Color(red: 0.36, green: 0.20, blue: 0.80), Color(red: 0.20, green: 0.12, blue: 0.45)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)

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
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.stroke))
    }
}

/// A brighter card with a violet glow, for the one thing that matters most on a screen.
struct GlowCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 24).fill(Theme.glowFill)
                    WaveShape()
                        .fill(Theme.lilac.opacity(0.18))
                        .frame(height: 70)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.lilac.opacity(0.25)))
            .shadow(color: Theme.purple.opacity(0.35), radius: 18, y: 8)
    }
}

/// The soft wave along the bottom of the highlight cards.
struct WaveShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.maxY))
        path.addLine(to: CGPoint(x: 0, y: rect.maxY * 0.75))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                      control1: CGPoint(x: rect.maxX * 0.45, y: rect.maxY * 1.1),
                      control2: CGPoint(x: rect.maxX * 0.6, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Night sky with a violet glow and a distant ridge, behind every screen.
struct NovaBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.backgroundTop, Theme.background, Theme.background],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.purple.opacity(0.35), .clear], center: .topTrailing, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [Theme.deep.opacity(0.22), .clear], center: .bottomLeading, startRadius: 10, endRadius: 380)
        }
    }
}

/// An abstract mountain at dusk for the Home header. Drawn, not a photo.
struct MountainArt: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Circle()
                    .stroke(Theme.lilac.opacity(0.35), lineWidth: 1.5)
                    .frame(width: w * 0.9, height: w * 0.9)
                    .offset(x: w * 0.38, y: -h * 0.55)
                    .blur(radius: 0.5)
                Circle()
                    .fill(RadialGradient(colors: [Theme.lilac.opacity(0.35), .clear], center: .center, startRadius: 2, endRadius: w * 0.4))
                    .frame(width: w * 0.8, height: w * 0.8)
                    .offset(x: w * 0.3, y: -h * 0.1)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.25, y: h))
                    p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.45))
                    p.addLine(to: CGPoint(x: w * 0.62, y: h * 0.52))
                    p.addLine(to: CGPoint(x: w * 0.72, y: h * 0.22))
                    p.addLine(to: CGPoint(x: w * 0.86, y: h * 0.48))
                    p.addLine(to: CGPoint(x: w, y: h * 0.40))
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(red: 0.55, green: 0.42, blue: 0.85), Color(red: 0.12, green: 0.09, blue: 0.28)],
                                     startPoint: .top, endPoint: .bottom))
                Path { p in
                    p.move(to: CGPoint(x: w * 0.72, y: h * 0.22))
                    p.addLine(to: CGPoint(x: w * 0.66, y: h * 0.55))
                    p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.6))
                    p.addLine(to: CGPoint(x: w * 0.86, y: h * 0.48))
                    p.closeSubpath()
                }
                .fill(Color.white.opacity(0.18))
                LinearGradient(colors: [.clear, Theme.background.opacity(0.9)], startPoint: .top, endPoint: .bottom)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                Capsule().fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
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
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: Theme.purple.opacity(0.45), radius: 10, y: 4)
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
        .scrollContentBackground(.hidden)
        .background(NovaBackground().ignoresSafeArea())
    }
}

extension View {
    /// Forms and lists on the app's night background.
    func themedForm() -> some View {
        scrollContentBackground(.hidden).background(NovaBackground().ignoresSafeArea())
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
                        .background(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.raised),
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

/// Every form in the app: SwiftUI's form with rows on the purple card colour instead of plain grey.
/// Rows that set their own background keep it.
struct Form<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        SwiftUI.Form {
            content.listRowBackground(Theme.card.opacity(0.92))
        }
    }
}
