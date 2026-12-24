#if os(iOS)
  import SwiftUI
  import UniformTypeIdentifiers
  import WorkoutCore

  struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let store: WorkoutStore
    var coachFile: CoachFileRequest?
    var coachBackup: CoachScreen?
    enum Destination { case general, connections, files }
    var page: Destination = .general
    var showsDone = true

    @State private var showVideos = false
    @State private var measuring = false
    @State private var importMode: ImportMode?
    @State private var showImporter = false
    @State private var startedCoachFile = false
    @State private var fileStatus: String?
    @State private var fileIssue: String?
    @State private var choosingReplacementCSV = false
    @State private var showExporter = false
    @State private var export: ExportDocument?
    @State private var exportType = UTType.json
    @State private var exportName = "My Workout"
    @State private var pendingRestore: TrainingLog?
    @State private var showRestore = false
    @State private var deleteCloud = false
    @State private var csvPreview: CSVImportPreview?
    @State private var csvData: Data?
    @State private var csvImportIssue: String?
    @State private var showCSV = false
    @State private var pendingProgram: Program?
    @State private var showProgramImport = false
    @State private var programImportIssue: String?

    private enum ImportMode { case program, backup, historyCSV }

    var body: some View {
      Form {
        settingsSections
        if let fileIssue { Section { WorkoutIssue(message: fileIssue) } }
        if coachFile == nil, let fileStatus {
          Section { Label(fileStatus, systemImage: "checkmark.circle") }
        }
      }
      .workoutFormSurface()
      .navigationTitle(
        coachFile.map { $0.importing ? "Import from Files" : "Export to Files" } ?? coachBackup?
          .title
          ?? (page == .connections
            ? "Backups and sync" : (page == .files ? "Data & files" : "Settings"))
      )
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if showsDone { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
      }
      .task {
        if let coachFile, !startedCoachFile {
          startedCoachFile = true
          await Task.yield()
          if !Task.isCancelled { runFileRequest(coachFile) }
        }
        if coachBackup == .googleRestore { await store.google.prepareRestore() }
        if coachBackup == .iCloudRestore { await loadICloudBackup() }
      }
      .confirmationDialog(
        "Backup from \(store.google.restoreDate ?? "unknown date"). Replace data on this device?",
        isPresented: Binding(
          get: { store.google.restoreCandidate != nil },
          set: { if !$0 { store.google.restoreCandidate = nil } }),
        titleVisibility: .visible
      ) {
        Button("Replace", role: .destructive) {
          if let backup = store.google.restoreCandidate { store.restore(backup) }
          store.google.restoreCandidate = nil
        }
        Button("Cancel", role: .cancel) { store.google.restoreCandidate = nil }
      }
      .sheet(isPresented: $showVideos) {
        WorkoutVideoGuide(store: store)
          .presentationDragIndicator(.visible)
      }
      .sheet(isPresented: $measuring) { MeasureSheet(store: store) }
      .fileImporter(
        isPresented: $showImporter,
        // Files providers do not always assign JSON/CSV their specific UTType.
        // Selection is permissive; decoding and validation still enforce the format.
        allowedContentTypes: importMode == .historyCSV
          ? [.commaSeparatedText, .plainText, .data] : [.json, .plainText, .data],
        allowsMultipleSelection: false, onCompletion: handleImport,
        onCancellation: { cancelFileAction("Import canceled.") }
      )
      .fileExporter(
        isPresented: $showExporter, document: export, contentTypes: [exportType],
        defaultFilename: exportName, onCompletion: handleExport,
        onCancellation: { cancelFileAction("Export canceled.") }
      )
      .sheet(isPresented: $showCSV, onDismiss: cancelCSVPreview) {
        csvReview
          .presentationDragIndicator(.visible)
          .presentationDetents([.medium, .large])
      }
      .sheet(isPresented: $showProgramImport, onDismiss: cancelProgramImport) {
        programImportReview
          .presentationDragIndicator(.visible)
          .presentationDetents([.medium, .large])
      }
      .confirmationDialog(
        "Replace your local workout data?", isPresented: $showRestore, titleVisibility: .visible
      ) {
        Button("Restore backup", role: .destructive) {
          if let data = pendingRestore {
            if !finishFileAction("Restored the full backup.", updatedLog: data) {
              failFileAction("Couldn’t save the restored backup. Your existing data was not replaced.")
            }
          }
          pendingRestore = nil
        }
        Button("Cancel", role: .cancel) {
          pendingRestore = nil
          cancelFileAction("Restore canceled.")
        }
      } message: {
        Text(
          "Programs, cycle progress, workouts, and body metrics will be replaced by this backup.")
      }
      .confirmationDialog(
        "Remove My Workout data from iCloud?", isPresented: $deleteCloud, titleVisibility: .visible
      ) {
        Button("Delete iCloud backup", role: .destructive) {
          Task { await store.deleteCloudBackup(clearDevice: false) }
        }
        Button("Delete iCloud backup and clear this device", role: .destructive) {
          Task { await store.deleteCloudBackup(clearDevice: true) }
        }
      } message: {
        Text(
          "This can’t be undone. Turn off sync on your other devices first so they don’t upload a new copy."
        )
      }
    }

    private var csvReview: some View {
      NavigationStack {
        Form {
          if let preview = csvPreview {
            Section {
              let summary =
                "\(preview.workouts) workouts, \(preview.sets) sets will be added. \(preview.duplicates) duplicate sets skipped."
              Text(summary)
            }
            if !preview.warnings.isEmpty {
              Section("Warnings") {
                ForEach(preview.warnings, id: \.self) { Text($0).font(.footnote) }
              }
            }
            if !preview.errors.isEmpty {
              Section("Errors") {
                ForEach(preview.errors, id: \.self) { WorkoutIssue(message: $0) }
              }
            }
            if let csvImportIssue { Section { WorkoutIssue(message: csvImportIssue) } }
            Section {
              if preview.errors.isEmpty {
                Button("Import history", action: confirmCSVImport)
                  .buttonStyle(PrimaryButton())
                  .listRowBackground(Color.clear)
              } else {
                Button("Choose another CSV", systemImage: "folder") {
                  choosingReplacementCSV = true
                  showCSV = false
                }
                .buttonStyle(PrimaryButton())
                .listRowBackground(Color.clear)
              }
            }
          }
        }
        .workoutFormSurface()
        .navigationTitle("Import history")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showCSV = false } }
        }
      }
    }

    private var programImportReview: some View {
      NavigationStack {
        Form {
          if let program = pendingProgram {
            Section {
              Text(program.name).font(Palette.title(.title2))
              Text("\(program.steps.count) cycle steps").foregroundStyle(Palette.muted)
              Text("Import to add this program to your library. Activating it saves any unfinished workout with its current program.")
                .foregroundStyle(Palette.muted)
            }
            Section {
              Button("Import Program") { confirmProgramImport(activate: false) }
                .buttonStyle(PrimaryButton())
                .listRowBackground(Color.clear)
              Button("Import and Activate") { confirmProgramImport(activate: true) }
                .buttonStyle(OutlineAction())
                .listRowBackground(Color.clear)
            }
            if let programImportIssue {
              Section { WorkoutIssue(message: programImportIssue) }
            }
          }
        }
        .workoutFormSurface()
        .navigationTitle("Import Program")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showProgramImport = false } }
        }
      }
    }

    private func confirmProgramImport(activate: Bool) {
      guard let program = pendingProgram else { return }
      var draft = store.log
      do {
        try draft.importProgram(program, activate: activate)
      } catch {
        programImportIssue = error.localizedDescription
        return
      }
      let summary = activate ? "Imported and activated \(program.name)." : "Imported \(program.name)."
      if finishFileAction(summary, updatedLog: draft) {
        WorkoutAccessibility.announce(summary)
        pendingProgram = nil
        showProgramImport = false
      } else {
        programImportIssue = "The program couldn’t be imported. Try again."
      }
    }

    private func cancelProgramImport() {
      if pendingProgram != nil { cancelFileAction("Import canceled.") }
      pendingProgram = nil
      programImportIssue = nil
    }

    private func confirmCSVImport() {
      guard let csvData else { return }
      csvImportIssue = nil
      var draft = store.log
      let result = draft.importHistoryCSV(csvData)
      guard result.errors.isEmpty else {
        csvImportIssue = result.errors.joined(separator: "\n")
        return
      }
      if finishFileAction(
        "Imported \(result.workouts) workouts and \(result.sets) sets.", updatedLog: draft)
      {
        csvPreview = nil
        self.csvData = nil
        showCSV = false
      } else {
        csvImportIssue = "Couldn’t save the imported history. Try again."
      }
    }

    private func cancelCSVPreview() {
      csvImportIssue = nil
      if choosingReplacementCSV {
        choosingReplacementCSV = false
        csvPreview = nil
        csvData = nil
        pick(.historyCSV)
        return
      }
      guard let preview = csvPreview else { return }
      if preview.errors.isEmpty {
        cancelFileAction("Import canceled.")
      } else {
        failFileAction(preview.errors.joined(separator: "\n"))
      }
      csvPreview = nil
      csvData = nil
    }

    @ViewBuilder private var settingsSections: some View {
      if let coachFile {
        Section(coachFile.title) {
          Button(
            coachFile.importing ? "Choose file" : "Save file",
            systemImage: coachFile.importing ? "folder" : "square.and.arrow.down"
          ) {
            runFileRequest(coachFile)
          }.buttonStyle(PrimaryButton())
          if let fileStatus { Text(fileStatus).font(.footnote).foregroundStyle(.secondary) }
        }
      } else if coachBackup == .googleBackup || coachBackup == .googleRestore {
        GoogleBackupView(store: store, showCredentials: false)
      } else if coachBackup != nil {
        cloudSection
      } else if page == .connections {
        GoogleBackupView(store: store)
        cloudSection
        systemSection
      } else if page == .files {
        Section { NavigationLink("Manage saved data") { SavedDataView(store: store) } }
        exportSection
      } else {
        Section {
          NavigationLink {
            TrainingPreferencesView(store: store)
          } label: {
            Label("Training preferences", systemImage: "figure.strengthtraining.traditional")
          }
          NavigationLink {
            EquipmentProfilesView(store: store)
          } label: {
            Label("Equipment profiles", systemImage: "dumbbell")
          }
          NavigationLink {
            ExerciseLibraryView(store: store)
          } label: {
            Label("Exercise library", systemImage: "books.vertical")
          }
        } header: {
          Text("Training")
        }
        Section {
          Picker("Progression", selection: Binding(
            get: { store.log.progressionMethod },
            set: { method in store.update { $0.progressionMethod = method } }
          )) {
            Text("Adaptive").tag(ProgressionMethod.adaptive)
            Text("Classic").tag(ProgressionMethod.classic)
          }
          Toggle("Rest timer notifications", isOn: Binding(
            get: { store.log.notificationEnabled },
            set: { enabled in Task { await store.setRestNotifications(enabled) } }))
        } header: {
          Text("During workouts")
        } footer: {
          Text(store.log.progressionMethod == .adaptive
            ? "Build reps first. A heavier weight requires every set at the top of your range with good form and at least one reported rep in reserve. Estimates never qualify. Saved targets take priority."
            : "Increase after one session at the top of your range. Coach suggestions can apply when connected and sharing is enabled.")
        }
        Section("Body & nutrition") {
          Button {
            measuring = true
          } label: {
            Label("Body measurements", systemImage: "ruler")
          }
          NavigationLink {
            Page { BodyMetricsView(store: store) }
              .navigationTitle("Measurement trends")
          } label: {
            Label("Measurement trends", systemImage: "chart.line.uptrend.xyaxis")
          }
          NavigationLink {
            NutritionSettings(store: store)
          } label: {
            Label("Nutrition preferences", systemImage: "fork.knife")
          }
        }
        Section("Coach and guides") {
          NavigationLink {
            AIProviderSettings(store: store)
          } label: {
            Label("Coach and privacy", systemImage: "bubble.left.and.bubble.right")
          }
          Button("Video guide settings", systemImage: "play.rectangle") { showVideos = true }
          if store.videoSync.busy {
            ProgressView(
              value: Double(store.videoSync.completed), total: Double(max(1, store.videoSync.total))
            )
            .accessibilityLabel("Syncing workout video guides")
          }
        }
        Section("Storage and connections") {
          NavigationLink {
            SettingsView(store: store, page: .connections, showsDone: false)
          } label: {
            Label("Backups and sync", systemImage: "icloud")
          }
          NavigationLink {
            SettingsView(store: store, page: .files, showsDone: false)
          } label: {
            Label("Saved data, import and export", systemImage: "folder")
          }
        }
      }
    }

    private var exportSection: some View {
      Group {
        Section {
          Button("Save full backup", systemImage: "arrow.down.to.line") {
            runFileRequest(.init(format: .backupJSON, importing: false))
          }
          Button("Restore full backup", systemImage: "arrow.counterclockwise") { pick(.backup) }
          if let data = try? WorkoutExport.json(store.log) {
            ShareLink(
              item: SharedJSON(data: data, filename: "My Workout Backup.json"),
              preview: SharePreview("My Workout Backup")
            ) {
              Label("Share backup file", systemImage: "square.and.arrow.up")
            }
          }
        } header: {
          Text("Full backup")
        } footer: {
          Text("Full backups include training, measurements, nutrition and provider settings. Keys and chat history stay on this device. Account backups are in Settings → Backups and sync.")
        }
        Section("Import") {
          Button("Import program JSON", systemImage: "square.and.arrow.down") { pick(.program) }
          Button("Import history CSV", systemImage: "square.and.arrow.down") { pick(.historyCSV) }
        }
        Section("Export") {
          Button("Export nutrition as CSV", systemImage: "tablecells") {
            runFileRequest(.init(format: .nutritionCSV, importing: false))
          }
          Button("Export workout history as CSV", systemImage: "tablecells") {
            runFileRequest(.init(format: .historyCSV, importing: false))
          }
          Button("Export workout history as JSON", systemImage: "curlybraces") {
            runFileRequest(.init(format: .historyJSON, importing: false))
          }
          Button("Export workout history as PDF", systemImage: "doc.text") {
            runFileRequest(.init(format: .historyPDF, importing: false))
          }
          NavigationLink {
            FileFormatsView()
          } label: {
            Label("File formats", systemImage: "doc.text.magnifyingglass")
          }
        }
      }
    }

    private var cloudSection: some View {
      Section {
        if CloudBackup.containerID != nil {
          Toggle(
            "Sync with iCloud",
            isOn: Binding(
              get: { store.cloudEnabled },
              set: { enabled in Task { await store.setCloudEnabled(enabled) } }
            )
          )
          .disabled(store.cloudBusy)
          if store.cloudEnabled {
            Button("Sync now") { Task { await store.syncNow() } }
              .disabled(store.cloudBusy)
          }
          Button("Restore from iCloud") { Task { await loadICloudBackup() } }
            .disabled(store.cloudBusy)
          if let status = store.cloudStatus {
            Text(status).font(.subheadline).foregroundStyle(.secondary)
          }
          if store.cloudBusy { ProgressView("Working with iCloud…") }
          Button("Delete iCloud data", role: .destructive) { deleteCloud = true }
            .disabled(store.cloudBusy)
        } else {
          Text(
            "Available in the natively signed build. Use Settings → Full backup for a full local backup."
          )
          .font(.subheadline).foregroundStyle(.secondary)
        }
      } header: {
        Text("iCloud")
      } footer: {
        Text(
          "Syncs programs, cycle progress, and the workout log. Body measurements stay on your device and are included in full local backups."
        )
      }
    }

    private func loadICloudBackup() async {
      do {
        pendingRestore = try await store.prepareICloudRestore()
        showRestore = true
      } catch { store.error = error.localizedDescription }
    }

    private var systemSection: some View {
      Section("Apple devices") {
        if NativeConfiguration.enabled {
          Toggle(
            "Save completed workouts to Apple Health",
            isOn: Binding(
              get: { store.log.healthEnabled },
              set: { enabled in Task { await store.setHealthEnabled(enabled) } }
            ))
          Text(
            "Add My Workout widgets and controls from iOS. Open My Workout on your paired Apple Watch to log sets."
          )
          .font(.subheadline).foregroundStyle(.secondary)
        } else {
          Text(
            "Widgets, Live Activities, Apple Health, and Apple Watch require a native install with the corresponding Apple capabilities."
          )
          .font(.subheadline).foregroundStyle(.secondary)
        }
      }
    }

    private func pick(_ mode: ImportMode) {
      fileIssue = nil
      fileStatus = nil
      pendingRestore = nil
      pendingProgram = nil
      programImportIssue = nil
      csvPreview = nil
      csvData = nil
      csvImportIssue = nil
      importMode = mode
      showImporter = true
    }

    private func runFileRequest(_ request: CoachFileRequest) {
      fileStatus = nil
      fileIssue = nil
      if request.importing {
        switch request.format {
        case .programJSON: pick(.program)
        case .historyCSV: pick(.historyCSV)
        case .backupJSON: pick(.backup)
        default: failFileAction("This format is export-only.")
        }
        return
      }
      do {
        let file = try WorkoutFileExport.file(
          format: request.format, log: store.log, program: request.program)
        export = ExportDocument(data: file.data)
        exportType = file.type
        exportName = (file.name as NSString).deletingPathExtension
        showExporter = true
      } catch { failFileAction("Couldn’t export your data. \(error.localizedDescription)") }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
      do {
        guard let url = try result.get().first else {
          cancelFileAction("Import canceled.")
          return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try read(WorkoutFiles.readImportFile(url))
      } catch { failFileAction("Couldn’t import this file. \(error.localizedDescription)") }
    }

    private func handleExport(_ result: Result<URL, Error>) {
      switch result {
      case .success:
        _ = finishFileAction("Saved \(coachFile?.format.label ?? "the export") to Files.")
      case .failure(let error):
        failFileAction("Couldn’t export your data. \(error.localizedDescription)")
      }
    }

    private func finishFileAction(_ summary: String, updatedLog: TrainingLog? = nil) -> Bool {
      guard let messageID = coachFile?.messageID, let index = coachFile?.index else {
        let saved = updatedLog.map { store.restore($0) } ?? true
        if saved { fileStatus = summary }
        return saved
      }
      let saved = store.recordCoachOutcome(
        messageID: messageID, index: index,
        summary: summary, updatedLog: updatedLog)
      if saved { fileStatus = summary }
      return saved
    }

    private func cancelFileAction(_ summary: String) {
      guard let messageID = coachFile?.messageID, let index = coachFile?.index else { return }
      fileStatus = summary
      store.recordCoachOutcome(messageID: messageID, index: index, summary: summary, failed: true)
    }

    private func failFileAction(_ summary: String) {
      fileIssue = summary
      if coachFile != nil, let messageID = coachFile?.messageID, let index = coachFile?.index {
        store.recordCoachOutcome(messageID: messageID, index: index, summary: summary, failed: true)
      }
    }

    private func read(_ data: Data) throws {
      switch importMode {
      case .program:
        pendingProgram = try WorkoutFiles.decodeProgram(data)
        programImportIssue = nil
        showProgramImport = true
      case .backup:
        pendingRestore = try WorkoutFiles.decodeBackup(data)
        showRestore = true
      case .historyCSV:
        csvData = data
        csvPreview = WorkoutFiles.previewHistoryCSV(data, into: store.log)
        showCSV = true
      case nil: throw FileFormatError.message("Choose the import format before selecting a file.")
      }
    }

  }
#endif
