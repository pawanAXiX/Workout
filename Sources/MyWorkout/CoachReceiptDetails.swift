#if os(iOS)
import SwiftUI
import WorkoutCore

struct CoachReceiptDetails: View {
    let receipt: CoachChangeReceipt
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(receipt.programName).font(.headline)
            Text("Future workouts only · \(receipt.date.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(Palette.muted)
            if let rationale = receipt.rationale { Text(rationale).font(.subheadline) }
            ForEach(receipt.steps) { step in
                Divider()
                Text(step.name).font(.headline)
                Text("Before").font(.caption.bold()).foregroundStyle(Palette.muted)
                ForEach(Array(step.before.enumerated()), id: \.offset) { _, lift in Text(line(lift)) }
                Text("After").font(.caption.bold()).foregroundStyle(Palette.muted)
                ForEach(Array(step.after.enumerated()), id: \.offset) { _, lift in Text(line(lift)) }
            }
            if receipt.previousDeload != receipt.nextDeload {
                Text("Deload: every \(receipt.previousDeload) → \(receipt.nextDeload) weeks")
            }
        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func line(_ lift: ExerciseSpec) -> String {
        "\(lift.name) · \(lift.sets) × \(lift.repsMin)–\(lift.repsMax) · \(lift.restSeconds ?? 0)s rest"
    }
}
#endif
