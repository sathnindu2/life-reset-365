import LifeResetCore
import SwiftData
import SwiftUI
import UIKit

@main
struct LifeResetApp: App {
    private let container: Result<ModelContainer, Error>
    @AppStorage(AccentChoice.key) private var accent = AccentChoice.purple.rawValue

    init() {
        container = Result { try ModelContainer(for: Schema(AppSchema.models)) }
        Self.styleBars()
    }

    /// Night-purple tab and navigation bars, to match the rest of the design.
    private static func styleBars() {
        let night = UIColor(red: 0.055, green: 0.043, blue: 0.140, alpha: 0.92)
        let lilac = UIColor(red: 0.725, green: 0.635, blue: 1.0, alpha: 1)
        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundColor = night
        for layout in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            layout.selected.iconColor = lilac
            layout.selected.titleTextAttributes = [.foregroundColor: lilac]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let bold = UIFont.systemFont(ofSize: 32, weight: .heavy)
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.backgroundColor = night
        scrolled.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: bold]
        let top = UINavigationBarAppearance()
        top.configureWithTransparentBackground()
        top.largeTitleTextAttributes = [.foregroundColor: UIColor.white, .font: bold]
        UINavigationBar.appearance().standardAppearance = scrolled
        UINavigationBar.appearance().compactAppearance = scrolled
        UINavigationBar.appearance().scrollEdgeAppearance = top
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch container {
                case .success(let container):
                    RootView().modelContainer(container)
                case .failure(let error):
                    // Never wipe the data automatically. Show what went wrong instead.
                    ContentUnavailableView("Your data could not be opened", systemImage: "externaldrive.badge.xmark",
                                           description: Text(error.localizedDescription))
                }
            }
            .preferredColorScheme(.dark)
            .tint(AccentChoice(rawValue: accent)?.color ?? Theme.purple)
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var profiles: [UserProfile]

    var body: some View {
        Group {
            if let profile = profiles.first {
                if profile.onboardingDone {
                    MainTabs()
                } else {
                    OnboardingView(profile: profile)
                }
            } else {
                NovaBackground().ignoresSafeArea()
            }
        }
        .task(id: profiles.first?.onboardingDone) {
            // You asked for the Fin & Min and derma stamp reminders, so permission is asked for once.
            // Skipped in the automated build check, where nobody can answer it.
            let key = "reminders.careAsked"
            guard !ProcessInfo.processInfo.arguments.contains("-skipOnboarding"),
                  !UserDefaults.standard.bool(forKey: key),
                  profiles.first?.onboardingDone == true else { return }
            UserDefaults.standard.set(true, forKey: key)
            if await Reminders.requestPermission() {
                Records.profile(in: context).remindersOn = true
                try? context.save()
                Reminders.rebuild(in: context)
            }
        }
        .onAppear {
            seedIfNeeded()
            Migration.run(in: context)
            // Used only by the automated build check to open each section. No data is added.
            if ProcessInfo.processInfo.arguments.contains("-skipOnboarding") {
                let profile = Records.profile(in: context)
                if !profile.onboardingDone {
                    profile.startDate = Date.now.startOfDay
                    profile.onboardingDone = true
                    try? context.save()
                    Migration.createInitialRoadmap(in: context)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, profiles.first?.onboardingDone == true else { return }
            Insights.recordTodayScore(in: context)
            Insights.recordReadiness(in: context)
            Insights.evaluateAchievements(in: context)
            Reminders.rebuild(in: context)
        }
    }

    /// Creates the empty profile and a few starter habits. Subjects and your settings come from `Migration`.
    /// No progress is filled in.
    private func seedIfNeeded() {
        guard profiles.isEmpty else { return }
        _ = Records.profile(in: context)
        let habits = [("Skincare", "sparkles"), ("Brush teeth twice", "mouth"), ("Read 10 pages", "book"),
                      ("Tidy my room", "bed.double")]
        for (index, habit) in habits.enumerated() {
            let item = Habit(title: habit.0, icon: habit.1, order: index)
            item.uid = UUID()
            context.insert(item)
        }
        try? context.save()
    }
}

enum AppTab: Hashable {
    case home, planner, academics, goals, lifestyle, business, profile
}

struct MainTabs: View {
    @Environment(\.modelContext) private var context
    @State private var tab: AppTab = MainTabs.launchTab
    @Query private var transactions: [XPTransaction]
    @Query(filter: #Predicate<Achievement> { !$0.seen }) private var newAchievements: [Achievement]
    @AppStorage("celebration.level") private var shownLevel = -1
    @State private var levelUp: String?
    @State private var checkScreen: CheckScreen? = MainTabs.launchScreen

    private var xp: Int { XP.total(transactions) }

    /// Extra screens for the automated screenshots only: `-screen planday`, `-screen focus` or `-screen plan`.
    enum CheckScreen: String, Identifiable {
        case planday, focus, plan
        var id: String { rawValue }
    }

    static var launchScreen: CheckScreen? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-screen"), index + 1 < arguments.count else { return nil }
        return CheckScreen(rawValue: arguments[index + 1])
    }

    /// `-tab academics` opens that section, for the automated screenshots.
    static var launchTab: AppTab {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-tab"), index + 1 < arguments.count else { return .home }
        switch arguments[index + 1] {
        case "planner": return .planner
        case "academics": return .academics
        case "goals": return .goals
        case "lifestyle": return .lifestyle
        case "business": return .business
        case "profile": return .profile
        default: return .home
        }
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) { HomeView(tab: $tab) }
            Tab("Planner", systemImage: "calendar", value: AppTab.planner) { ScheduleView() }
            Tab("Academics", systemImage: "graduationcap.fill", value: AppTab.academics) { StudyView() }
            Tab("Goals", systemImage: "flag.fill", value: AppTab.goals) { GoalsView() }
            Tab("Lifestyle", systemImage: "heart.fill", value: AppTab.lifestyle) { LifestyleView() }
            Tab("Business", systemImage: "briefcase.fill", value: AppTab.business) { BusinessView() }
            Tab("Profile", systemImage: "person.fill", value: AppTab.profile) { ProfileView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .overlay { celebration }
        .fullScreenCover(item: $checkScreen) { screen in
            switch screen {
            case .planday:
                NavigationStack {
                    if let lesson = Program.subjects(in: context).first?.lessons.dropFirst().first {
                        LessonView(lesson: lesson)
                    }
                }
            case .focus:
                FocusView(title: "Accounting: Day 2", category: .study, subject: "Accounting", suggestedMinutes: 25)
            case .plan:
                NavigationStack { ProgramDashboardView() }
            }
        }
        .onAppear {
            Insights.evaluateAchievements(in: context)
            WeeklyChallenges.award(in: context)
            if shownLevel < 0 { shownLevel = Levels.info(xp: xp).index }
        }
        .onChange(of: xp) { _, value in
            Insights.evaluateAchievements(in: context)
            WeeklyChallenges.award(in: context)
            let level = Levels.info(xp: value)
            if level.index > shownLevel {
                levelUp = level.title
                Feedback.play(.levelUp)
            }
            shownLevel = level.index
        }
        .onChange(of: newAchievements.count) { old, new in
            if new > old { Feedback.play(.achievement) }
        }
    }

    @ViewBuilder private var celebration: some View {
        if let title = levelUp {
            CelebrationView(icon: "arrow.up.circle.fill", heading: "Level up", title: title,
                            detail: "You reached a new level through work you actually did.") {
                levelUp = nil
            }
        } else if let achievement = newAchievements.first,
                  let definition = AchievementCatalog.definition(achievement.key) {
            CelebrationView(icon: definition.icon, heading: "Achievement unlocked", title: definition.title,
                            detail: "\(definition.detail) +\(achievement.coins) coins") {
                achievement.seen = true
                try? context.save()
            }
        }
    }
}

/// Full-screen card for level-ups and achievements. Respects Reduce Motion.
struct CelebrationView: View {
    var icon: String
    var heading: String
    var title: String
    var detail: String
    var onDismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
            VStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 72))
                    .foregroundStyle(Theme.accent)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.3)
                    .rotationEffect(.degrees(appeared || reduceMotion ? 0 : -30))
                Text(heading.uppercased()).font(.caption.weight(.bold)).foregroundStyle(Theme.secondary)
                Text(title).font(.title.weight(.bold)).multilineTextAlignment(.center)
                Text(detail).secondaryText().multilineTextAlignment(.center)
                PrimaryButton("Nice", action: onDismiss)
            }
            .padding(28)
            .frame(maxWidth: 340)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 28))
            .opacity(appeared || reduceMotion ? 1 : 0)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.6)) { appeared = true }
        }
        .accessibilityAddTraits(.isModal)
    }
}
