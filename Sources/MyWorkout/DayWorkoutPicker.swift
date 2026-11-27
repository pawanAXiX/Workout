#if os(iOS)
import SwiftUI
import WorkoutCore

struct DayWorkoutPicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let date: Date
    var suggestedStep: UUID?

    private func selectedStep(_ log: TrainingLog) -> Int {
        if let changed = log.override(on: date) { return changed.stepIndex }
        let days = log.projection(today: .now)
        if let day = days.first(where: { DayKey.string(from: $0.date) == DayKey.string(from: date) }),
           case let .step(index) = day.kind { return index }
        return log.resolvedStep(on: date)
    }

    var body: some View {
        let log = store.log
        let selected = selectedStep(log)
        Page {
            SheetHeader(title: "Change workout", closeTitle: "Cancel")
            Text(date.formatted(date: .complete, time: .omitted)).foregroundStyle(Palette.muted)
            if log.active != nil {
                Text("You have an unfinished workout. Finish or discard it before changing today's workout.")
                    .font(.subheadline)
            }
            LazyVStack(spacing: 10) {
                ForEach(Array(log.program.steps.enumerated()), id: \.element.id) { index, session in
                    Button {
                        var accepted = false
                        let saved = store.update { accepted = $0.setOverride(on: date, step: index) }
                        if saved && accepted { dismiss() }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Step \(index + 1) · \(session.name)").font(.headline)
                                Spacer(minLength: 4)
                                if selected == index { Text("Selected").font(.caption) }
                                else if suggestedStep == session.id { Text("Suggested").font(.caption.weight(.semibold)).foregroundStyle(Palette.accent) }
                            }
                            Text("\(session.focus) · \(session.setCount) sets")
                                .font(.subheadline).foregroundStyle(Palette.muted)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.surface, in: .rect(cornerRadius: 16))
                        .overlay {
                            if suggestedStep == session.id {
                                RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.accent, lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!log.canChangeWorkout(on: date))
                }
            }
            if log.override(on: date) != nil {
                Button("Back to program order") {
                    if store.update({ $0.setOverride(on: date, step: nil) }) { dismiss() }
                }
                .disabled(!log.canChangeWorkout(on: date))
            }
        }
    }
}
#endif
