<div align="center">

# Pace

**Training analysis for runners and cyclists, built on Apple Health. No account, no server and no subscription.**

![Swift](https://img.shields.io/badge/SwiftUI-iOS_18%2B-F05138?logo=swift&logoColor=white)
![HealthKit](https://img.shields.io/badge/HealthKit-read_only-FF2D55)
![Dependencies](https://img.shields.io/badge/dependencies-none-2EA44F)

![Activities, training and maps](Screenshots/hero.png)

</div>

Pace reads the workouts an Apple Watch has saved to Apple Health and analyses them on the iPhone. I built it because I wanted the detailed analysis that usually sits behind a subscription, without sending my health data to anyone.

## Highlights

- **Full run analysis**: pace, heart rate, elevation, cadence and power charts that move together with the map
- **Coach**: suggests today's run and explains why, and builds 5K to marathon plans that adapt to you
- **Fitness and freshness**: how fit and how tired you are, from your own history
- **Best efforts and race predictions**, found anywhere inside a workout
- **Maps**: a personal heatmap, segments and matched routes
- **Widgets, Siri and background sync**

![Records, coach and run analysis](Screenshots/more.png)

<sub>All screenshots use the app's built-in sample data. No real workouts, routes or health data are shown.</sub>

## Interesting problems

- **Reading years of workouts quickly.** Each workout is analysed once, in parallel, and cached. Later launches only look at what's new.
- **Never saving a wrong result.** Health data can't be read while an iPhone is locked, so an unreadable workout is retried later and not saved as empty.
- **Hills.** Grade-adjusted pace makes a hilly run comparable with a flat one.
- **Plans that react.** The coach swaps in an easier run when recent training shows you're tired.

## Try it

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

1. Put your own team ID in `project.yml` and run `xcodegen generate`.
2. Open `Pace.xcodeproj` and run it in the Simulator.
3. Tap **Explore with Sample Data**. It creates about 11 months of made-up training around Milan.

## How it works

- `HealthKitSource` reads `HKWorkout`s, GPS routes (`HKWorkoutRoute`) and time series via `HKStatisticsCollectionQuery`. Health de-duplicates overlapping Watch and iPhone samples for you. The app is read-only and never writes to Health.
- Each workout is analyzed once in the background (`Analyzer`), and the results are cached in Application Support. Re-opening the app only analyzes new workouts.
- `Insights` derives cross-activity data: Fitness, records, power bests and matched routes.
- **Widgets** read a small pre-formatted snapshot the app writes to the App Group `group.com.lucar.Pace` (`Shared/WidgetSnapshot.swift`). Debug builds can preview every widget with the `-widgetGallery` launch argument.
- **Sample data**: run on the Simulator with `-demo` (or tap **Explore with Sample Data**) to get about 11 months of realistic training around Milan.

## Project

- iOS 18+, SwiftUI, Swift Charts, MapKit and HealthKit, with no third-party packages.
- `project.yml` is the XcodeGen spec. Run `xcodegen generate` after adding files.
- There are no automated tests yet. That's the next thing I'd add, starting with the analysis code.

<details>
<summary><b>Full feature list</b></summary>

## Everything it does

**Activities**
- Feed of every workout (runs, rides, walks, hikes, swims, strength, HIIT, yoga…) with map snapshots, Relative Effort and PR badges
- **Merge workouts**: accidentally ended instead of pausing? Merge the pieces into one activity. Distance, time, pace and averages are recalculated; routes, charts, splits and best efforts are joined; each piece shows as a lap. Apple Health isn't modified, and you can unmerge anytime.
- Search by title or notes, filter by sport, edit titles, notes, perceived exertion (RPE), gear and tags (Race, Long Run, Workout…)
- This-week summary with a daily chart and goal ring

**Activity analysis**
- Interactive route map coloured by pace, heart rate or elevation, with distance markers
- Distance, moving and elapsed time, pace or speed, **grade-adjusted pace (GAP)**, best pace, elevation, heart rate, cadence, power, calories and weather
- **On-device insights**: PRs, negative splits, pacing consistency, aerobic decoupling, comparison with similar recent workouts, intensity mix, hills and heat
- **Relative Effort** (TRIMP), with time in each of 5 **heart-rate zones**
- **Pace zones** from your VDOT threshold pace
- **Splits** per km or mile with pace bars, elevation and HR, and a GAP toggle
- **Laps** and segments recorded on the watch
- **Treadmill runs** get the full Run Analysis too. Distance comes from Apple Watch's running-speed or distance samples and is scaled to the official total
- **Analysis charts** with scrubbing: pace, heart rate, elevation, cadence, power, stride length, vertical oscillation and ground contact time
- **Best efforts** found anywhere in the activity (400m → marathon; 5 km → 100 mi for rides), ranked against your all-time list
- **Power curve** compared with your all-time best
- **Segments**: create one from any section of a route; Pace finds every past and future pass and keeps a leaderboard
- **Matched activities**: every time you ran the same route, with a trend chart
- **GPX export** of your own data (route, elevation, time, HR). There's no social sharing or posting; Pace is just for you

**Full Run Analysis** (every run, from the activity page)
- **Charts**: pace, heart rate, elevation, grade, cadence, power, stride length, vertical oscillation and ground contact time, all scrubbed together, with a live position marker on the map
- **Splits**: split-pace chart with GAP; a detailed split table (time, pace, GAP, avg/max HR, climb and descent, cadence, stride, power); auto-detected **intervals** with rep consistency; **climbs** with grade and VAM; watch laps
- **Form**: running dynamics scored against benchmark bands (cadence, ground contact, vertical oscillation, vertical ratio); stride and power (normalized power, W/kg, running effectiveness); form changes from the first to the last third; cadence vs. pace
- **Efficiency**: efficiency factor, aerobic decoupling and its trend, pace vs. HR drift scatter, pace and HR distributions, estimated training effect and load focus, the run's VDOT and race equivalents, comparison with your similar runs from the last 90 days

**Training**
- Training status (Fresh, Maintaining, Productive, Overreaching)
- **Weekly Relative Effort** compared with your 3-week range
- **Fitness & Freshness** (42-day fitness, 7-day fatigue, form)
- Weekly volume by distance, time, elevation or count, per sport, over 12, 26 or 52 weeks
- Year-to-date cumulative distance against last year
- **Training log** calendar, streaks, and weekly/monthly/yearly **goals**

**Maps**
- **Personal heatmap** of every GPS activity, filterable by sport and year
- Segment list and per-segment leaderboards

**Records**
- **Race predictor** and **VDOT**, with predicted times from 1 mile to the marathon and Daniels training paces
- Running and cycling best efforts with history charts and top-15 lists
- Races list (activities you tag as a race)
- Cycling power curve (all-time vs. 90 days) and estimated FTP
- All-time bests: longest run and ride, biggest climb, highest effort…
- **Health trends**: Cardio Fitness (VO₂max), resting HR, HRV and weight

**Coach: Today's Run and Training Plans**
- **Today's Run** on the Activities tab. The coach reads your data (days since your last run, recent volume, fatigue/form, last hard session and last long run, VDOT) and picks a workout with distance, pace targets, HR zones and step-by-step structure, plus "Why this workout". Shorter, longer and "choose a different workout" options are available.
- **Training Plans** for 5K, 10K, Half and Marathon (Training tab):
  - Assesses your current fitness: weekly average, longest run, last run, prediction, PR, and readiness status (fresh, fatigued, returning…).
  - Recommends a plan length. You choose the weeks, runs per week (3–6), long-run day and start date.
  - Goals: Just Finish, Race My Fitness, Beat My PR, or a Custom Time, with a feasibility check (Realistic / Challenging / Ambitious).
  - Periodized base → build → peak → taper → race week, with recovery weeks, progressive volume and paces that improve toward your goal VDOT.
  - Tracks your runs against the plan automatically: done/missed, weekly volume and adherence. Today's Run follows the plan and suggests swapping for an easy run when you're fatigued.

**Cycling**
- Ride power analysis: normalized power, intensity factor, TSS, variability index, work (kJ), W/kg, and time in Coggan power zones
- Ride climbs with gain, grade, VAM and power (W/kg)
- FTP: automatic (95% of best 20-minute power) or custom, in Settings

**Widgets, Siri and notifications**
- Home screen widgets: **This Week** (distance, time, daily bars, goal), **Last Workout** (route, pace, effort) and **Training Status** (fitness, fatigue, form)
- Lock screen widgets: weekly goal gauge, a weekly summary line, last workout and training status
- Control Center button that opens Pace
- **Siri / Shortcuts**: "How's my training week in Pace", "How was my last workout in Pace", "What's my training status in Pace"
- **Background sync**: when your Watch saves a workout, Pace wakes up, analyzes it, updates the widgets and (optionally) notifies you about new PRs
- Tapping a widget or notification opens the matching workout

**You**
- All-time and year-by-sport totals
- **Year in Sport**: a grid of every day of the year, hours per month, favourite days, time of day and sport mix
- **Gear** tracking (shoes and bikes) with automatic mileage and replacement warnings
- Settings: units, max and resting HR (automatic or custom), zone method, re-analysis, data source

</details>

## How I built this

I decided what the app should do and how it should look, and tested it on my own iPhone and Apple Watch. I used AI coding assistants to write much of the code.

## Privacy

Pace never writes to Apple Health and has no analytics or tracking. What you create in the app is backed up to your own iCloud, and you can turn that off. See [PRIVACY.md](PRIVACY.md).

## Licence

[MIT](LICENSE)
