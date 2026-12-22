# Life Reset 365

A personal iPhone app for A/L study, projects, business, fitness and daily habits. SwiftUI and SwiftData, iOS 18 or later, no account and no server. Everything is stored on the phone.

## Status

Version 0.2. Seven sections: Home, Planner, Academics, Goals, Lifestyle, Business and Profile.

- Your setup is pre-filled: Combined Mathematics, Physics and ICT, the A/L exam on 23 July 2028, a District Rank ambition, 6,000 study hours, gym 4 times a week, 90 minutes of free time and 3 litres of water. All of it can be changed.
- Academics: topic statuses, study timer and manual logging, the 6,000-hour dashboard, past papers, mocks and District Rank readiness.
- Goals: long-term goals with yearly to daily milestones that feed the evening plan.
- Lifestyle: gym with sets and reps, routines, water, sleep, habits, free time, social media, skills and journal.
- Business: activities, customers, follow-ups, revenue and analytics.
- Progress: XP, levels, ranks, achievements, the reward shop, Life Score, and weekly and monthly reviews.
- Offline assistant, global search, JSON backup and restore, CSV export, and three reset options.

## Build it without a Mac

1. Put this folder in a GitHub repository, on a branch called `main`.
2. GitHub runs `.github/workflows/build.yml`. It tests the planning engine, builds the app, opens it in an iPhone simulator, takes a screenshot and fails if the app crashes.
3. A successful build appears under **Releases** with `LifeReset365.ipa` attached.

The `.ipa` is unsigned. iPhones only run signed apps, so it still needs one of these:

| | Free Apple ID | Apple Developer Program |
|---|---|---|
| Cost | Free | US$99 a year |
| Who | Anyone | Legal adults |
| Install with | A sideloading app such as SideStore | TestFlight |
| Refresh | Every 7 days | New build every 90 days |
| Computer needed | Windows or Mac, except on iOS 27 | No |

TestFlight needs a signing step that is not in the workflow yet.

## Build it on a Mac

```
brew install xcodegen
xcodegen generate
open LifeReset365.xcodeproj
```

Choose your team under Signing & Capabilities, then press Run.

## Folders

- `Core/` is the planning logic with its tests: scheduler, priorities, project planning, spaced repetition, pace, XP, Life Score. It has no UI and no database. Run `swift test --package-path Core`.
- `App/Models` holds the database models.
- `App/Scheduler` turns the questionnaire into a timetable and handles finishing, moving and splitting tasks.
- `App/Academic`, `Projects`, `Focus`, `Habits`, `Gamification`, `Dashboard`, `Onboarding`, `Settings`, `Notifications` and `Analytics` are the features.
- `project.yml` describes the Xcode project. Change it instead of the generated `.xcodeproj`.

## Rules the planner keeps

- Nothing overlaps, and fixed commitments are never moved.
- Sleep is at least 8 hours for teenagers and 7 for adults. Bedtime moves earlier if it has to.
- Classes, study, projects and business together stop at 10 hours a day.
- Work that does not fit is listed as left out, with the reason.
- A plan is saved only after you approve it.
- No syllabus content is included. You paste it from the official document.

## Not built yet

- Online AI assistant, which needs a small server to keep the API key secret. The offline assistant answers from local data.
- Apple Health. (Apple Calendar is optional and can be turned on in Profile.)
- Automatic Screen Time, which needs Apple's Family Controls permission. Logging is manual.
