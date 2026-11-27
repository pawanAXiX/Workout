#if os(iOS)
import SwiftUI
import WorkoutCore

struct CoachVideoItem: Identifiable {
    let id: String
    let result: CoachVideoResult
    let suggestion: String?

    var title: String { result.title ?? suggestion ?? (result.video.isReference == true ? "Guide page" : "Exercise video") }
}

extension WorkoutStore {
    func coachVideos(messageID: UUID? = nil, conversationID: UUID? = nil) -> [CoachVideoItem] {
        let id = conversationID ?? coachWorkspace.selectedID
        guard let conversation = coachWorkspace.conversations.first(where: { $0.id == id }) else { return [] }
        let names = log.videoExerciseNames
        func canonical(_ selector: String?) -> String? {
            guard let selector else { return nil }
            let name = log.definition(matching: selector)?.name ?? selector
            return names.first { Exercise.key($0) == Exercise.key(name) }
        }
        var lastQuestion: String?
        var groups: [[CoachVideoItem]] = []
        let messages = conversation.messages
        for message in messages {
            if message.role == .user { lastQuestion = message.text; continue }
            guard messageID == nil || message.id == messageID else { continue }
            let results = message.videoResults
            let fallback: String?
            if message.usesVerifiedGuideResults == true || results.contains(where: {
                canonical($0.exercise) != nil || CoachVideoResults.match($0.exercise, to: names) != nil
            }) {
                fallback = nil
            } else {
                fallback = CoachVideoResults.match(lastQuestion, to: names)
            }
            let items: [CoachVideoItem] = results.map { result in
                let suggestion = if message.usesVerifiedGuideResults == true {
                    canonical(result.exercise)
                } else {
                    canonical(result.exercise) ?? CoachVideoResults.match(result.exercise, to: names) ?? fallback
                }
                let id = message.id.uuidString + "|" + result.id + "|" + Exercise.key(result.exercise ?? "")
                return .init(id: id, result: result, suggestion: suggestion)
            }
            groups.append(items)
        }
        if messageID != nil { return groups.flatMap { $0 } }
        var seen = Set<String>()
        return groups.reversed().flatMap { $0 }.filter { item in
            let name = target(for: item) ?? item.result.exercise ?? ""
            return seen.insert(item.result.id + "|" + Exercise.key(name)).inserted
        }
    }

    func target(for item: CoachVideoItem) -> String? {
        if let selected = coachWorkspace.videoAssignments?[item.id] {
            let name = log.definition(matching: selected)?.name ?? selected
            return log.videoExerciseNames.first { Exercise.key($0) == Exercise.key(name) }
        }
        return item.suggestion
    }

    func setTarget(_ name: String, for item: CoachVideoItem) {
        saveCoach {
            var choices = $0.videoAssignments ?? [:]
            choices[item.id] = log.definition(matching: name)?.id.uuidString ?? name
            $0.videoAssignments = choices
        }
    }

    func preferredGuideAssignments(_ items: [CoachVideoItem]) -> [(exercise: String, video: WorkoutVideo)] {
        let chosen = coachWorkspace.videoAssignments ?? [:]
        let ordered = items.filter { chosen[$0.id]?.isEmpty == false } + items.filter { chosen[$0.id]?.isEmpty != false }
        var seen = Set<String>()
        return ordered.compactMap { item in
            guard let name = target(for: item), item.result.video.url != nil,
                  seen.insert(Exercise.key(name)).inserted else { return nil }
            return (name, item.result.video)
        }
    }

    func saveCoachGuides(_ items: [CoachVideoItem]) -> Int? {
        let assignments = preferredGuideAssignments(items)
        var updated = log
        let changes = CoachVideoResults.apply(assignments, to: &updated)
        guard changes > 0 else { return 0 }
        return commit(updated) ? changes : nil
    }
}

struct CoachVideoPanel: View {
    let store: WorkoutStore
    let messageID: UUID?
    private let conversationID: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var playback: CoachVideoItem?
    @State private var status: String?

    init(store: WorkoutStore, messageID: UUID? = nil) {
        self.store = store
        self.messageID = messageID
        conversationID = store.coachWorkspace.selectedID
    }

    private var messages: [CoachMessage] {
        store.coachWorkspace.conversations.first { $0.id == conversationID }?.messages ?? []
    }

    private var items: [CoachVideoItem] {
        guard let conversationID else { return [] }
        return store.coachVideos(messageID: messageID, conversationID: conversationID)
    }

    private var lastSearch: CoachMessage? {
        messages.last { (messageID == nil || $0.id == messageID) && $0.videoSearchStatus != nil }
    }

    var body: some View {
        NavigationStack {
            List {
                if let current = store.videoSync.collectingFor,
                   messages.contains(where: { $0.id == current }),
                   messageID == nil || messageID == current {
                    Section {
                        ProgressView(value: Double(store.videoSync.completed), total: Double(max(1, store.videoSync.total))) {
                            Text("Finding guides · \(store.videoSync.completed) of \(store.videoSync.total)")
                        }
                        if let exercise = store.videoSync.current { Text(exercise).foregroundStyle(Palette.muted) }
                        Button("Stop search", systemImage: "stop.circle") { store.videoSync.stop() }
                    }
                } else if items.isEmpty {
                    ContentUnavailableView("No video results", systemImage: "play.rectangle",
                                           description: Text(lastSearch?.videoSearchStatus ?? "Ask Coach to find an exercise guide."))
                }
                if let status = status ?? (items.isEmpty ? nil : lastSearch?.videoSearchStatus) {
                    Section { Label(status, systemImage: "info.circle").font(.subheadline) }
                }
                if !store.videoSync.busy, let message = lastSearch,
                   let names = message.videoSearchRetryExercises, !names.isEmpty {
                    Section {
                        Button("Retry \(names.count) remaining exercises", systemImage: "arrow.clockwise") {
                            store.videoSync.start(store: store, coachMessageID: message.id, scope: message.videoSearchRetryScope,
                                                  matchOverride: message.videoSearchRetryMatch, exercises: names)
                        }
                    }
                }
                ForEach(items) { item in videoRow(item) }
            }
            .workoutFormSurface()
            .navigationTitle("Coach videos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Update all matched guides", systemImage: "square.and.arrow.down.on.square") {
                            save(items)
                        }.buttonStyle(PrimaryButton())
                            .disabled(store.preferredGuideAssignments(items).isEmpty)
                        Text("Updates one guide per exercise. A manually chosen exercise takes priority for duplicate matches.")
                            .font(.caption).foregroundStyle(Palette.muted)
                    }.padding(16).background(Palette.paper)
                }
            }
            .sheet(item: $playback) { item in
                WorkoutGuidePlayback(exercise: store.target(for: item) ?? item.title, video: item.result.video)
            }
        }
    }

    private func videoRow(_ item: CoachVideoItem) -> some View {
        let name = store.target(for: item)
        let saved = name.map { store.log.video(for: $0)?.url == item.result.video.url } ?? false
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline)
                if let host = item.result.video.url?.host { Text(host).font(.caption).foregroundStyle(Palette.muted) }
            }
            Button(item.result.video.isReference == true ? "Open guide page" : "Play video",
                   systemImage: item.result.video.isReference == true ? "link" : "play.circle.fill") { playback = item }
            if let url = item.result.video.url {
                Button("Open in browser or app", systemImage: "arrow.up.right") { openURL(url) }
                    .font(.subheadline)
            }
            Picker("Exercise", selection: Binding(get: { store.target(for: item) ?? "" },
                                                   set: { store.setTarget($0, for: item) })) {
                Text("Choose exercise").tag("")
                ForEach(store.log.videoExerciseNames, id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.navigationLink)
            Button(saved ? "Saved as guide" : "Use as exercise guide", systemImage: saved ? "checkmark.circle.fill" : "bookmark") {
                save([item])
            }.disabled(name == nil || saved)
        }
    }

    private func save(_ items: [CoachVideoItem]) {
        if let changed = store.saveCoachGuides(items) {
            status = changed == 0 ? "Your matched guides are already up to date." : "Updated \(changed) exercise guide\(changed == 1 ? "" : "s")."
        } else {
            status = "The guides couldn’t be saved."
        }
    }
}
#endif
