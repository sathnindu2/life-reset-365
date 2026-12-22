# Life Reset 365

A personal iPhone app for A/L study, projects, business, fitness and daily habits. SwiftUI and SwiftData, iOS 18 or later, no account and no server. Everything is stored on the phone.

## Status

Version 0.3. Seven sections: Home, Planner, Academics, Goals, Lifestyle, Business and Profile.

- **5,000-hour programme.** Combined Mathematics (650 h), then Physics (1,250 h), then ICT (900 h), then Final Revision (2,200 h), counted from 1 January 2027. Each subject unlocks only when every lesson in the one before is finished; hours never unlock anything.
- **Lessons.** Each has an hour budget, status (Not started to Mastered), mastery checks, assessments with retakes, practice questions, notes and history. Mastered needs theory, exercises, an assessment of 80% or more, mistakes reviewed and a follow-up at least 7 days later. Combined Mathematics and Physics topics come from the official NIE syllabus documents. ICT has lessons but no topics until its syllabus is added.
- **Hours.** Only independent study counts. Lectures are tracked separately. Timer sessions are confirmed before saving, overlapping time isn't counted twice, and every correction or budget change is recorded.
- Also: goals, lifestyle, business, papers and mocks, District Rank readiness, reviews, XP, achievements, the reward shop, an offline assistant, search, backup and restore, CSV export and the reset options.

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
