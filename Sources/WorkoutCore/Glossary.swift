import Foundation

package struct GlossaryEntry: Identifiable, Sendable {
    package let id: String
    package let term: String
    package let short: String
    package let detail: String
}

package enum Glossary {
    package static let entries: [GlossaryEntry] = [
        .init(id: "cycle", term: "Cycle", short: "The repeating list of workout and rest steps in your program.", detail: "The repeating list of workout and rest steps in your program. You move to the next step each time you complete one."),
        .init(id: "step", term: "Step", short: "One position in the cycle, such as \"Push A\" or \"Rest\"..", detail: "One position in the cycle, such as \"Push A\" or \"Rest\"."),
        .init(id: "ring", term: "Cycle ring", short: "The circle on Today showing where you are in the cycle..", detail: "The circle on Today showing where you are in the cycle."),
        .init(id: "program", term: "Program", short: "A saved plan: its steps, exercises, sets, rep ranges and settings.", detail: "A saved plan: its steps, exercises, sets, rep ranges and settings. The built-in one is Strength and Size."),
        .init(id: "session", term: "Session", short: "One workout you start and finish..", detail: "One workout you start and finish."),
        .init(id: "workingset", term: "Working set", short: "A hard set that counts toward your training.", detail: "A hard set that counts toward your training. It is not a warm-up. Working sets drive the progress and volume numbers."),
        .init(id: "warmup", term: "Warm-up set", short: "A lighter set done to prepare for heavy work.", detail: "A lighter set done to prepare for heavy work. It is not counted in volume or records."),
        .init(id: "rep", term: "Rep", short: "One complete movement of a lift..", detail: "One complete movement of a lift."),
        .init(id: "reprange", term: "Rep range", short: "The minimum and maximum reps to aim for, for example 8–12.", detail: "The minimum and maximum reps to aim for, for example 8–12. When you reach the top of the range on every set with good form, the app suggests more weight."),
        .init(id: "rir", term: "Reps in reserve (RIR)", short: "How many more reps you could have done with good form when you stopped the set.", detail: "RIR usually describes how many more reps you could perform with good form. This app estimates a target gap from recommended reps minus completed reps, floored at zero and capped at 3+. Reaching the target does not establish muscular failure."),
        .init(id: "failure", term: "Failure", short: "Reaching the point where you cannot complete another rep with good form..", detail: "Reaching the point where you cannot complete another rep with good form."),
        .init(id: "goodform", term: "Good form", short: "You controlled the movement through the full range without cheating.", detail: "You controlled the movement through the full range without cheating. Only good-form sets count toward personal records and qualify for progression increases."),
        .init(id: "compound", term: "Compound lift", short: "An exercise that works several joints and muscles at once, such as a squat or bench press.", detail: "An exercise that works several joints and muscles at once, such as a squat or bench press. It uses a longer default rest."),
        .init(id: "isolation", term: "Isolation lift", short: "An exercise that mainly works one muscle, such as a curl or a lateral raise..", detail: "An exercise that mainly works one muscle, such as a curl or a lateral raise."),
        .init(id: "perleg", term: "Per-leg (unilateral)", short: "A lift done one side at a time.", detail: "A lift done one side at a time. Reps are counted per leg and both legs count toward volume."),
        .init(id: "rest", term: "Rest timer", short: "The countdown between sets.", detail: "The countdown between sets. Defaults are 2:30 for compound lifts, 1:15 for isolation lifts and 1:00 after warm-ups."),
        .init(id: "progression", term: "Progression", short: "Gradually doing more over time: more reps at the same weight, or a small weight increase..", detail: "Gradually doing more over time: more reps at the same weight, or a small weight increase."),
        .init(id: "overload", term: "Progressive overload", short: "The idea that muscles grow when you gradually ask more of them..", detail: "The idea that muscles grow when you gradually ask more of them."),
        .init(id: "volume", term: "Volume", short: "Total weight lifted: weight × reps for working sets.", detail: "Total weight lifted: weight × reps for working sets. The Insights chart shows it per workout and per week."),
        .init(id: "sets", term: "Hard sets per week", short: "The number of working sets you do for a muscle in a week.", detail: "The number of working sets you do for a muscle in a week. About 10–20 is a common target for growth."),
        .init(id: "e1rm", term: "Estimated one-rep max (e1RM)", short: "An estimate of the heaviest single rep you could lift, calculated from a weight and the reps you did.", detail: "An estimate of the heaviest single rep you could lift, calculated from a weight and the reps you did. Used for personal records and the lift progress chart. This app calculates it as weight for one rep, otherwise weight × (1 + reps / 30)."),
        .init(id: "pr", term: "Personal record (PR)", short: "Your best estimated one-rep max for a lift.", detail: "Your best estimated one-rep max for a lift. Only weighted, good-form working sets from regular workouts count."),
        .init(id: "coverage", term: "Muscle coverage", short: "A comparison of the sets planned for each muscle with what you logged.", detail: "A comparison of the sets planned for each muscle with what you logged. Muscles trained in fewer than two sessions in the cycle are highlighted."),
        .init(id: "deload", term: "Deload", short: "A lighter week to recover.", detail: "A lighter week to recover. New sessions use about half the usual sets (rounded up) and the app suggests about 80% of your previous working weight."),
        .init(id: "recovery", term: "Recovery day", short: "A scheduled rest step in the cycle..", detail: "A scheduled rest step in the cycle."),
        .init(id: "closure", term: "Gym closure day", short: "A weekday your gym is closed (Saturday in the built-in program).", detail: "A weekday your gym is closed (Saturday in the built-in program). Closed days are skipped in the cycle and projection."),
        .init(id: "extrarest", term: "Extra rest day", short: "A day you take off that pauses the cycle.", detail: "A day you take off that pauses the cycle. You can undo it the same day."),
        .init(id: "override", term: "Planned change", short: "A workout you picked for a specific day instead of the program order..", detail: "A workout you picked for a specific day instead of the program order."),
        .init(id: "extra", term: "Extra exercise", short: "An exercise you added to a workout that is not in the program.", detail: "An exercise you added to a workout that is not in the program. It is logged and counted but does not change the planned-set target."),
        .init(id: "swap", term: "Swap", short: "Replacing an exercise with another, for this workout only or for future workouts..", detail: "Replacing an exercise with another, for this workout only or for future workouts."),
        .init(id: "energy", term: "Energy and soreness", short: "Optional 1–5 ratings you can give when finishing a workout..", detail: "Optional 1–5 ratings you can give when finishing a workout."),
        .init(id: "kcal", term: "Calories (kcal)", short: "Units of food energy.", detail: "Units of food energy. You can log calories directly or enter protein, carbs and fat."),
        .init(id: "macros", term: "Macros", short: "Protein, carbohydrates and fat.", detail: "Protein, carbohydrates and fat. The app calculates calories as 4 × protein + 4 × carbs + 9 × fat."),
        .init(id: "coach", term: "Coach", short: "The AI chat that reads your app data and can suggest program changes you can apply..", detail: "The AI chat that reads your app data and can suggest program changes you can apply."),
        .init(id: "apply", term: "Apply", short: "Saving a Coach suggestion into your program.", detail: "Saving a Coach suggestion into your program. It affects future workouts only and can be undone once.")
    ].sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }

    package static func entry(_ id: String) -> GlossaryEntry? { entries.first { $0.id == id } }
}
