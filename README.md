# Life Reset 365

A personal iPhone app for A/L study, projects, business, fitness and daily habits. SwiftUI and SwiftData, iOS 18 or later, no account and no server. Everything is stored on the phone.

## Status

Version 0.1 covers Phases 1 to 3 of the plan, plus basic tracking and XP. **The Swift code has not been compiled yet.** It was written on Linux, where Apple's tools don't run. The first GitHub build will show whether anything needs fixing.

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
| iPhone only | iOS 27, or a computer once on iOS 18–26 | Yes |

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

- AI chat assistant, which needs a small server to keep the API key secret
- Weekly and monthly reports
- Achievements and reward shop
- Business dashboard with revenue and customers
- Journal and search
- Backup, restore and export
- Apple Calendar and Apple Health
- Automatic Screen Time, which needs Apple's approval. Logging is manual for now.
