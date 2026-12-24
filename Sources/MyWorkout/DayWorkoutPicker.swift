#if os(iOS)
import SwiftUI
import WorkoutCore

struct DayWorkoutPicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let date: Date
    var suggestedStep: UUID?
    @State private var failure: String?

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
        NavigationStack {
            Page {
                Text(date.formatted(date: .complete, time: .omitted)).foregroundStyle(Palette.muted)
                if log.canChangeWorkout(on: date) {
                    Text("Choose a workout to update the schedule for this date.").font(.subheadline)
                } else if log.active != nil && Calendar.current.isDate(date, inSameDayAs: .now) {
                    Text("Finish or discard the active workout before changing today’s workout. Future days can still be changed.").font(.subheadline)
                } else if let reason = log.scheduleChangeIssue(on: date) {
                    Text(reason).font(.subheadline)
                } else {
                    Text("The program schedule can’t be changed for this date.").font(.subheadline)
                }
                if let failure { WorkoutIssue(message: failure) }
                LazyVStack(spacing: 10) {
                    ForEach(Array(log.program.steps.enumerated()), id: \.element.id) { index, session in
                        Button {
                            apply(index)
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
                            .frame(minHeight: 44)
                            .background(selected == index ? Palette.peach : Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
                            .overlay {
                                if suggestedStep == session.id {
                                    RoundedRectangle(cornerRadius: Palette.panelRadius).strokeBorder(Palette.accent, lineWidth: 2)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == index ? .isSelected : [])
                        .disabled(!log.canChangeWorkout(on: date))
                    }
                }
                if log.override(on: date) != nil {
                    Button("Back to Program Order") { apply(nil) }
                    .buttonStyle(OutlineAction())
                    .disabled(!log.canChangeWorkout(on: date))
                }
            }
            .navigationTitle("Change workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func apply(_ index: Int?) {
        var log = store.log
        guard log.setOverride(on: date, step: index) else {
            failure = store.log.scheduleChangeIssue(on: date) ?? "This date is no longer available for a schedule change."
            return
        }
        if store.commit(log, reportFailure: false) {
            WorkoutAccessibility.announce("Workout schedule saved")
            dismiss()
        } else {
            failure = "The schedule couldn’t be saved. Try again."
        }
    }

}
#endif
