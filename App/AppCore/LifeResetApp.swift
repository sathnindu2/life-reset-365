import SwiftData
import SwiftUI

@main
struct LifeResetApp: App {
    private let container: Result<ModelContainer, Error>

    init() {
        container = Result { try ModelContainer(for: Schema(AppSchema.models)) }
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
            .tint(Theme.purple)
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
                Theme.background.ignoresSafeArea()
            }
        }
        .onAppear { seedIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, profiles.first?.onboardingDone == true else { return }
            Insights.recordTodayScore(in: context)
            Reminders.rebuild(in: context)
        }
    }

    /// Creates the empty profile, the three subjects and a few starter habits. No progress is filled in.
    private func seedIfNeeded() {
        guard profiles.isEmpty else { return }
        _ = Records.profile(in: context)
        for (index, name) in ["Business Studies", "Economics", "ICT"].enumerated() {
            context.insert(Subject(name: name, order: index))
        }
        let habits = [("Skincare", "sparkles"), ("Brush teeth twice", "mouth"), ("Read 10 pages", "book"),
                      ("Stay under my screen-time limit", "iphone.slash")]
        for (index, habit) in habits.enumerated() {
            context.insert(Habit(title: habit.0, icon: habit.1, order: index))
        }
        try? context.save()
    }
}

enum AppTab: Hashable {
    case home, study, schedule, progress, profile
}

struct MainTabs: View {
    @State private var tab: AppTab = .home

    var body: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab)
                .tabItem { Label("Home", systemImage: "house.fill") }.tag(AppTab.home)
            StudyView()
                .tabItem { Label("Study", systemImage: "book.fill") }.tag(AppTab.study)
            ScheduleView()
                .tabItem { Label("Schedule", systemImage: "calendar") }.tag(AppTab.schedule)
            ProgressTab()
                .tabItem { Label("Progress", systemImage: "chart.bar.fill") }.tag(AppTab.progress)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.fill") }.tag(AppTab.profile)
        }
    }
}
