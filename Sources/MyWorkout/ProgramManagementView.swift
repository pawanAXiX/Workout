#if os(iOS)
  import SwiftUI
  import WorkoutCore

  struct ProgramManagementView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    private struct Editor: Identifiable {
      let program: Program
      let mode: ProgramEditor.Mode
      var id: UUID { program.id }
    }
    @State private var editing: Editor?
    @State private var deleting: Program?
    @State private var failure: String?
    @State private var importing = false

    var body: some View {
      List {
        Section("Current program") {
          programRow(store.log.program, active: true)
        }
        Section {
          let alternatives = store.log.programs.filter { !$0.record.isDeleted && $0.id != store.log.selectedProgramID }
          if alternatives.isEmpty {
            Text("Create, duplicate, or import a program to switch between training plans.")
              .font(.subheadline).foregroundStyle(Palette.muted)
          }
          ForEach(alternatives) { programRow($0, active: false) }
        } header: {
          Text("Other programs")
        } footer: {
          Text("Switching preserves each program’s unfinished workout. Deleting an inactive program keeps completed history.")
        }
        Section {
          Button(
            store.log.isDeloading(on: .now) ? "Deload in progress" : "Start deload week",
            systemImage: "leaf"
          ) {
            change { $0.startDeload(on: .now) }
          }.disabled(store.log.isDeloading(on: .now))
        } header: {
          Text("Active program · " + store.log.program.name)
        } footer: {
          Text("A deload reduces the planned workload for your active program.")
        }
        if let failure { WorkoutIssue(message: failure) }
      }
      .workoutFormSurface()
      .navigationTitle("Manage programs")
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Button("Create program", systemImage: "plus") {
              editing = Editor(program: ProgramEditor.newDraft(), mode: .create)
            }
            Button("Push, pull, legs · 6 workouts", systemImage: "dumbbell") {
              editing = Editor(program: .doubleProgressionPlan(), mode: .create)
            }
            Button("Import program JSON", systemImage: "square.and.arrow.down") { importing = true }
          } label: {
            Label("Add program", systemImage: "plus")
          }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .sheet(item: $editing) { ProgramEditor(program: $0.program, store: store, mode: $0.mode) }
      .sheet(isPresented: $importing) {
        NavigationStack {
          SettingsView(store: store, coachFile: .init(format: .programJSON, importing: true))
        }
      }
      .confirmationDialog(
        "Delete program?",
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
        titleVisibility: .visible
      ) {
        if let program = deleting {
          Button("Delete \(program.name)", role: .destructive) {
            change { try $0.deleteProgram(program.id) }
            deleting = nil
          }
        }
        Button("Cancel", role: .cancel) { deleting = nil }
      } message: {
        if let program = deleting {
          let count = store.log.unfinishedWorkout(for: program.id)?.setCount ?? 0
          Text(
            "Completed history is kept.\(count > 0 ? " Its unfinished workout and \(count) logged sets will be discarded." : " Any unfinished session will be discarded.")"
          )
        }
      }
    }

    private func programRow(_ program: Program, active: Bool) -> some View {
      let draft = store.log.unfinishedWorkout(for: program.id)
      return VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text(program.name).font(WorkoutDesign.font(.headline, bold: true))
          Spacer(minLength: 8)
          programOptions(program, active: active)
        }
        if let draft {
          Text("\(active ? "In Progress" : "Paused") · \(draft.session.name) · \(draft.setCount) logged sets")
            .font(.footnote).foregroundStyle(Palette.muted)
        }
        if program.deletionLocked {
          Label("Deletion Locked", systemImage: "lock").font(.footnote).foregroundStyle(Palette.muted)
        }
        if active {
          Button("Edit Program") { editing = Editor(program: program, mode: .edit) }
            .buttonStyle(OutlineAction())
        } else {
          Button("Switch to Program") {
            change { $0.switchProgram(to: program.id) }
          }
          .buttonStyle(OutlineAction())
        }
      }.padding(.vertical, 4)
    }

    private func programOptions(_ program: Program, active: Bool) -> some View {
      Menu {
        if !active {
          Button("Edit Program") { editing = Editor(program: program, mode: .edit) }
        }
        Button("Duplicate Program") {
          editing = Editor(program: program.copy(named: program.name + " copy"), mode: .duplicate)
        }
        if let data = try? WorkoutFiles.json(program) {
          ShareLink(item: SharedJSON(data: data, filename: program.name + ".json"), preview: SharePreview(program.name)) {
            Label("Share Program JSON", systemImage: "square.and.arrow.up")
          }
        }
        Button(program.deletionLocked ? "Unlock Deletion" : "Lock Deletion") {
          change { try $0.setProgramLock(program.id, locked: !program.deletionLocked) }
        }
        Button("Delete Program", role: .destructive) { deleting = program }
          .disabled(active || program.deletionLocked)
      } label: {
        Label("Options for \(program.name)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
    }

    private func change(_ action: (inout TrainingLog) throws -> Void) {
      do {
        var log = store.log
        try action(&log)
        guard store.commit(log, reportFailure: false) else {
          failure = "This program change couldn’t be saved. Try again."
          return
        }
        failure = nil
        WorkoutAccessibility.announce("Program settings updated")
      } catch { failure = error.localizedDescription }
    }
  }

  struct NutritionDefaultsView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @State private var enabled: Bool
    @State private var mode: NutritionMode
    @State private var calories: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var failure: String?

    init(store: WorkoutStore) {
      self.store = store
      let saved = store.log.settings?.nutritionDefaults
      func field(_ value: Double?) -> String { value?.formatted(.number.grouping(.never)) ?? "" }
      _enabled = State(initialValue: saved?.enabled ?? false)
      _mode = State(initialValue: saved?.mode ?? .calories)
      _calories = State(initialValue: field(saved?.kcal))
      _protein = State(initialValue: field(saved?.proteinG))
      _carbs = State(initialValue: field(saved?.carbsG))
      _fat = State(initialValue: field(saved?.fatG))
    }

    var body: some View {
      Form {
        Section {
          Toggle("Fill missed days automatically", isOn: $enabled)
        } footer: {
          Text(
            "From today onward, completed days with no nutrition entries use these values. The app catches up when opened or brought to the foreground. Today stays available for normal logging."
          )
        }
        Section {
          Picker("Values", selection: $mode) {
            Text("Calories").tag(NutritionMode.calories)
            Text("Calories and macros").tag(NutritionMode.macros)
          }.workoutAdaptivePicker()
          WorkoutTextField(title: mode == .calories ? "Calories" : "Calories (Optional)",
                           text: $calories, unit: "kcal", keyboard: .decimalPad)
          if mode == .macros {
            WorkoutTextField(title: "Protein", text: $protein, unit: "g", keyboard: .decimalPad)
            WorkoutTextField(title: "Carbs", text: $carbs, unit: "g", keyboard: .decimalPad)
            WorkoutTextField(title: "Fat", text: $fat, unit: "g", keyboard: .decimalPad)
          }
        } header: {
          Text("Default daily totals")
        } footer: {
          Text(
            "Default-filled entries are labeled. A real entry replaces the day's fallback, and days with any real entries are left as logged. Editing these settings affects today and future days."
          )
        }
        if let failure { WorkoutIssue(message: failure) }
        Button("Save daily defaults", action: save).buttonStyle(PrimaryButton())
      }
      .workoutFormSurface()
      .navigationTitle("Daily nutrition defaults")
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }

    private func save() {
      func number(_ value: String, maximum: Double) throws -> Double? {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let amount = BodyMetricKind.weight.parse(value, permitted: 0...maximum) else {
          throw FileFormatError.message("Check your daily calories and macro values.")
        }
        return amount
      }
      do {
        var values = NutritionDefaults()
        values.enabled = enabled
        values.mode = mode
        values.kcal = try number(calories, maximum: 10000)
        values.proteinG = try number(protein, maximum: 1000) ?? 0
        values.carbsG = try number(carbs, maximum: 1000) ?? 0
        values.fatG = try number(fat, maximum: 1000) ?? 0
        var log = store.log
        try log.setNutritionDefaults(values)
        if store.commit(log) {
          WorkoutAccessibility.announce("Daily nutrition defaults saved")
          dismiss()
        } else {
          failure = store.error
        }
      } catch { failure = error.localizedDescription }
    }
  }
#endif
