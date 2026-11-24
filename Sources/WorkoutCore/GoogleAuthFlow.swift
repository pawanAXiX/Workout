import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

package struct GoogleDeviceCode: Decodable, Sendable {
    package let device_code: String
    package let user_code: String
    package let verification_url: String
    package let expires_in: Double
    package let interval: Double?
}

package struct GoogleTokens: Codable, Sendable {
    package var access_token: String
    package var refresh_token: String?
    package var expires_in: Double
    package var id_token: String?
    package var expiresAt: Date?
}

package enum GoogleFailure: LocalizedError, Sendable {
    case cancelled, expired, signInExpired, refused, configuration
    package var errorDescription: String? {
        switch self {
        case .cancelled: "Sign-in was cancelled."
        case .expired: "Code expired. Try again."
        case .signInExpired: "Google sign-in expired. Please sign in again."
        case .refused: "Google Drive refused the request."
        case .configuration: "Add Google credentials in Settings to enable backup."
        }
    }
}

package struct GoogleAuthFlow: Sendable {
    package let http: any HTTPClient
    package let clientID: String
    package let clientSecret: String

    package init(http: any HTTPClient, clientID: String, clientSecret: String) {
        self.http = http; self.clientID = clientID; self.clientSecret = clientSecret
    }

    package func requestCode() async throws -> GoogleDeviceCode {
        let result = try await post("https://oauth2.googleapis.com/device/code",
                                    fields: ["client_id": clientID,
                                             "scope": "https://www.googleapis.com/auth/drive.appdata openid email"])
        guard result.status == 200 else { throw GoogleFailure.refused }
        return try JSONDecoder().decode(GoogleDeviceCode.self, from: result.data)
    }

    package enum PollResult: Sendable { case pending, slowDown, success(GoogleTokens) }

    package func poll(_ code: String) async throws -> PollResult {
        let response = try await post("https://oauth2.googleapis.com/token",
                                      fields: ["client_id": clientID, "client_secret": clientSecret, "device_code": code,
                                               "grant_type": "urn:ietf:params:oauth:grant-type:device_code"])
        if response.status == 200 {
            var tokens = try JSONDecoder().decode(GoogleTokens.self, from: response.data)
            tokens.expiresAt = .now.addingTimeInterval(tokens.expires_in)
            return .success(tokens)
        }
        let error = (try? JSONDecoder().decode(OAuthError.self, from: response.data))?.error
        switch error {
        case "authorization_pending": return .pending
        case "slow_down": return .slowDown
        case "access_denied": throw GoogleFailure.cancelled
        case "expired_token": throw GoogleFailure.expired
        default: throw GoogleFailure.refused
        }
    }

    package func refresh(_ token: String) async throws -> GoogleTokens {
        let response = try await post("https://oauth2.googleapis.com/token",
                                      fields: ["client_id": clientID, "client_secret": clientSecret,
                                               "refresh_token": token, "grant_type": "refresh_token"])
        if (try? JSONDecoder().decode(OAuthError.self, from: response.data))?.error == "invalid_grant" {
            throw GoogleFailure.signInExpired
        }
        guard response.status == 200 else { throw GoogleFailure.refused }
        var tokens = try JSONDecoder().decode(GoogleTokens.self, from: response.data)
        tokens.refresh_token = tokens.refresh_token ?? token
        tokens.expiresAt = .now.addingTimeInterval(tokens.expires_in)
        return tokens
    }

    package func revoke(_ token: String) async {
        _ = try? await post("https://oauth2.googleapis.com/revoke", fields: ["token": token])
    }

    private struct OAuthError: Decodable { let error: String }

    private func post(_ endpoint: String, fields: [String: String]) async throws -> HTTPResult {
        guard let url = URL(string: endpoint) else { throw GoogleFailure.configuration }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = HTTPEncoding.form(fields)
        do { return try await http.send(request) }
        catch { throw NetworkFailure.mapped(error) }
    }
}
