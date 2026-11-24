#if os(iOS)
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import WorkoutSystem

struct WidgetWorkoutIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [WorkoutIntentsPackage.self] }
}

private struct WorkoutWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WorkoutSnapshot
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
        WorkoutWidgetEntry(date: .now, snapshot: WidgetBridge.snapshot() ?? .empty)
    }
}

private struct NextWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyWorkout.Next", provider: WorkoutTimeline()) { entry in
            WorkoutWidgetView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Next workout")
        .description("See your next session, cycle progress, and training streak.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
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
                        Text(snapshot.headline).font(.headline).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    ZStack {
                        Circle().strokeBorder(.secondary.opacity(0.25), lineWidth: 3)
                        Circle().trim(from: 0, to: CGFloat(snapshot.step) / CGFloat(max(1, snapshot.totalSteps)))
                            .stroke(.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text("\(snapshot.step)/\(snapshot.totalSteps)").font(.caption2.bold().monospacedDigit())
                    }
                    .frame(width: 39, height: 39)
                    .accessibilityLabel("Step \(snapshot.step) of \(snapshot.totalSteps)")
                }
                if let date = snapshot.lastSession {
                    Text("Last: \(date.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 1)
                if let reps = snapshot.reps, snapshot.sessionID != nil {
                    let load = snapshot.weight.map { " × \($0.formatted()) kg" } ?? ""
                    Button("Log \(reps) reps" + load, intent: QuickSetIntent(snapshot: snapshot))
                        .font(.caption2.bold())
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
                        Text(context.state.exercise).font(.headline).lineLimit(2)
                        Text(context.state.displaySet).font(.caption)
                    }
                    Spacer(minLength: 8)
                    countdown(context.state)
                }
            }
            .padding(14)
            .widgetURL(URL(string: "myworkout://session"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(context.state.displaySet).font(.caption) }
                DynamicIslandExpandedRegion(.trailing) { countdown(context.state) }
                DynamicIslandExpandedRegion(.bottom) { Text(context.state.exercise).font(.headline).lineLimit(1) }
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
                .accessibilityLabel("Rest timer")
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
