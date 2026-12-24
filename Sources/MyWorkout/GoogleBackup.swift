#if os(iOS)
import Foundation
import UIKit
import Observation
import CryptoKit
import WorkoutCore

@MainActor
@Observable
final class GoogleBackupController {
    private(set) var configuration = GoogleConfig()
    var code: GoogleDeviceCode?
    var busy = false
    var status: String?
    var email: String?
    var restoreCandidate: TrainingLog?
    var restoreDate: String?
    var automatic = WorkoutPreferences.shared.bool(forKey: "google-automatic-backup") {
        didSet { WorkoutPreferences.shared.set(automatic, forKey: "google-automatic-backup") }
    }
    var lastBackup: Date? {
        get { WorkoutPreferences.shared.object(forKey: "google-last-backup") as? Date }
        set { WorkoutPreferences.shared.set(newValue, forKey: "google-last-backup") }
    }
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var backupTask: Task<Void, Never>?
    private var lastAttempt: Date? {
        get { WorkoutPreferences.shared.object(forKey: "google-last-attempt") as? Date }
        set { WorkoutPreferences.shared.set(newValue, forKey: "google-last-attempt") }
    }
    private var savedDigest: String? {
        get { WorkoutPreferences.shared.string(forKey: "google-backup-digest") }
        set { WorkoutPreferences.shared.set(newValue, forKey: "google-backup-digest") }
    }
    @ObservationIgnored private let http: any HTTPClient = URLSessionHTTPClient()
    @ObservationIgnored private let secrets = ProtectedSecrets.shared
    private var auth: GoogleAuthFlow {
        GoogleAuthFlow(http: http, clientID: configuration.clientID, clientSecret: configuration.clientSecret)
    }

    init() {
        email = try? ProtectedSecrets.shared.get("google.email")
        do {
            if let saved = try secrets.get("google.client-config") {
                configuration = try JSONDecoder().decode(GoogleConfig.self, from: Data(saved.utf8))
            }
        } catch { status = "Google credentials couldn’t be read. Open Google credentials to enter them again." }
    }

    var signedIn: Bool { (try? secrets.get("google.credentials")) != nil }

    func saveConfiguration(_ input: GoogleConfig) async throws {
        guard !busy else { throw FileFormatError.message("Wait for the current Google operation to finish.") }
        let updated = input.trimmed
        guard updated.isConfigured else {
            throw FileFormatError.message("Enter a Google OAuth client ID ending in .apps.googleusercontent.com and a client secret. Neither value can contain spaces.")
        }
        guard updated != configuration else { return }
        // Keep client credentials outside TrainingLog so exports and cloud backups exclude them.
        let encoded = try JSONEncoder().encode(updated)
        try secrets.set(String(decoding: encoded, as: UTF8.self), for: "google.client-config")
        await signOut()
        configuration = updated
        restoreCandidate = nil
        restoreDate = nil
        status = "Google credentials saved. Sign in to connect your account."
    }

    func signIn() {
        guard configuration.isConfigured, !busy else { return }
        signInTask?.cancel()
        busy = true
        status = nil
        signInTask = Task {
            defer { busy = false; code = nil }
            do {
                let device = try await auth.requestCode()
                guard let url = URL(string: device.verification_url), url.scheme == "https",
                      let host = url.host, host == "google.com" || host.hasSuffix(".google.com") else {
                    throw GoogleFailure.refused
                }
                code = device
                var interval = max(1, device.interval ?? 5)
                let expires = Date.now.addingTimeInterval(device.expires_in)
                while Date.now < expires {
                    try await Task.sleep(for: .seconds(interval))
                    try Task.checkCancellation()
                    switch try await auth.poll(device.device_code) {
                    case .pending: continue
                    case .slowDown: interval += 5
                    case let .success(tokens):
                        try store(tokens)
                        status = "Signed in."
                        return
                    }
                }
                throw GoogleFailure.expired
            } catch is CancellationError {
                status = "Sign-in was cancelled."
            } catch { status = readable(error) }
        }
    }

    func cancelSignIn() { signInTask?.cancel() }

    func signOut() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        signInTask?.cancel()
        backupTask?.cancel()
        automatic = false
        let refresh = try? loadTokens()?.refresh_token
        try? secrets.remove("google.credentials")
        try? secrets.remove("google.email")
        email = nil
        savedDigest = nil
        lastAttempt = nil
        lastBackup = nil
        status = "Signed out."
        if let refresh { await auth.revoke(refresh) }
    }

    @discardableResult
    func backUp(_ log: TrainingLog) async -> Bool {
        guard !busy, signedIn else { return false }
        busy = true
        lastAttempt = .now
        defer { busy = false }
        do {
            let data = try await Task.detached { try WorkoutFiles.json(log) }.value
            let found = try await findFile()
            if let file = found {
                _ = try await request("https://www.googleapis.com/upload/drive/v3/files/\(file.id)?uploadType=media",
                                      method: "PATCH", body: data, contentType: "application/json")
            } else {
                let boundary = "workout-" + UUID().uuidString
                let metadata = Data("{\"name\":\"myworkout-backup.json\",\"parents\":[\"appDataFolder\"]}".utf8)
                var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
                body.append(metadata)
                body.append(Data("\r\n--\(boundary)\r\nContent-Type: application/json\r\n\r\n".utf8))
                body.append(data)
                body.append(Data("\r\n--\(boundary)--\r\n".utf8))
                _ = try await request("https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart",
                                      method: "POST", body: body, contentType: "multipart/related; boundary=\(boundary)")
            }
            lastBackup = .now
            savedDigest = digest(data)
            status = "Backup saved."
            return true
        } catch is CancellationError { status = "Backup cancelled." }
        catch { status = "Last backup failed. " + readable(error) }
        return false
    }

    func setAutomatic(_ enabled: Bool, log: TrainingLog) {
        automatic = enabled
        if enabled { schedule(log) }
        else { backupTask?.cancel() }
    }

    func schedule(_ log: TrainingLog, inBackground: Bool = false) {
        guard automatic, signedIn else { return }
        backupTask?.cancel()
        backupTask = Task { [self] in
            var backgroundID: UIBackgroundTaskIdentifier = .invalid
            if inBackground {
                backgroundID = UIApplication.shared.beginBackgroundTask(withName: "Workout backup") { [weak self] in
                    Task { @MainActor in self?.backupTask?.cancel() }
                }
            }
            defer { if backgroundID != .invalid { UIApplication.shared.endBackgroundTask(backgroundID) } }
            do {
                let data = try await Task.detached { try WorkoutFiles.json(log) }.value
                guard digest(data) != savedDigest else { return }
                let remaining = max(0, 120 - (lastAttempt.map { Date.now.timeIntervalSince($0) } ?? 120))
                try await Task.sleep(for: .seconds(max(1, remaining)))
                try Task.checkCancellation()
                await backUp(log)
            } catch is CancellationError {
                return
            } catch {
                status = "Last backup failed. Couldn’t prepare the automatic backup. Try Back up now."
            }
        }
    }

    func prepareRestore() async {
        guard !busy, signedIn else { return }
        busy = true
        defer { busy = false }
        do {
            guard let file = try await findFile() else { status = "No backup found in this Google account."; return }
            let data = try await request("https://www.googleapis.com/drive/v3/files/\(file.id)?alt=media")
            let restored = try await Task.detached {
                var log = try JSONDecoder().decode(TrainingLog.self, from: data)
                try log.reconcileExerciseCatalog()
                guard log.isValid else { throw FileFormatError.message("The backup is invalid.") }
                return log
            }.value
            restoreDate = file.modifiedTime ?? "unknown date"
            restoreCandidate = restored
        } catch { status = readable(error) }
    }

    private struct DriveFile: Decodable {
        let id: String
        let modifiedTime: String?
        let size: String?
    }
    private struct FileList: Decodable { let files: [DriveFile] }

    private func findFile() async throws -> DriveFile? {
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        components.queryItems = [URLQueryItem(name: "spaces", value: "appDataFolder"),
                                 URLQueryItem(name: "q", value: "name='myworkout-backup.json' and trashed=false"),
                                 URLQueryItem(name: "fields", value: "files(id,modifiedTime,size)"),
                                 URLQueryItem(name: "orderBy", value: "modifiedTime desc")]
        let data = try await request(components.url!.absoluteString)
        return try JSONDecoder().decode(FileList.self, from: data).files.first
    }

    private func request(_ endpoint: String, method: String = "GET", body: Data? = nil,
                         contentType: String? = nil) async throws -> Data {
        guard let url = URL(string: endpoint) else { throw GoogleFailure.refused }
        for attempt in 0...1 {
            let token = try await accessToken(force: attempt == 1)
            var request = URLRequest(url: url, timeoutInterval: 60)
            request.httpMethod = method
            request.httpBody = body
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
            let response: HTTPResult
            do { response = try await http.send(request) }
            catch { throw NetworkFailure.mapped(error) }
            if response.status == 401 && attempt == 0 { continue }
            if response.status == 401 {
                try? secrets.remove("google.credentials")
                try? secrets.remove("google.email")
                email = nil
                throw GoogleFailure.signInExpired
            }
            guard (200...299).contains(response.status) else { throw GoogleFailure.refused }
            return response.data
        }
        throw GoogleFailure.signInExpired
    }

    private func accessToken(force: Bool) async throws -> String {
        guard let current = try loadTokens() else { throw GoogleFailure.signInExpired }
        if !force, (current.expiresAt?.timeIntervalSinceNow ?? 0) > 120 { return current.access_token }
        guard let refresh = current.refresh_token else { throw GoogleFailure.signInExpired }
        do {
            let updated = try await auth.refresh(refresh)
            try store(updated)
            return updated.access_token
        } catch GoogleFailure.signInExpired {
            try? secrets.remove("google.credentials")
            try? secrets.remove("google.email")
            email = nil
            throw GoogleFailure.signInExpired
        }
    }

    private func store(_ tokens: GoogleTokens) throws {
        let encoded = try JSONEncoder().encode(tokens)
        try secrets.set(String(decoding: encoded, as: UTF8.self), for: "google.credentials")
        if let jwt = tokens.id_token {
            let parts = jwt.split(separator: ".")
            if parts.count == 3 {
                var text = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
                text += String(repeating: "=", count: (4 - text.count % 4) % 4)
                if let data = Data(base64Encoded: text),
                   let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let address = payload["email"] as? String {
                    try secrets.set(address, for: "google.email")
                    email = address
                }
            }
        }
    }

    private func loadTokens() throws -> GoogleTokens? {
        guard let text = try secrets.get("google.credentials") else { return nil }
        return try JSONDecoder().decode(GoogleTokens.self, from: Data(text.utf8))
    }

    private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private func readable(_ error: any Error) -> String {
        if error is GoogleFailure { return error.localizedDescription }
        return NetworkFailure.mapped(error).localizedDescription
    }
}
#endif
