#if os(iOS)
import SwiftUI
import WorkoutCore

struct FirstRunOnboarding: View {
    let store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State private var preferences = TrainingPreferences()
    @State private var days = 3
    @State private var program: Program?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let program {
                    Section("Your week") {
                        Text("\(days) sessions per week. You can change this plan at any time.")
                        ForEach(program.steps) { step in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(step.name).font(.headline)
                                if !step.isRest {
                                    DisclosureGroup("\(step.exercises.count) exercises") {
                                        ForEach(step.exercises) { lift in
                                            Text("\(lift.name) · \(lift.target)").font(.subheadline)
                                        }
                                    }.frame(minHeight: 44)
                                }
                            }
                        }
                    }
                    Button("Use this plan", systemImage: "checkmark") {
                        var candidate = store.log
                        guard candidate.active == nil else { error = "Finish the active workout first."; return }
                        var settings = candidate.settings ?? ProjectionSettings()
                        settings.trainingPreferences = preferences
                        candidate.settings = settings
                        do {
                            try candidate.saveEquipmentProfile(EquipmentProfile(name: "Starter equipment", equipment: preferences.equipment))
                            candidate.saveProgram(program)
                            candidate.switchProgram(to: program.id)
                            if store.commit(candidate) { dismiss() } else { error = store.error }
                        } catch { self.error = error.localizedDescription }
                    }.buttonStyle(PrimaryButton())
                    Button("Change preferences") { self.program = nil }
                } else {
                    Section("Your training") {
                        Picker("Goal", selection: $preferences.goal) {
                            ForEach(TrainingGoal.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        Picker("Experience", selection: $preferences.experience) {
                            ForEach(TrainingExperience.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        Picker("Days per week", selection: $days) {
                            ForEach(2...4, id: \.self) { Text(String($0)).tag($0) }
                        }
                        Picker("Session length", selection: $preferences.durationMinutes) {
                            ForEach([30, 45, 60, 90], id: \.self) { Text("\($0) min").tag($0) }
                        }
                    }
                    Section("Available equipment") {
                        ForEach(TrainingEquipment.allCases, id: \.self) { equipment in
                            Toggle(equipment.rawValue, isOn: Binding(get: { preferences.equipment.contains(equipment) }, set: { enabled in
                                preferences.equipment.removeAll { $0 == equipment }
                                if enabled { preferences.equipment.append(equipment) }
                            }))
                        }
                    }
                    Button("Preview my plan") {
                        program = StarterProgram.make(preferences: preferences, days: days)
                        error = program == nil ? "Choose equipment that supports the starter exercises, or skip and create a custom program." : nil
                    }.buttonStyle(PrimaryButton()).disabled(!preferences.isValid)
                }
                if let error { WorkoutIssue(message: error) }
            }
            .workoutFormSurface()
            .navigationTitle(program == nil ? "Get started" : "Review your plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Skip") { dismiss() } } }
        }
    }
}
#endif
