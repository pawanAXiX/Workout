#if os(iOS)
import SwiftUI
import WorkoutCore

extension WorkoutStore {
    func saveTrainingGapChoice(restart: Bool, start: Bool, programID: UUID) throws {
        guard log.program.id == programID else { throw FileFormatError.message("The active program changed.") }
        var draft = log
        try draft.returnToTraining(restart: restart, start: start)
        guard commit(draft) else { throw FileFormatError.message("Couldn’t save your training choice.") }
    }
}

struct TrainingGapSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let programID: UUID
    let suggestedRestart: Bool?
    let start: Bool
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Page {
                Text("It’s been at least two weeks since your last workout in this program.").foregroundStyle(Palette.muted)
                choice(start ? "Resume and start workout" : "Resume where I left off", restart: false)
                choice(start ? "Restart at step 1 and start workout" : "Restart at step 1", restart: true)
                if let failure { WorkoutIssue(message: failure) }
            }
            .navigationTitle("Return to training")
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

    private func choice(_ title: String, restart: Bool) -> some View {
        Button(title) {
            do {
                try store.saveTrainingGapChoice(restart: restart, start: start, programID: programID)
                store.openLogger = start && store.log.active != nil
                dismiss()
            } catch { failure = error.localizedDescription }
        }
        .buttonStyle(PrimaryButton(color: suggestedRestart == restart ? Palette.accent : Palette.lilac,
                                   foreground: suggestedRestart == restart ? Palette.onAccent : Palette.ink))
    }
}
#endif
