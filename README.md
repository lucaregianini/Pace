![Pace: activities, run analysis and heatmap](Screenshots/hero.png)

# Pace

**An iPhone app that shows runners and cyclists how their training is going.** It reads the workouts your Apple Watch already saves and explains them: how fit you are, how tired you are, and what to do next. There's no account, server or subscription.

<table>
<tr>
<td align="center"><img src="Screenshots/activities.png" width="240" alt="Activities"><br><br><b>Activities</b><br>Every workout in one feed</td>
<td align="center"><img src="Screenshots/workout.png" width="240" alt="Workout detail"><br><br><b>Workout</b><br>Route and key numbers</td>
<td align="center"><img src="Screenshots/analysis.png" width="240" alt="Run analysis"><br><br><b>Run analysis</b><br>Charts that move with the map</td>
</tr>
<tr>
<td align="center"><img src="Screenshots/training.png" width="240" alt="Training"><br><br><b>Training</b><br>Fitness, fatigue and plans</td>
<td align="center"><img src="Screenshots/map.png" width="240" alt="Heatmap"><br><br><b>Heatmap</b><br>Everywhere you have been</td>
<td align="center"><img src="Screenshots/records.png" width="240" alt="Records"><br><br><b>Records</b><br>Best efforts and race predictions</td>
</tr>
</table>

<sub>Everything shown is sample data. No real workouts, routes or health data appear here.</sub>

## Highlights

- **A coach** that suggests today's run, explains why, and builds plans from 5K to marathon
- **Best efforts** found anywhere inside a workout, not just in races
- **Hills made fair**: adjusted pace lets you compare a hilly run with a flat one
- **Widgets and Siri**

See [everything it does](docs/FEATURES.md).

## Hard parts

- **Years of workouts, quickly.** Each one is analysed once and saved, so later launches only look at what's new.
- **Never saving a wrong result.** Health data can't be read while the iPhone is locked, so Pace tries again later instead of saving an empty workout.
- **Plans that react.** If recent training shows you're tired, the coach swaps in an easier run.

## Try it

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

1. Put your own team ID in `project.yml` and run `xcodegen generate`.
2. Open `Pace.xcodeproj` and run it in the Simulator.
3. Tap **Explore with Sample Data**.

Built with SwiftUI, Swift Charts, MapKit and HealthKit, for iOS 18 and later. It has no third-party packages and no automated tests yet.

## Privacy

Pace only reads from Apple Health and has no tracking. What you add yourself, such as notes and plans, is backed up to your own iCloud, and you can turn that off. See the [privacy policy](PRIVACY.md).

## How I built this

I decided what it should do and how it should look, and tested it on my own iPhone and Apple Watch. I used AI coding assistants to write much of the code.

[MIT licence](LICENSE)
