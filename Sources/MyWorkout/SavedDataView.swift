#if os(iOS)
import SwiftUI
import WorkoutCore

struct SavedDataView: View {
    let store: WorkoutStore
    @State private var sheet: Destination?
    private enum Destination: String, Identifiable {
        case nutrition, measurements, programs, equipment, providers, chats
        var id: String { rawValue }
    }
    var body: some View {
        List {
            Section("Data Categories") {
                NavigationLink("Exercise Library") { ExerciseLibraryView(store: store) }
                NavigationLink("Tracked Nutrients") { NutrientCatalogView(store: store) }
                Button("Nutrition Entries") { sheet = .nutrition }
                Button("Measurements") { sheet = .measurements }
                Button("Programs and Planned Workouts") { sheet = .programs }
                Button("Equipment Profiles") { sheet = .equipment }
                Button("AI Providers and Reference Notes") { sheet = .providers }
                Button("Coach Chats") { sheet = .chats }
            }
            Section("Completed Workout Logs") {
                if store.log.visibleHistory.isEmpty { Text("No saved workouts.").foregroundStyle(.secondary) }
                ForEach(store.log.visibleHistory.sorted { $0.started > $1.started }) { entry in
                    NavigationLink { HistoricalWorkoutEditor(store: store, entry: entry) } label: {
                        VStack(alignment: .leading) {
                            Text(entry.session.name)
                            Text(entry.started.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.navigationTitle("Manage Saved Data")
        .sheet(item: $sheet) { destination in
            switch destination {
            case .nutrition: NutritionDayView(store: store)
            case .measurements: NavigationStack { Page { SheetHeader(title: "Measurements"); BodyMetricsView(store: store) } }
            case .programs: NavigationStack { ProgramManagementView(store: store) }
            case .equipment: NavigationStack { EquipmentProfilesView(store: store) }
            case .providers: NavigationStack { AIProviderSettings(store: store) }
            case .chats: CoachHistoryScreen(store: store)
            }
        }
    }
}

struct ExerciseLibraryView: View {
    let store: WorkoutStore
    @State private var creating = false
    @State private var search = ""
    var body: some View {
        List {
            ForEach((store.log.exerciseDefinitions ?? []).filter {
                !$0.record.isDeleted && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search))
            }.sorted { $0.name < $1.name }) { exercise in
                NavigationLink { LibraryExerciseEditor(store: store, existing: exercise) } label: {
                    VStack(alignment: .leading) {
                        Text(exercise.name)
                        Text(exercise.muscles.map(\.rawValue).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.searchable(text: $search).navigationTitle("Exercise Library")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add Exercise", systemImage: "plus") { creating = true } } }
        .navigationDestination(isPresented: $creating) { LibraryExerciseEditor(store: store, existing: nil) }
    }
}

private struct LibraryExerciseEditor: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    let existing: ExerciseDefinition?
    @State private var name: String
    @State private var category: ExerciseCategory
    @State private var muscles: [Muscle]
    @State private var failure: String?
    @State private var deleting = false
    init(store: WorkoutStore, existing: ExerciseDefinition?) {
        self.store = store; self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _category = State(initialValue: existing?.category ?? .compound)
        _muscles = State(initialValue: existing?.muscles ?? [])
    }
    var body: some View {
        Form {
            TextField("Name", text: $name)
            Picker("Category", selection: $category) { ForEach(ExerciseCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            Section("Target Muscles") {
                ForEach(Muscle.allCases) { muscle in
                    Toggle(muscle.rawValue, isOn: Binding(get: { muscles.contains(muscle) }, set: { selected in
                        muscles.removeAll { $0 == muscle }; if selected { muscles.append(muscle) }
                    }))
                }
            }
            if existing != nil {
                Text("Library edits update planned exercises. Completed workout snapshots stay as recorded; use Edit Workout Log to correct history.").font(.footnote).foregroundStyle(.secondary)
                Button("Delete from Library", role: .destructive) { deleting = true }
            }
            if let failure { Text(failure).foregroundStyle(.red) }
        }.navigationTitle(existing == nil ? "Add Exercise" : "Edit Exercise")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } } }
        .confirmationDialog("Delete this exercise from the library?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete from Library", role: .destructive) {
                do {
                    guard let existing else { return }
                    var log = store.log; try log.deleteLibraryExercise(existing.id)
                    if store.commit(log) { dismiss() } else { failure = store.error }
                } catch { failure = error.localizedDescription }
            }
        } message: { Text("Existing planned and logged occurrences keep their exercise identity. Remove those occurrences from their workouts separately.") }
    }
    private func save() {
        do {
            var log = store.log
            if let existing {
                guard log.definition(matching: existing.id.uuidString)?.record == existing.record else { throw FileFormatError.message("This exercise changed. Reopen it before editing.") }
                try log.editLibraryExercise(existing.id, name: name, category: category, muscles: muscles)
            } else { try log.createLibraryExercise(name: name, category: category, muscles: muscles) }
            if store.commit(log) { dismiss() } else { failure = store.error }
        } catch { failure = error.localizedDescription }
    }
}
#endif
