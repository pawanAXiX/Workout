#if os(iOS)
import Foundation

struct GoogleConfig: Codable, Equatable {
    var clientID = ""
    var clientSecret = ""

    var isConfigured: Bool {
        clientID.hasSuffix(".apps.googleusercontent.com")
            && !clientID.contains(where: \.isWhitespace)
            && !clientSecret.isEmpty && !clientSecret.contains(where: \.isWhitespace)
    }

    var trimmed: GoogleConfig {
        GoogleConfig(clientID: clientID.trimmingCharacters(in: .whitespacesAndNewlines),
                     clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
#endif
