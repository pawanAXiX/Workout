import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

package struct ChatTurn: Codable, Sendable {
    package enum Role: String, Codable, Sendable { case user, assistant }
    package let role: Role
    package let text: String
    package init(role: Role, text: String) { self.role = role; self.text = text }
}

package struct AIClient: Sendable {
    package let provider: AIProvider
    package let key: String
    package let http: any HTTPClient

    package init(provider: AIProvider, key: String, http: any HTTPClient = URLSessionHTTPClient()) {
        self.provider = provider; self.key = key; self.http = http
    }

    package func send(system: String, messages: [ChatTurn]) async throws -> String {
        let endpoint: String
        var body: [String: Any]
        switch provider.kind {
        case .openai, .openaiCompatible:
            endpoint = "/chat/completions"
            body = ["model": provider.model,
                    "messages": [["role": "system", "content": system]] + messages.map { ["role": $0.role.rawValue, "content": $0.text] }]
        case .anthropic:
            endpoint = "/v1/messages"
            var alternating: [ChatTurn] = []
            for turn in messages {
                if alternating.isEmpty && turn.role == .assistant { continue }
                if let last = alternating.last, last.role == turn.role {
                    alternating[alternating.count - 1] = ChatTurn(role: last.role, text: last.text + "\n\n" + turn.text)
                } else { alternating.append(turn) }
            }
            body = ["model": provider.model, "max_tokens": 4096, "system": system,
                    "messages": alternating.map { ["role": $0.role.rawValue, "content": $0.text] }]
        case .gemini:
            endpoint = "/v1beta/models/" + (provider.model.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._"))) ?? "") + ":generateContent"
            body = ["systemInstruction": ["parts": [["text": system]]],
                    "contents": messages.map { ["role": $0.role == .user ? "user" : "model", "parts": [["text": $0.text]]] }]
        }
        let request = try request(endpoint: endpoint, method: "POST", json: body)
        do {
            let response = try await http.send(request)
            try Self.check(response.status)
            guard let root = try JSONSerialization.jsonObject(with: response.data) as? [String: Any] else { throw NetworkFailure.unreadable }
            let text: String?
            switch provider.kind {
            case .openai, .openaiCompatible:
                let choices = root["choices"] as? [[String: Any]]
                text = (choices?.first?["message"] as? [String: Any])?["content"] as? String
            case .anthropic:
                text = (root["content"] as? [[String: Any]])?.filter { $0["type"] as? String == "text" }
                    .compactMap { $0["text"] as? String }.joined(separator: "\n")
            case .gemini:
                let candidates = root["candidates"] as? [[String: Any]]
                let content = candidates?.first?["content"] as? [String: Any]
                text = (content?["parts"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n")
            }
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw NetworkFailure.unreadable }
            return text
        } catch { throw NetworkFailure.mapped(error) }
    }

    package func models(showAll: Bool = false) async throws -> [AIModel] {
        do {
            return try await liveModels(showAll: showAll)
        } catch {
            if error as? NetworkFailure == .unauthorized { throw NetworkFailure.unauthorized }
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            if provider.kind == .openaiCompatible { throw NetworkFailure.mapped(error) }
            let fallback = try await catalogModels()
            if fallback.isEmpty { throw NetworkFailure.mapped(error) }
            return Self.sorted(fallback.filter { showAll || chatModel($0.id) })
        }
    }

    private func liveModels(showAll: Bool) async throws -> [AIModel] {
        var models: [AIModel] = []
        var token: String?
        var visited: Set<String> = []
        repeat {
            var endpoint: String
            switch provider.kind {
            case .gemini: endpoint = "/v1beta/models?pageSize=1000"
            case .anthropic: endpoint = "/v1/models?limit=1000"
            default: endpoint = "/models"
            }
            if let token {
                let name = provider.kind == .gemini ? "pageToken" : "after_id"
                endpoint += "&\(name)=\(token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")"
            }
            let response = try await http.send(request(endpoint: endpoint))
            try Self.check(response.status)
            guard let root = try JSONSerialization.jsonObject(with: response.data) as? [String: Any] else { throw NetworkFailure.unreadable }
            let field = provider.kind == .gemini ? "models" : "data"
            guard let rows = root[field] as? [[String: Any]] else { throw NetworkFailure.unreadable }
            for row in rows {
                let raw = provider.kind == .gemini ? row["name"] as? String : row["id"] as? String
                guard let raw, !raw.isEmpty else { continue }
                let id = raw.hasPrefix("models/") ? String(raw.dropFirst(7)) : raw
                if !showAll {
                    if provider.kind == .gemini,
                       !(row["supportedGenerationMethods"] as? [String] ?? []).contains("generateContent") { continue }
                    if !chatModel(id) { continue }
                }
                let time = (row["created"] as? Double).map { Date(timeIntervalSince1970: $0) }
                    ?? (row["created_at"] as? String).flatMap(Self.date)
                models.append(AIModel(id: id, displayName: row["displayName"] as? String ?? row["display_name"] as? String ?? row["name"] as? String,
                                      created: time))
            }
            switch provider.kind {
            case .gemini: token = root["nextPageToken"] as? String
            case .anthropic: token = root["has_more"] as? Bool == true ? root["last_id"] as? String : nil
            default: token = nil
            }
            if let current = token, !visited.insert(current).inserted { token = nil }
        } while token != nil && models.count < 1000
        return Self.sorted(Array(models.prefix(1000)))
    }

    private func catalogModels() async throws -> [AIModel] {
        let request = URLRequest(url: URL(string: "https://models.dev/api.json")!, timeoutInterval: 30)
        let response = try await http.send(request)
        guard response.status == 200,
              let root = try JSONSerialization.jsonObject(with: response.data) as? [String: Any] else { return [] }
        let id = provider.kind == .gemini ? "google" : provider.kind.rawValue
        guard let source = root[id] as? [String: Any], let models = source["models"] as? [String: [String: Any]] else { return [] }
        return models.compactMap { id, values in
            guard values["status"] as? String != "deprecated" else { return nil }
            let date = (values["release_date"] as? String ?? values["last_updated"] as? String).flatMap(Self.date)
            return AIModel(id: id, displayName: values["name"] as? String, created: date)
        }
    }

    private func chatModel(_ name: String) -> Bool {
        guard provider.kind == .openai else { return true }
        let terms = ["embedding", "whisper", "tts", "dall-e", "moderation", "image", "realtime", "transcribe", "audio", "davinci", "babbage"]
        return !terms.contains { name.lowercased().contains($0) }
    }

    private func request(endpoint: String, method: String = "GET", json: [String: Any]? = nil) throws -> URLRequest {
        let base = provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard provider.isValid, let url = URL(string: base + endpoint), url.scheme == "https" else { throw NetworkFailure.refused }
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = method
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        switch provider.kind {
        case .gemini: request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        case .anthropic:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        default:
            if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        }
        return request
    }

    private static func sorted(_ models: [AIModel]) -> [AIModel] {
        var seen: Set<String> = []
        return models.filter { seen.insert($0.id).inserted }.sorted {
            if $0.created != $1.created { return ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }
            return $0.id > $1.id
        }
    }
    private static func date(_ text: String) -> Date? {
        ISO8601DateFormatter().date(from: text) ?? DayKey.date(from: text)
    }
    private static func check(_ status: Int) throws {
        switch status {
        case 200...299: return
        case 401, 403: throw NetworkFailure.unauthorized
        case 404: throw NetworkFailure.modelUnavailable
        case 429: throw NetworkFailure.limited
        case 500...599: throw NetworkFailure.server
        default: throw NetworkFailure.refused
        }
    }
}
