import Foundation

package struct CoachVideoResult: Codable, Identifiable, Sendable {
    package let video: WorkoutVideo
    package let exercise: String?
    package let title: String?
    package var id: String { video.url?.absoluteString ?? "" }

    package init(video: WorkoutVideo, exercise: String? = nil, title: String? = nil) {
        self.video = video
        self.exercise = exercise
        self.title = title
    }
}

package enum CoachVideoResults {
    package static let instructions = """
    When a user requests a guide video, call syncWorkoutVideo with the requested scope and movement names.
    The app searches for live links and puts them in Videos for the user to review. Keep the reply concise.
    Never invent a URL or include a myworkout-videos block for found videos.
    """

    private struct Entry: Decodable { let url: String; let exercise: String?; let title: String? }

    package static func parse(_ text: String) -> (body: String, results: [CoachVideoResult]) {
        let opening = "```myworkout-videos"
        var remaining = text[...]
        var body = ""
        var results: [CoachVideoResult] = []
        while let start = remaining.range(of: opening) {
            body += remaining[..<start.lowerBound]
            let payload = remaining[start.upperBound...]
            guard let end = payload.range(of: "```") else { remaining = ""; break }
            let data = Data(payload[..<end.lowerBound].utf8)
            if data.count <= 65_536, let entries = try? JSONDecoder().decode([Entry].self, from: data) {
                for entry in entries.prefix(60) {
                    if let video = guide(entry.url, allowPage: true) {
                        results.append(.init(video: video, exercise: entry.exercise, title: entry.title))
                    }
                }
            }
            remaining = payload[end.upperBound...]
        }
        body += remaining
        let described = Set(results.map(\.id))
        // Old replies and providers that omit the metadata still expose their actual links.
        var heading: String?
        for line in body.split(whereSeparator: \.isNewline).prefix(500) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if !text.contains("https://"), text.count <= 160,
               text.hasPrefix("#") || text.hasPrefix("**") || text.hasSuffix(":") {
                heading = text
            }
            let context = [heading, text].compactMap { $0 }.joined(separator: " ")
            let mentionsGuide = ["video", "guide", "tutorial", "demonstration"].contains { context.localizedCaseInsensitiveContains($0) }
            let pattern = #"https://[^\s<>\[\]()"\x60]+"#
            var cursor = text.startIndex
            while let match = text.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: cursor..<text.endIndex) {
                let url = text[match].trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?*"))
                if let video = guide(url, allowPage: mentionsGuide), let canonical = video.url, !described.contains(canonical.absoluteString) {
                    let before = text[..<match.lowerBound]
                    let title = before.hasSuffix("](")
                        ? before.dropLast(2).lastIndex(of: "[").map { String(before[before.index(after: $0)..<before.index(before.endIndex, offsetBy: -2)]) }
                        : nil
                    results.append(.init(video: video, exercise: context, title: title))
                }
                cursor = match.upperBound
            }
        }
        return (body.trimmingCharacters(in: .whitespacesAndNewlines), merge(results))
    }

    package static func merge(_ results: [CoachVideoResult], limit: Int = 100) -> [CoachVideoResult] {
        var seen = Set<String>()
        return results.filter {
            guard !$0.id.isEmpty else { return false }
            return seen.insert($0.id + "|" + Exercise.key($0.exercise ?? "")).inserted
        }.prefix(limit).map { $0 }
    }

    private static func guide(_ link: String, allowPage: Bool) -> WorkoutVideo? {
        if let direct = WorkoutVideo.platformLink(link) { return direct }
        guard allowPage, let url = WorkoutVideo.publicWebURL(link) else { return nil }
        // A search, channel, or playlist is not a specific tutorial result.
        let host = url.host?.lowercased() ?? ""
        guard !["youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be"].contains(host),
              !["/search", "/results"].contains(url.path) else { return nil }
        return WorkoutVideo(webURL: url, isReference: true)
    }

    package static func match(_ hint: String?, to exercises: [String]) -> String? {
        guard let hint else { return nil }
        let key = Exercise.key(hint)
        if let exact = exercises.first(where: { Exercise.key($0) == key }) { return exact }
        func words(_ value: String) -> String {
            value.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        }
        // Remove the link so words in URL slugs cannot decide the match.
        let phrase = " " + words(hint.replacingOccurrences(of: #"https://\S+"#, with: "", options: .regularExpression)) + " "
        let candidates = exercises.filter { phrase.contains(" " + words($0) + " ") }
        let longest = candidates.filter { name in
            !candidates.contains { other in
                other != name && (" " + words(other) + " ").contains(" " + words(name) + " ")
            }
        }
        if longest.count == 1 { return longest.first }
        let normalizedHint = words(hint)
        if normalizedHint.split(separator: " ").count >= 2 {
            let aliases = exercises.filter { (" " + words($0) + " ").contains(" " + normalizedHint + " ") }
            if aliases.count == 1 { return aliases.first }
        }
        return nil
    }

    /// Keeps one chosen link per exercise, with the first result winning when there are alternatives.
    package static func apply(_ assignments: [(exercise: String, video: WorkoutVideo)], to log: inout TrainingLog) -> Int {
        let exercises = Dictionary(uniqueKeysWithValues: log.videoExerciseNames.map { (Exercise.key($0), $0) })
        var seen = Set<String>()
        var changed = 0
        for assignment in assignments {
            let canonical = log.definition(matching: assignment.exercise)?.name ?? assignment.exercise
            let key = Exercise.key(canonical)
            guard let name = exercises[key], let url = assignment.video.url, seen.insert(key).inserted,
                  log.video(for: name)?.url != url else { continue }
            log.setVideo(assignment.video, for: name)
            changed += 1
        }
        return changed
    }
}
