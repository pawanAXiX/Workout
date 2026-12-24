#if os(iOS)
  import SwiftUI
  import WorkoutCore

  /// Opens the existing Coach with an editable question. Sending still uses the
  /// same provider consent, privacy controls and store-owned background task.
  struct CoachAssist: View {
    let store: WorkoutStore
    var title = "Ask Coach"
    let prompt: String
    @State private var presented = false
    @State private var overlayToken = UUID()

    var body: some View {
      Button(title, systemImage: "bubble.left.and.bubble.right") {
        store.setCoachOverlay(overlayToken, presented: true)
        presented = true
      }
      .buttonStyle(OutlineAction())
      .accessibilityHint("Opens Coach with an editable question. Review it before sending.")
      .onChange(of: store.coachNavigation?.id) { _, request in
        if request != nil { presented = false }
      }
      .onChange(of: store.openLogger) { _, requested in if requested { presented = false } }
      .sheet(
        isPresented: $presented,
        onDismiss: { store.setCoachOverlay(overlayToken, presented: false) }
      ) {
        CoachView(store: store, close: { presented = false }, initialPrompt: prompt)
      }
    }
  }

  struct PlateCalculatorView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @State private var total: String
    @State private var bar: String
    @State private var plates: [Double]
    @State private var customPlate = ""
    @State private var status: String?

    init(store: WorkoutStore, targetKg: Double? = nil) {
      self.store = store
      let saved = store.log.settings?.platePreferences ?? PlatePreferences()
      _total = State(initialValue: targetKg?.formatted(.number.grouping(.never)) ?? "")
      _bar = State(initialValue: saved.barKg.formatted(.number.grouping(.never)))
      _plates = State(initialValue: saved.platesKg)
    }
    private var preferences: PlatePreferences? {
      guard let kg = BodyMetricKind.weight.parse(bar, permitted: 0...100) else { return nil }
      var result = PlatePreferences()
      result.barKg = kg
      result.platesKg = plates.sorted(by: >)
      return result.isValid ? result : nil
    }
    private var newPlateSize: Double? {
      guard let value = BodyMetricKind.weight.parse(customPlate, permitted: 0.05...100),
        abs(value * 100 - (value * 100).rounded()) < 0.00001,
        !plates.contains(value), plates.count < 20
      else { return nil }
      return value
    }
    private var result: PlateLoad? {
      guard let values = preferences,
        let target = BodyMetricKind.weight.parse(total, permitted: 0...1000)
      else { return nil }
      return try? PlateCalculator.calculate(totalKg: target, preferences: values)
    }
    private var sizes: [Double] {
      Array(Set([25, 20, 15, 10, 5, 2.5, 1.25, 1, 0.5, 0.25] + plates)).sorted(by: >)
    }

    private var coachQuestion: String {
      guard let result, let preferences else {
        return
          "Help me choose valid barbell loading inputs. Ask for my bar weight, available plate sizes and intended total weight."
      }
      let sizes = preferences.platesKg.map { $0.formatted() }.joined(separator: ", ")
      return
        "Explain this barbell loading plan. The total requested is \(result.requestedKg.formatted()) kg including a \(preferences.barKg.formatted()) kg bar. Available plate sizes are \(sizes) kg. Call getPlatePlan with these inputs. Explain any shortfall and ask before saving preferences."
    }

    var body: some View {
      NavigationStack {
        Form {
          Section("Barbell load") {
            WorkoutTextField(title: "Total Weight Including Bar", text: $total, unit: "kg", keyboard: .decimalPad)
              .accessibilityLabel("Target weight including the bar, in kilograms")
            WorkoutTextField(title: "Bar Weight", text: $bar, unit: "kg", keyboard: .decimalPad)
              .accessibilityLabel("Bar weight in kilograms")
          }
          Section {
            if let result {
              LabeledContent(
                result.isExact ? "Total load" : "Closest lower load",
                value: "\(result.loadedKg.formatted()) kg")
              Text("Load these plates on each side").font(.headline)
              if result.perSide.isEmpty { Text("Bar only") }
              ForEach(Array(Set(result.perSide)).sorted(by: >), id: \.self) { size in
                let count = result.perSide.filter { $0 == size }.count
                LabeledContent("\(size.formatted()) kg", value: "\(count) per side")
                  .accessibilityElement(children: .combine)
              }
              if !result.isExact {
                Text(
                  "\(result.differenceKg.formatted()) kg below your target with these plate sizes."
                )
                .foregroundStyle(Palette.muted)
              }
            } else {
              Text("Enter a total at least as heavy as your bar and select your plate sizes.")
                .foregroundStyle(Palette.muted)
            }
          } header: {
            Text("Plate plan")
          } footer: {
            Text(
              "Uses matching plates on both sides and assumes enough pairs of each size. It never rounds above your target."
            )
          }
          Section("Available plate sizes") {
            ForEach(sizes, id: \.self) { size in
              Toggle(
                "\(size.formatted()) kg",
                isOn: Binding(
                  get: { plates.contains(size) },
                  set: { enabled in
                    if enabled { plates.append(size) } else { plates.removeAll { $0 == size } }
                  }))
            }
            HStack {
              WorkoutTextField(title: "Other Plate Size", text: $customPlate, unit: "kg", keyboard: .decimalPad)
              Button("Add") {
                if let size = newPlateSize {
                  plates.append(size)
                  customPlate = ""
                }
              }.frame(minWidth: 44, minHeight: 44).disabled(newPlateSize == nil)
            }
            Text("Use unique plate sizes with up to two decimal places. Select at least one size.")
              .font(.caption).foregroundStyle(Palette.muted)
            Button("Save bar and plate preferences") {
              guard let preferences else { return }
              var log = store.log
              var settings = log.settings ?? ProjectionSettings()
              settings.platePreferences = preferences
              log.settings = settings
              if store.commit(log) {
                status = "Preferences saved."
                WorkoutAccessibility.announce("Plate preferences saved")
              } else {
                status = store.error
              }
            }.disabled(preferences == nil)
            if let status { Text(status).font(.footnote) }
          }
          CoachAssist(
            store: store, title: "Ask about loading",
            prompt: coachQuestion
          )
        }
        .workoutFormSurface()
        .navigationTitle("Plate calculator")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
      }
    }
  }

  struct TrainingPreferencesView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    @State private var values: TrainingPreferences
    @State private var failure: String?

    init(store: WorkoutStore) {
      self.store = store
      _values = State(
        initialValue: store.log.settings?.trainingPreferences ?? TrainingPreferences())
    }
    var body: some View {
      Form {
        Section("Training direction") {
          Picker("Goal", selection: $values.goal) {
            ForEach(TrainingGoal.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }
          Picker("Experience", selection: $values.experience) {
            ForEach(TrainingExperience.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }
          Stepper(
            "Session length: \(values.durationMinutes) minutes", value: $values.durationMinutes,
            in: 15...180, step: 5)
        }
        Section("Available equipment") {
          ForEach(TrainingEquipment.allCases, id: \.self) { item in
            Toggle(
              item.rawValue,
              isOn: Binding(
                get: { values.equipment.contains(item) },
                set: { selected in
                  if selected {
                    values.equipment.append(item)
                  } else {
                    values.equipment.removeAll { $0 == item }
                  }
                }))
          }
        }
        Section {
          if values.equipment.isEmpty {
            Text("Select at least one equipment category.").foregroundStyle(Palette.danger)
          }
          Text(
            "Coach uses these preferences when Program sharing is enabled. Saving them keeps your existing workout program."
          )
          .font(.footnote).foregroundStyle(Palette.muted)
          Button("Save preferences") {
            var log = store.log
            var settings = log.settings ?? ProjectionSettings()
            settings.trainingPreferences = values
            log.settings = settings
            if store.commit(log) {
              WorkoutAccessibility.announce("Training preferences saved")
              dismiss()
            } else {
              failure = store.error
            }
          }.disabled(!values.isValid)
          if let failure { WorkoutIssue(message: failure) }
        }
        CoachAssist(
          store: store, title: "Review saved training preferences",
          prompt:
            "Review my saved training preferences, equipment and rotating program. Suggest practical changes for my goal and session length. Explain your reasoning and ask before changing my plan."
        )
      }
      .workoutFormSurface()
      .navigationTitle("Training preferences")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
  }

  struct WorkoutNotesEditor: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let limit: Int
    let save: (String) throws -> Void
    @State private var text: String
    @State private var failure: String?
    init(title: String, text: String?, limit: Int = 2000, save: @escaping (String) throws -> Void) {
      self.title = title
      self.limit = limit
      self.save = save
      _text = State(initialValue: text ?? "")
    }
    var body: some View {
      NavigationStack {
        Form {
          Section {
            WorkoutTextField(title: title, text: $text, multiline: true, issue: text.count > limit ? "Keep notes within \(limit) characters." : nil)
          } footer: {
            Text("\(text.count) of \(limit) characters. Leave empty to clear.")
          }
          if let failure { WorkoutIssue(message: failure) }
        }
        .workoutFormSurface()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              do {
                try save(text)
                WorkoutAccessibility.announce("Notes saved")
                dismiss()
              } catch { failure = error.localizedDescription }
            }.disabled(text.count > limit)
          }
        }
      }
    }
  }

  struct HistoryNotesButton: View {
    let store: WorkoutStore
    let entry: WorkoutEntry
    @State private var editing = false
    var body: some View {
      Button("Edit workout notes", systemImage: "note.text") { editing = true }.buttonStyle(
        OutlineAction()
      )
      .sheet(isPresented: $editing) {
        WorkoutNotesEditor(title: "Workout notes", text: entry.note, limit: 4000) { note in
          let updated = try CoachAction.workoutNote(note, entryID: entry.id).applying(to: store.log)
            .0
          guard store.commit(updated) else {
            throw FileFormatError.message(store.error ?? "Couldn’t save workout notes.")
          }
        }
      }
    }
  }

  struct WorkoutRecapView: View {
    let entry: WorkoutEntry
    let log: TrainingLog
    var body: some View {
      let recap = WorkoutRecap(entry: entry, log: log)
      VStack(alignment: .leading, spacing: 10) {
        Text("Session summary").font(Palette.title(.title2)).accessibilityAddTraits(.isHeader)
        LabeledContent("Working sets", value: String(recap.sets))
        LabeledContent(
          "Volume",
          value: "\(recap.volumeKg.formatted(.number.precision(.fractionLength(0...1)))) kg")
        LabeledContent("Duration", value: "\(recap.durationMinutes) minutes")
        if !recap.bestExerciseNames.isEmpty {
          Label("New estimated 1RM bests", systemImage: "trophy.fill").font(.headline)
          ForEach(recap.bestExerciseNames, id: \.self) { Text($0) }
        }
        ShareLink(item: WorkoutRecap.shareText(entry: entry, log: log)) {
          Label("Share workout summary", systemImage: "square.and.arrow.up")
        }.frame(minHeight: 44)
        Text(
          "Volume counts external weight and excludes warm-ups. Bests compare good-form weighted sets with earlier regular sessions."
        )
        .font(.caption).foregroundStyle(Palette.muted)
      }.font(.subheadline)
    }
  }
#endif
