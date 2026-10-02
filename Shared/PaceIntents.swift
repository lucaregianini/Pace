import AppIntents
import Foundation

/// Opens the app. Shared by the app (Shortcuts) and the widget extension (Control Center button).
struct OpenPaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Pace"
    static let description = IntentDescription("Opens Pace to your activities.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult { .result() }
}

struct WeekSummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Weekly Training Summary"
    static let description = IntentDescription("Hear how much you've trained this week.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let s = WidgetSnapshot.load() else {
            return .result(dialog: "Open Pace once so it can sync your training.")
        }
        var text = s.weekSummarySentence
        if let g = s.goal { text += " You're at \(Int((g.progress * 100).rounded()))% of your \(g.label.lowercased()) goal." }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct TrainingStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Training Status"
    static let description = IntentDescription("Hear your current training status, fitness and form.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let s = WidgetSnapshot.load() else {
            return .result(dialog: "Open Pace once so it can sync your training.")
        }
        var text = "Your training status is \(s.statusTitle). \(s.statusMessage)"
        if let f = s.fitness, let fa = s.fatigue, let fo = s.form {
            text += " Fitness \(Int(f)), fatigue \(Int(fa)), form \(Int(fo))."
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct LastActivityIntent: AppIntent {
    static let title: LocalizedStringResource = "Last Workout"
    static let description = IntentDescription("Hear a summary of your most recent workout.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let s = WidgetSnapshot.load(), let a = s.last else {
            return .result(dialog: "No workouts found yet.")
        }
        let when = a.date.formatted(.relative(presentation: .named))
        var text = "Your last workout was \(a.title), \(when): \(a.primaryText)"
        if !a.secondaryText.isEmpty { text += " at \(a.secondaryText)" }
        text += " in \(a.timeText)."
        if let e = a.effort { text += " Relative Effort \(Int(e))." }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}
