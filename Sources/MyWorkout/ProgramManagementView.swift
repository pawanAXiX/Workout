#if os(iOS)
  import SwiftUI
  import WorkoutCore

  struct ProgramManagementView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @State private var editing: Program?
    @State private var deleting: Program?
    @State private var failure: String?
    @State private var importing = false

    var body: some View {
      List {
        Section {
          Text(
            "Switch freely between programs. Each unfinished workout resumes with its own logged sets and session changes."
          )
          .font(.subheadline).foregroundStyle(Palette.muted)
        }
        Section {
          ForEach(store.log.programs.filter { !$0.record.isDeleted }) { program in
            let selected = program.id == store.log.selectedProgramID
            let draft = store.log.unfinishedWorkout(for: program.id)
            VStack(alignment: .leading, spacing: 10) {
              Text(program.name).font(.headline).fixedSize(horizontal: false, vertical: true)
              if selected {
                Label("Active program", systemImage: "checkmark.circle.fill").foregroundStyle(
                  Palette.accent)
              }
              if let draft {
                Text(
                  "\(selected ? "In progress" : "Paused") · \(draft.session.name) · \(draft.setCount) logged sets"
                )
                .font(.subheadline).foregroundStyle(Palette.muted)
              }
              if program.deletionLocked {
                Label("Deletion locked", systemImage: "lock.fill").font(.caption)
              }
              if !selected {
                Button(
                  draft == nil ? "Switch to program" : "Resume this program",
                  systemImage: "arrow.left.arrow.right"
                ) {
                  change { $0.switchProgram(to: program.id) }
                }.buttonStyle(OutlineAction())
              }
              Menu {
                Button("Edit program", systemImage: "slider.horizontal.3") { editing = program }
                Button("Duplicate program", systemImage: "plus.square.on.square") {
                  editing = program.copy(named: program.name + " copy")
                }
                if let data = try? WorkoutFiles.json(program) {
                  ShareLink(
                    item: SharedJSON(data: data, filename: program.name + ".json"),
                    preview: SharePreview(program.name)
                  ) {
                    Label("Share program JSON", systemImage: "square.and.arrow.up")
                  }
                }
                Button(
                  program.deletionLocked ? "Unlock deletion" : "Lock deletion",
                  systemImage: program.deletionLocked ? "lock.open" : "lock"
                ) {
                  change { try $0.setProgramLock(program.id, locked: !program.deletionLocked) }
                }
                Button("Delete program", systemImage: "trash", role: .destructive) {
                  deleting = program
                }
                .disabled(selected || program.deletionLocked)
              } label: {
                Label("Program options", systemImage: "ellipsis.circle").frame(minHeight: 44)
              }.accessibilityLabel("Options for \(program.name)")
            }.padding(.vertical, 8)
          }
        } header: {
          Text("Your programs")
        } footer: {
          Text(
            "Active and deletion-locked programs cannot be deleted. Deleting another program retains completed workout history."
          )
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
        if let failure { Text(failure).foregroundStyle(Palette.danger) }
      }
      .workoutFormSurface()
      .navigationTitle("Manage programs")
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Button("Create program", systemImage: "plus") {
              editing = Program.starter(named: "My program")
            }
            Button("Import program JSON", systemImage: "square.and.arrow.down") { importing = true }
          } label: {
            Label("Add program", systemImage: "plus")
          }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .sheet(item: $editing) { ProgramEditor(program: $0, store: store) }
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

    private func change(_ action: (inout TrainingLog) throws -> Void) {
      do {
        var log = store.log
        try action(&log)
        guard store.commit(log) else {
          failure = store.error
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
          TextField(
            mode == .calories ? "Calories (kcal)" : "Calories (optional; otherwise calculated)",
            text: $calories
          ).keyboardType(.decimalPad)
          if mode == .macros {
            TextField("Protein (g)", text: $protein).keyboardType(.decimalPad)
            TextField("Carbs (g)", text: $carbs).keyboardType(.decimalPad)
            TextField("Fat (g)", text: $fat).keyboardType(.decimalPad)
          }
        } header: {
          Text("Default daily totals")
        } footer: {
          Text(
            "Default-filled entries are labeled. A real entry replaces the day's fallback, and days with any real entries are left as logged. Editing these settings affects today and future days."
          )
        }
        if let failure { Text(failure).foregroundStyle(Palette.danger) }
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
