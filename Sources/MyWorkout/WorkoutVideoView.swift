#if os(iOS)
import Foundation
import Observation
import SwiftUI
import WorkoutCore

@MainActor
@Observable
final class WorkoutVideoSync {
    var busy = false
    var completed = 0
    var total = 0
    var status: String?
    var current: String?
    var collectingFor: UUID?
    var hasKey = false
    var hasWebKey = false
    private(set) var settingsRetry: WorkoutGuideRetry?
    var settingsRetryExercises: [String] { settingsRetry?.exercises ?? [] }
    var match: WorkoutVideoMatch {
        didSet { WorkoutPreferences.shared.set(match.rawValue, forKey: "workout-video-match") }
    }
    var source: WorkoutVideoSource {
        didSet { WorkoutPreferences.shared.set(source.rawValue, forKey: Self.sourcePreference) }
    }
    @ObservationIgnored private var task: Task<Void, Never>?
    private static let secretName = "youtube.video-search-key"
    private static let webSecret = "brave.video-search-key"

    private static let sourcePreference = "workout-video-source"
    private static let retryPreference = "workout-video-sync-checkpoint"

    init() {
        let keyExists = (try? ProtectedSecrets.shared.get(Self.secretName))?.isEmpty == false
        hasKey = keyExists
        hasWebKey = (try? ProtectedSecrets.shared.get(Self.webSecret))?.isEmpty == false
        match = WorkoutPreferences.shared.string(forKey: "workout-video-match")
            .flatMap(WorkoutVideoMatch.init(rawValue:)) ?? .balanced
        let saved = WorkoutPreferences.shared.string(forKey: Self.sourcePreference)
        source = saved.flatMap(WorkoutVideoSource.init(rawValue:)) ?? (keyExists ? .youtubeSearch : .askAI)
        if let checkpoint = WorkoutPreferences.shared.data(forKey: Self.retryPreference) {
            settingsRetry = try? JSONDecoder().decode(WorkoutGuideRetry.self, from: checkpoint)
        }
    }

    func saveKey(_ input: String, for source: WorkoutVideoSource) throws {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.count <= 128, !key.contains(where: \.isWhitespace) else {
            throw FileFormatError.message("Enter an API key without spaces.")
        }
        try ProtectedSecrets.shared.set(key, for: source == .webSearch ? Self.webSecret : Self.secretName)
        if source == .webSearch { hasWebKey = true }
        else { hasKey = true }
        status = "Search key saved."
    }

    func removeKey(for source: WorkoutVideoSource) throws {
        try ProtectedSecrets.shared.remove(source == .webSearch ? Self.webSecret : Self.secretName)
        if source == .webSearch { hasWebKey = false }
        else { hasKey = false }
        status = "Search key removed. Saved guides are still available."
    }

    func stop() { task?.cancel() }

    func retrySettingsSearch(store: WorkoutStore) {
        guard let settingsRetry, !settingsRetry.exercises.isEmpty else { return }
        start(store: store, scope: settingsRetry.scope, exercises: settingsRetry.exercises)
    }

    private func saveSettingsRetry(_ retry: WorkoutGuideRetry) {
        settingsRetry = retry.exercises.isEmpty ? nil : retry
        if let settingsRetry, let data = try? JSONEncoder().encode(settingsRetry) {
            WorkoutPreferences.shared.set(data, forKey: Self.retryPreference)
        } else if settingsRetry == nil {
            WorkoutPreferences.shared.removeObject(forKey: Self.retryPreference)
        }
    }

    func start(store: WorkoutStore, action: CoachAction, messageID: UUID) {
        let requested = action.exercise.map { CoachVideoResults.match($0, to: store.log.videoExerciseNames) ?? $0 }
        start(store: store, exercise: requested, coachMessageID: messageID, scope: action.videoScope,
              matchOverride: action.videoMatch, workouts: action.workouts ?? [], exercises: action.exercises ?? [])
    }

    func start(store: WorkoutStore, exercise: String? = nil, coachMessageID: UUID? = nil,
               scope: WorkoutVideoScope? = nil, matchOverride: WorkoutVideoMatch? = nil,
               workouts: [String] = [], exercises: [String] = []) {
        let selectedScope = scope ?? (coachMessageID == nil && exercise == nil ? .missing : .all)
        let settingsBatch = coachMessageID == nil && exercise == nil
        func publish(_ value: String, retry: [String]? = nil) {
            if coachMessageID == nil { status = value }
            if let coachMessageID {
                store.saveCoach { workspace in
                    guard var reply = workspace.conversations.lazy.flatMap(\.messages)
                        .first(where: { $0.id == coachMessageID }) else { return }
                    reply.videoSearchStatus = value
                    if let retry {
                        reply.videoSearchRetryExercises = retry
                        reply.videoSearchRetryMatch = matchOverride
                        reply.videoSearchRetryScope = selectedScope
                    }
                    workspace.updateMessage(reply)
                }
            } else if let retry, settingsBatch {
                saveSettingsRetry(WorkoutGuideRetry(scope: selectedScope, exercises: retry))
            }
        }
        guard !busy else {
            if coachMessageID != collectingFor { publish("A guide search is running. Try this search again when it finishes.") }
            return
        }
        let names: [String]
        do {
            let library = store.log.videoExerciseNames
            let selected = exercises + (exercise.map { [$0] } ?? [])
            let known = selected.compactMap { CoachVideoResults.match($0, to: library) }
            let unknown = selected.filter { CoachVideoResults.match($0, to: library) == nil }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.count <= 120 && !$0.contains("://") }
            let saved: [String]
            if workouts.isEmpty && !selected.isEmpty {
                var seen = Set<String>()
                saved = known.filter {
                    seen.insert(Exercise.key($0)).inserted && (selectedScope == .all || store.log.video(for: $0) == nil)
                }
            } else {
                saved = try selectedScope.exercises(in: store.log, workouts: workouts, lifts: known)
            }
            // Individual searches can find a video even before a new lift is added to a program.
            names = coachMessageID != nil && selectedScope == .all ? saved + unknown : saved
        } catch {
            publish(error.localizedDescription)
            return
        }
        let initialRetry = WorkoutGuideRetry(scope: selectedScope, exercises: names)
        guard !initialRetry.exercises.isEmpty else {
            publish(selectedScope == .missing ? "No missing guides in this selection." : "No exercises matched this search.", retry: [])
            return
        }
        let key = try? ProtectedSecrets.shared.get(Self.secretName)
        let webKey = try? ProtectedSecrets.shared.get(Self.webSecret)
        let provider = store.log.activeProvider
        let ai = provider.flatMap { item in
            store.coachWorkspace.consentedProviders.contains(item.id)
                ? store.coachClient(item, reportMissingKey: false) : nil
        }
        busy = true
        collectingFor = coachMessageID
        completed = 0
        total = initialRetry.exercises.count
        if coachMessageID == nil { status = nil }
        if settingsBatch { saveSettingsRetry(initialRetry) }
        if coachMessageID != nil { publish("Guide search started. Unfinished exercises can be retried.", retry: initialRetry.exercises) }
        let lookup = WorkoutVideoLookup(source: source, youtubeKey: key, webKey: webKey, match: matchOverride ?? match,
                                        usePublicVideoIndex: true)
        let providerSearch: (@Sendable (String, WorkoutVideoMatch) async throws -> [WorkoutVideo])?
        let rank: (@Sendable (String, String) async throws -> String)?
        if let ai {
            providerSearch = ai.supportsGuideWebSearch
                ? { @Sendable exercise, match in try await ai.searchGuideSources(exercise, match: match) } : nil
            rank = { @Sendable system, input in
                try await ai.send(system: system, messages: [.init(role: .user, text: input)])
            }
        } else {
            providerSearch = nil
            rank = nil
        }
        task = Task {
            var batch = WorkoutVideoLookup.BatchState()
            var retry = initialRetry
            var found = 0
            var unmatched: [String] = []
            var failed: [String] = []
            var lastError: String?
            defer {
                self.current = nil
                self.collectingFor = nil
                self.busy = false
                self.task = nil
            }
            do {
                for name in initialRetry.exercises {
                    try Task.checkCancellation()
                    self.current = name
                    let previous = store.log.video(for: name)?.url
                    if selectedScope == .missing && previous != nil {
                        retry.markComplete(name)
                        if settingsBatch { saveSettingsRetry(retry) }
                        self.completed += 1
                        continue
                    }
                    do {
                        let guides = try await lookup.findGuides(name, limit: coachMessageID == nil ? 1 : 3,
                                                                 batch: &batch, searchWithProvider: providerSearch, ask: rank)
                        try Task.checkCancellation()
                        if guides.isEmpty {
                            unmatched.append(name)
                        } else if let coachMessageID {
                            guard var message = store.coachWorkspace.conversations.lazy.flatMap(\.messages)
                                .first(where: { $0.id == coachMessageID }) else { throw CancellationError() }
                            let previous = message.foundVideos ?? []
                            let incoming = guides.map { CoachVideoResult(video: $0, exercise: name, title: $0.title) }
                            message.foundVideos = CoachVideoResults.merge(previous + incoming, limit: max(previous.count + incoming.count, 100))
                            var afterSaving = retry
                            afterSaving.markComplete(name)
                            message.videoSearchRetryExercises = afterSaving.exercises
                            guard store.saveCoach({ $0.updateMessage(message) }) else {
                                throw FileFormatError.message("The result could not be kept in this chat.")
                            }
                            retry = afterSaving
                            found += 1
                        } else if let guide = guides.first {
                            if store.log.video(for: name)?.url == previous {
                                guard store.update({ $0.setVideo(guide, for: name) }) else {
                                    throw FileFormatError.message("The guide could not be saved.")
                                }
                                found += 1
                            }
                            retry.markComplete(name)
                            if settingsBatch { saveSettingsRetry(retry) }
                        }
                    } catch {
                        try Task.checkCancellation()
                        if error is CancellationError { throw error }
                        failed.append(name)
                        lastError = (error as? VideoSearchFailure)?.localizedDescription
                            ?? (error as? FileFormatError)?.localizedDescription ?? NetworkFailure.mapped(error).localizedDescription
                    }
                    self.completed += 1
                }
                let verb = coachMessageID == nil ? "Saved" : "Found"
                var summary = "\(verb) guides for \(found) of \(initialRetry.exercises.count) exercises."
                if !unmatched.isEmpty { summary += " No match for \(unmatched.joined(separator: ", "))." }
                if !failed.isEmpty {
                    summary += " Couldn’t check \(failed.joined(separator: ", "))."
                    if let lastError { summary += " \(lastError)" }
                }
                publish(summary, retry: retry.exercises)
            } catch {
                publish("Search stopped after checking \(self.completed) of \(self.total) exercises. Results found so far are available.",
                        retry: retry.exercises)
            }
        }
    }
}

struct WorkoutVideoButton: View {
    let store: WorkoutStore
    let exercise: String
    @State private var showGuide = false
    @State private var showPlayer = false

    var body: some View {
        Group {
            if let video = store.log.video(for: exercise), video.url != nil {
                Button(video.isReference == true ? "Open guide page" : "Play guide",
                       systemImage: video.isReference == true ? "link" : "play.circle.fill") { showPlayer = true }
                    .accessibilityLabel("Open guide for \(exercise)")
                    .contextMenu { Button("Edit video guide", systemImage: "pencil") { showGuide = true } }
            } else {
                Button("Find guide", systemImage: "play.circle") { showGuide = true }
                    .accessibilityLabel("Find video guide for \(exercise)")
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.borderless)
        .frame(minHeight: 44)
        .sheet(isPresented: $showGuide) { WorkoutVideoGuide(store: store, exercise: exercise, canEditKey: false) }
        .sheet(isPresented: $showPlayer) {
            if let video = store.log.video(for: exercise) { WorkoutGuidePlayback(exercise: exercise, video: video) }
        }
    }
}

struct WorkoutVideoGuide: View {
    let store: WorkoutStore
    var exercise: String? = nil
    var canEditKey = true
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @State private var key = ""
    @State private var link = ""
    @State private var error: String?
    @State private var selected: String?
    @State private var showPlayer = false

    var body: some View {
        NavigationStack {
            Form {
                sourcePicker
                if let exercise { guide(exercise) }
                else {
                    syncControls
                    if canEditKey && store.videoSync.source != .askAI { setup }
                    exerciseList
                }
            }
            .workoutFormSurface()
            .navigationTitle(exercise ?? "Sync Workout Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $showPlayer) {
                if let exercise, let video = store.log.video(for: exercise) { WorkoutGuidePlayback(exercise: exercise, video: video) }
            }
            .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
                if let selected { WorkoutVideoGuide(store: store, exercise: selected, canEditKey: false) }
            }
        }
    }

    private var sourcePicker: some View {
        Section {
            Picker("Video source", selection: Binding(
                get: { store.videoSync.source },
                set: { store.videoSync.source = $0 }
            )) {
                ForEach(WorkoutVideoSource.allCases) { source in Text(source.title).tag(source) }
            }.disabled(store.videoSync.busy)
            Picker("Match confidence", selection: Binding(
                get: { store.videoSync.match },
                set: { store.videoSync.match = $0 }
            )) {
                ForEach(WorkoutVideoMatch.allCases) { match in Text(match.title).tag(match) }
            }.disabled(store.videoSync.busy)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                switch store.videoSync.source {
                case .askAI: Text("Built-in guides and public Dailymotion search work without a search key. Add Brave or YouTube to search more sources.")
                case .youtubeSearch: Text("YouTube searches videos, then AI picks from the results.")
                case .webSearch: Text("Brave searches videos, Reddit, forums, and guide pages. AI picks from those results.")
                }
                Text(store.videoSync.match.guidance)
            }
        }
        .onChange(of: store.videoSync.source) { _, _ in key = ""; error = nil; store.videoSync.status = nil }
    }

    private var syncControls: some View {
        Section {
            Button("Sync missing guides", systemImage: "arrow.triangle.2.circlepath") {
                store.videoSync.start(store: store)
            }.buttonStyle(PrimaryButton()).disabled(store.videoSync.busy)
            if store.videoSync.source == .youtubeSearch && !store.videoSync.hasKey && !canEditKey {
                Text("Set up a YouTube key in Settings → Sync Workout Video.").font(.footnote).foregroundStyle(Palette.muted)
            }
            Menu("More sync options", systemImage: "ellipsis.circle") {
                Button("Search all exercises", systemImage: "magnifyingglass") {
                    store.videoSync.start(store: store, scope: .all)
                }
            }.disabled(store.videoSync.busy)
            if !store.videoSync.busy && !store.videoSync.settingsRetryExercises.isEmpty {
                Button("Retry remaining exercises", systemImage: "arrow.clockwise") {
                    store.videoSync.retrySettingsSearch(store: store)
                }
            }
            Text("Sync missing guides keeps your saved links. Search all exercises can replace them.")
                .font(.footnote).foregroundStyle(Palette.muted)
            syncStatus
        }
    }

    private var exerciseList: some View {
        Section("Exercises") {
            WorkoutTextField(title: "Search Exercises", text: $filter, literal: true, submitLabel: .search)
            ForEach(store.log.videoExerciseNames.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }, id: \.self) { name in
                Button {
                    selected = name
                } label: {
                    HStack {
                        Text(name).foregroundStyle(Palette.ink)
                        Spacer()
                        Image(systemName: store.log.video(for: name) != nil ? "play.circle.fill" : "chevron.right")
                            .accessibilityLabel(store.log.video(for: name) != nil ? "Guide saved" : "No guide saved")
                    }
                }
            }
        }
    }

    @ViewBuilder private func guide(_ name: String) -> some View {
        Section {
            if let video = store.log.video(for: name), let url = video.url {
                Button(video.isReference == true ? "Open guide page" : "Play guide",
                       systemImage: video.isReference == true ? "link" : "play.circle.fill") { showPlayer = true }
                    .buttonStyle(PrimaryButton())
                if let host = url.host { Text(host).font(.footnote).foregroundStyle(Palette.muted) }
            }
            Button(store.log.video(for: name) == nil ? "Find guides" : "Find replacement guide", systemImage: "magnifyingglass") {
                store.videoSync.start(store: store, exercise: name)
            }.disabled(store.videoSync.busy)
            if let url = WorkoutVideo.searchURL(name) { Link(destination: url) { Label("Search YouTube", systemImage: "magnifyingglass") } }
            if let url = WorkoutVideo.webSearchURL(name) { Link(destination: url) { Label("Search the web", systemImage: "globe") } }
            syncStatus
        } footer: {
            Text("Check that the movement and equipment match your exercise when you watch.")
        }
        Section("Saved link") {
            WorkoutTextField(title: "Video or Guide Link", text: $link, prompt: "https://", keyboard: .URL, literal: true)
            Button("Save link", systemImage: "checkmark") {
                let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
                let video = WorkoutVideo.platformLink(text) ?? WorkoutVideo.publicWebURL(text).map { .init(webURL: $0, isReference: true) }
                guard let video else { error = "Paste a valid HTTPS video or guide link."; return }
                if store.update({ $0.setVideo(video, for: name) }) { link = ""; error = nil }
            }.disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if store.log.video(for: name) != nil {
                Button("Remove link", systemImage: "trash", role: .destructive) {
                    store.update { $0.setVideo(nil, for: name) }
                }
            }
            if let error { Text(error).foregroundStyle(Palette.danger) }
        }
    }

    @ViewBuilder private var syncStatus: some View {
        let sync = store.videoSync
        if sync.busy {
            ProgressView(value: Double(sync.completed), total: Double(max(1, sync.total))) {
                Text("\(sync.completed) of \(sync.total) checked")
            }
            if let current = sync.current { Text(current).font(.footnote).foregroundStyle(Palette.muted) }
            Button("Stop sync", systemImage: "stop.circle") { sync.stop() }
        }
        if let status = sync.status { Text(status).font(.footnote).foregroundStyle(Palette.muted) }
    }

    private var setup: some View {
        let source = store.videoSync.source
        let web = source == .webSearch
        let hasKey = web ? store.videoSync.hasWebKey : store.videoSync.hasKey
        let service = web ? "Brave Search" : "YouTube"
        return Section {
            WorkoutField(title: hasKey ? "Replacement \(service) API Key" : "\(service) API Key") {
                SecureField("API Key", text: $key).textFieldStyle(.plain)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Button("Save \(service) key", systemImage: "key") {
                do { try store.videoSync.saveKey(key, for: source); key = ""; error = nil }
                catch { self.error = error.localizedDescription }
            }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.videoSync.busy)
            if hasKey {
                Button("Remove key", role: .destructive) {
                    do { try store.videoSync.removeKey(for: source); error = nil }
                    catch { self.error = "The key couldn’t be removed." }
                }.disabled(store.videoSync.busy)
            }
            if let error { Text(error).foregroundStyle(Palette.danger) }
        } header: { Text("\(service) setup") } footer: {
            if web {
                Text("Use a Brave Search API key with Web and Video Search access. The app sends exercise names for the search.")
            } else {
                Text("Enable YouTube Data API v3 in Google Cloud and create an API key.")
            }
        }
    }
}
#endif
