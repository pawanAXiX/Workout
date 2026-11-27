#if os(iOS)
import SwiftUI
import WorkoutCore

struct CoachProgramReview: View {
    let action: CoachAction
    let store: WorkoutStore
    let save: (Program) async throws -> String
    private let draft: Result<Program, any Error>
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var error: String?
    @State private var editedDraft: Program?
    @State private var editing = false

    init(action: CoachAction, store: WorkoutStore, save: @escaping (Program) async throws -> String) {
        self.action = action
        self.store = store
        self.save = save
        draft = Result { try action.makeProgramDraft() }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch editedDraft.map(Result.success) ?? draft {
                case let .success(program):
                    Section {
                        Text(program.name).font(.title2.bold())
                        Text("Deload every \(program.deloadEveryWeeks) weeks")
                        if !program.closedDays.isEmpty {
                            Text("Gym closed on " + program.closedDays.sorted().map {
                                Calendar.current.weekdaySymbols[$0 - 1]
                            }.joined(separator: ", "))
                        }
                        if action.activateProgram == true {
                            Text("Saving also makes this your active program.").foregroundStyle(.secondary)
                        }
                        Button("Edit draft", systemImage: "pencil") { editing = true }
                            .disabled(saving)
                    }
                    ForEach(Array(program.steps.enumerated()), id: \.offset) { index, step in
                        Section("\(index + 1). \(step.name)") {
                            if step.isRest { Label("Rest day", systemImage: "moon.zzz") }
                            if !step.focus.isEmpty { Text(step.focus).foregroundStyle(.secondary) }
                            if let note = step.note, !note.isEmpty { Text(note).foregroundStyle(.secondary) }
                            ForEach(step.exercises) { lift in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(lift.name).font(.headline)
                                    Text("\(lift.target) · \(lift.restSeconds)s rest")
                                    Text("\(lift.repRecommendation) recommended reps")
                                    Text(lift.muscles.map(\.rawValue).joined(separator: ", "))
                                }.font(.subheadline)
                            }
                        }
                    }
                    if let error { Section { Text(error).foregroundStyle(Palette.danger) } }
                    Section {
                        Button(action.activateProgram == true ? "Save and activate" : "Save program") {
                            saving = true
                            Task {
                                defer { saving = false }
                                do { _ = try await save(program); dismiss() }
                                catch { self.error = error.localizedDescription }
                            }
                        }.buttonStyle(PrimaryButton()).disabled(saving)
                    }
                case let .failure(issue):
                    Section {
                        Text(issue.localizedDescription)
                        Text("Tell Coach what to fix and ask it to regenerate the complete plan.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .workoutFormSurface()
            .navigationTitle("Review program")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) } }
            .interactiveDismissDisabled(saving)
            .sheet(isPresented: $editing) {
                if let program = editedDraft ?? (try? draft.get()) {
                    ProgramEditor(program: program, store: store) { revised in
                        guard !revised.steps.flatMap(\.exercises).contains(where: { Exercise.key($0.name) == "newexercise" }) else {
                            throw FileFormatError.message("Name the new exercises before returning to review.")
                        }
                        editedDraft = revised
                        error = nil
                    }
                }
            }
        }
    }
}
#endif
