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

    @State private var showVideos = false
    @State private var importMode: ImportMode?
    @State private var showImporter = false
    @State private var startedCoachFile = false
    @State private var fileStatus: String?
    @State private var showExporter = false
    @State private var export: ExportDocument?
    @State private var exportType = UTType.json
    @State private var exportName = "My Workout"
    @State private var pendingRestore: TrainingLog?
    @State private var showRestore = false
    @State private var deleteCloud = false
    @State private var csvPreview: CSVImportPreview?
    @State private var csvData: Data?
    @State private var showCSV = false

    private enum ImportMode { case program, backup, historyCSV }

    var body: some View {
      Form {
        settingsSections
      }
      .workoutFormSurface()
      .navigationTitle(
        coachFile.map { $0.importing ? "Import from Files" : "Export to Files" } ?? coachBackup?
          .title
          ?? (page == .connections
            ? "Accounts & sync" : (page == .files ? "Data & files" : "App settings"))
      )
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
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
      .sheet(isPresented: $showVideos) { WorkoutVideoGuide(store: store) }
      .fileImporter(
        isPresented: $showImporter,
        allowedContentTypes: importMode == .historyCSV
          ? [.commaSeparatedText, .plainText] : [.json],
        allowsMultipleSelection: false, onCompletion: handleImport,
        onCancellation: { cancelFileAction("Import canceled.") }
      )
      .fileExporter(
        isPresented: $showExporter, document: export, contentTypes: [exportType],
        defaultFilename: exportName, onCompletion: handleExport,
        onCancellation: { cancelFileAction("Export canceled.") }
      )
      .sheet(isPresented: $showCSV, onDismiss: cancelCSVPreview) { csvReview }
      .confirmationDialog(
        "Replace your local workout data?", isPresented: $showRestore, titleVisibility: .visible
      ) {
        Button("Restore backup", role: .destructive) {
          if let data = pendingRestore {
            _ = finishFileAction("Restored the full backup.", updatedLog: data)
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
      Page {
        SheetHeader(title: "Import history", closeTitle: "Cancel")
        if let preview = csvPreview {
          let summary =
            "\(preview.workouts) workouts, \(preview.sets) sets will be added. \(preview.duplicates) duplicate sets skipped."
          Text(summary)
          ForEach(preview.warnings, id: \.self) { Text($0).font(.caption) }
          ForEach(preview.errors, id: \.self) { Text($0).foregroundStyle(.red).font(.subheadline) }
          if preview.errors.isEmpty {
            Button("Import", action: confirmCSVImport).buttonStyle(PrimaryButton())
          }
        }
      }
    }

    private func confirmCSVImport() {
      guard let csvData else { return }
      var draft = store.log
      let result = draft.importHistoryCSV(csvData)
      guard result.errors.isEmpty else {
        failFileAction(result.errors.joined(separator: "\n"))
        return
      }
      if finishFileAction(
        "Imported \(result.workouts) workouts and \(result.sets) sets.", updatedLog: draft)
      {
        csvPreview = nil
        self.csvData = nil
        showCSV = false
      }
    }

    private func cancelCSVPreview() {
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
        Section { NavigationLink("Manage Saved Data") { SavedDataView(store: store) } }
        exportSection
      } else {
        Section("Coach and guides") {
          NavigationLink {
            AIProviderSettings(store: store)
          } label: {
            Label("AI Coach", systemImage: "bubble.left.and.bubble.right")
          }
          Button("Video guide settings", systemImage: "play.rectangle") { showVideos = true }
          if store.videoSync.busy {
            ProgressView(
              value: Double(store.videoSync.completed), total: Double(max(1, store.videoSync.total))
            )
            .accessibilityLabel("Syncing workout video guides")
          }
        }
        Section("App behavior") {
          Toggle(
            "Rest timer notifications",
            isOn: Binding(
              get: { store.log.notificationEnabled },
              set: { enabled in
                Task { await store.setRestNotifications(enabled) }
              }))
        }
        Section {
          NavigationLink {
            SettingsView(store: store, page: .files)
          } label: {
            Label("Data & files", systemImage: "folder")
          }
        } footer: {
          Text("Edit programs and exercise prescriptions from Program → Manage programs.")
        }
      }
    }

    private var exportSection: some View {
      Section {
        Button("Import program JSON", systemImage: "square.and.arrow.down") { pick(.program) }
        Button("Nutrition CSV", systemImage: "tablecells") {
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
        Button("Save full backup", systemImage: "arrow.down.to.line") {
          runFileRequest(.init(format: .backupJSON, importing: false))
        }
        Button("Restore full backup", systemImage: "arrow.counterclockwise") { pick(.backup) }
        Button("Import history CSV", systemImage: "square.and.arrow.down") { pick(.historyCSV) }
        NavigationLink {
          FileFormatsView()
        } label: {
          Label("File formats", systemImage: "doc.text.magnifyingglass")
        }
        if let data = try? WorkoutExport.json(store.log) {
          ShareLink(
            item: SharedJSON(data: data, filename: "My Workout Backup.json"),
            preview: SharePreview("My Workout Backup")
          ) {
            Label("Share backup file", systemImage: "square.and.arrow.up")
          }
        }
      } header: {
        Text("Backups and exports")
      } footer: {
        Text(
          "Full backups include training, measurements, nutrition and provider settings. Keys and chat history stay on this device. Account backups are in Profile → Accounts & sync."
        )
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
          Button("Delete iCloud data", role: .destructive) { deleteCloud = true }
            .disabled(store.cloudBusy)
        } else {
          Text(
            "Available in the natively signed build. Use Settings → Data & files for a full local backup."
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
      importMode = mode
      showImporter = true
    }

    private func runFileRequest(_ request: CoachFileRequest) {
      fileStatus = nil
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
        let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard length <= 50_000_000 else { throw CocoaError(.fileReadTooLarge) }
        try read(Data(contentsOf: url))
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
        if let updatedLog { return store.restore(updatedLog) }
        return true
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
      if coachFile != nil { cancelFileAction(summary) } else { store.error = summary }
    }

    private func read(_ data: Data) throws {
      let decoder = JSONDecoder()
      switch importMode {
      case .program:
        let program = try decoder.decode(Program.self, from: data)
        guard program.isValid else { throw CocoaError(.fileReadCorruptFile) }
        let copy = program.copy(named: program.name)
        var draft = store.log
        draft.saveProgram(copy)
        draft.switchProgram(to: copy.id)
        _ = finishFileAction("Imported \(copy.name).", updatedLog: draft)
      case .backup:
        let backup = try decoder.decode(TrainingLog.self, from: data)
        guard backup.isValid else { throw CocoaError(.fileReadCorruptFile) }
        pendingRestore = backup
        showRestore = true
      case .historyCSV:
        csvData = data
        csvPreview = WorkoutFiles.previewHistoryCSV(data, into: store.log)
        showCSV = true
      case nil: break
      }
    }

  }
#endif
