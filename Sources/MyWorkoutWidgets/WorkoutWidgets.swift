#if os(iOS)
import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit
import WorkoutSystem

struct WidgetWorkoutIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [WorkoutIntentsPackage.self] }
}

private struct WorkoutWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WorkoutSnapshot?
}

private struct WorkoutTimeline: TimelineProvider {
    func placeholder(in context: Context) -> WorkoutWidgetEntry { render() }
    func getSnapshot(in context: Context, completion: @escaping (WorkoutWidgetEntry) -> Void) { completion(render()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WorkoutWidgetEntry>) -> Void) {
        let now = Date.now
        let future = WidgetBridge.timeline().filter { $0.date > now }.map {
            WorkoutWidgetEntry(date: $0.date, snapshot: $0.snapshot)
        }
        completion(Timeline(entries: [render()] + future, policy: .atEnd))
    }
    private func render() -> WorkoutWidgetEntry {
        WorkoutWidgetEntry(date: .now, snapshot: WidgetBridge.snapshot())
    }
}

private struct NextWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyWorkout.Next", provider: WorkoutTimeline()) { entry in
            Group {
                if let snapshot = entry.snapshot {
                    WorkoutWidgetView(snapshot: snapshot)
                } else {
                    EmptyWorkoutWidget()
                }
            }
            .containerBackground(for: .widget) { WidgetWorkoutDesign.surface }
        }
        .configurationDisplayName("Next workout")
        .description("See your next session, cycle progress, and training streak.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private enum WidgetWorkoutDesign {
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let accent = Color(uiColor: UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            UIColor(red: 50.0 / 255, green: 149.0 / 255, blue: 1, alpha: 1)
        } else {
            UIColor(red: 0, green: 93.0 / 255, blue: 191.0 / 255, alpha: 1)
        }
    })
    static let destination = URL(string: "myworkout://session")!
}

private struct EmptyWorkoutWidget: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .accessoryInline {
                Text("Open My Workout")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Label("My Workout", systemImage: "dumbbell").font(.headline)
                    Text("Open the app to see your next session.").font(.caption)
                }
            }
        }
        .widgetURL(WidgetWorkoutDesign.destination)
    }
}

private struct WorkoutWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WorkoutSnapshot

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(snapshot.headline) · Streak \(snapshot.streak)")
                .widgetURL(URL(string: "myworkout://session"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.sessionID == nil ? "Up next" : "In progress").font(.caption2)
                Text(snapshot.headline).font(.headline).lineLimit(1)
                Text("Streak \(snapshot.streak) workouts").font(.caption2)
            }
            .widgetURL(URL(string: "myworkout://session"))
        default:
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.sessionID == nil ? "Up next" : "In progress")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(snapshot.headline).font(.headline).lineLimit(2).privacySensitive()
                    }
                    Spacer(minLength: 4)
                    ZStack {
                        Circle().strokeBorder(.secondary.opacity(0.25), lineWidth: 3)
                        Circle().trim(from: 0, to: CGFloat(snapshot.step) / CGFloat(max(1, snapshot.totalSteps)))
                            .stroke(WidgetWorkoutDesign.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .widgetAccentable()
                        Text("\(snapshot.step)/\(snapshot.totalSteps)").font(.caption2.bold().monospacedDigit())
                    }
                    .frame(width: 39, height: 39)
                    .accessibilityLabel("Step \(snapshot.step) of \(snapshot.totalSteps)")
                }
                if family == .systemMedium, let date = snapshot.lastSession {
                    Text("Last: \(date.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if snapshot.streak > 0 {
                    Text("\(snapshot.streak) workout streak")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 1)
                if let reps = snapshot.reps, snapshot.sessionID != nil {
                    let load = snapshot.weight.map { " × \($0.formatted()) kg" } ?? ""
                    Button("Log \(reps) reps" + load, intent: QuickSetIntent(snapshot: snapshot))
                        .font(.caption2.bold())
                        .privacySensitive()
                } else if snapshot.canStart || snapshot.sessionID != nil {
                    Button(snapshot.sessionID == nil ? "Start workout" : "Resume", intent: StartWorkoutIntent())
                        .font(.caption2.bold())
                } else {
                    Link("Open My Workout", destination: URL(string: "myworkout://session")!)
                        .font(.caption2.bold())
                }
            }
        }
    }
}

private struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 4) {
                Text(context.attributes.title).font(.caption).foregroundStyle(.secondary)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.exercise).font(.headline).lineLimit(2).privacySensitive()
                        Text(context.state.displaySet)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(WidgetWorkoutDesign.accent)
                    }
                    Spacer(minLength: 8)
                    countdown(context.state)
                }
                Link(destination: URL(string: "myworkout://session")!) {
                    Label("Open live set", systemImage: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                }
            }
            .padding(16)
            .activityBackgroundTint(WidgetWorkoutDesign.surface)
            .widgetURL(URL(string: "myworkout://session"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.displaySet).font(.caption.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.trailing) { countdown(context.state) }
                DynamicIslandExpandedRegion(.bottom) { Text(context.state.exercise).font(.headline).lineLimit(1).privacySensitive() }
            } compactLeading: {
                Image(systemName: "dumbbell")
            } compactTrailing: {
                countdown(context.state).frame(maxWidth: 58)
            } minimal: {
                Image(systemName: "dumbbell")
            }
            .widgetURL(URL(string: "myworkout://session"))
        }
    }

    @ViewBuilder private func countdown(_ state: WorkoutActivityAttributes.ContentState) -> some View {
        if let start = state.restFrom, let end = state.restUntil, start < end {
            Text(timerInterval: start...end, countsDown: true)
                .font(.subheadline.bold().monospacedDigit())
                .multilineTextAlignment(.trailing)
                .accessibilityHint("Rest time remaining")
        } else {
            Image(systemName: "timer").accessibilityHidden(true)
        }
    }
}

@available(iOS 18.0, *)
private struct StartWorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "MyWorkout.Start") {
            ControlWidgetButton(action: StartWorkoutIntent()) {
                Label("Start workout", systemImage: "dumbbell")
            }
        }
        .displayName("Start next workout")
        .description("Start or resume the current workout in My Workout.")
    }
}

@main
struct WorkoutWidgets: WidgetBundle {
    var body: some Widget {
        NextWorkoutWidget()
        WorkoutLiveActivity()
        if #available(iOS 18.0, *) { StartWorkoutControl() }
    }
}
#endif
