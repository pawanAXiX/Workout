import Foundation

package enum AIProviderKind: String, Codable, CaseIterable, Sendable {
    case openai, anthropic, gemini, openaiCompatible = "openai_compatible"

    package var title: String {
        switch self {
        case .openai: "OpenAI"
        case .anthropic: "Anthropic (Claude)"
        case .gemini: "Google Gemini"
        case .openaiCompatible: "OpenAI-compatible"
        }
    }

    package var defaultURL: String {
        switch self {
        case .openai: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com"
        case .gemini: "https://generativelanguage.googleapis.com"
        case .openaiCompatible: "https://openrouter.ai/api/v1"
        }
    }
}

package struct AIModel: Identifiable, Codable, Sendable {
    package var id: String
    package var displayName: String?
    package var created: Date?
}

package struct AIProvider: Identifiable, Codable, Sendable {
    package var id: UUID
    package var name: String
    package var kind: AIProviderKind
    package var baseURL: String
    package var model: String
    package var isActive: Bool
    package var cachedModels: [AIModel]?
    package var modelsFetchedAt: Date?

    package init(name: String = "", kind: AIProviderKind = .openai) {
        id = UUID()
        self.name = name
        self.kind = kind
        baseURL = kind.defaultURL
        model = ""
        isActive = false
    }

    package var isValid: Bool {
        guard let components = URLComponents(string: baseURL),
              components.scheme == "https", components.host != nil,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else { return false }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (!isActive || !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

package struct CoachPrivacy: Codable, Sendable {
    package var workouts = true
    package var body = true
    package var nutrition = true
    package var program = true
    package init() {}
}

package struct CoachReference: Identifiable, Codable, Sendable {
    package var id = UUID()
    package var title: String
    package var text: String
    package var enabled: Bool
    package init(title: String, text: String, enabled: Bool = true) {
        self.title = title; self.text = text; self.enabled = enabled
    }
}

extension TrainingLog {
    package var activeProvider: AIProvider? { aiProviders?.first { $0.isActive } }

    @discardableResult
    package mutating func saveProvider(_ provider: AIProvider) -> Bool {
        guard provider.isValid else { return false }
        var providers = aiProviders ?? []
        if provider.isActive {
            for index in providers.indices { providers[index].isActive = false }
        }
        if let index = providers.firstIndex(where: { $0.id == provider.id }) { providers[index] = provider }
        else { providers.append(provider) }
        aiProviders = providers
        return true
    }

    package mutating func setActiveProvider(_ id: UUID) {
        guard let chosen = aiProviders?.first(where: { $0.id == id }), !chosen.model.isEmpty else { return }
        var providers = aiProviders ?? []
        for index in providers.indices { providers[index].isActive = providers[index].id == id }
        aiProviders = providers
    }

    package mutating func deleteProvider(_ id: UUID) { aiProviders?.removeAll { $0.id == id } }
}
