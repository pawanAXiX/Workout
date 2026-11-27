import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

package struct HTTPResult: Sendable {
    package let data: Data
    package let status: Int
    package init(data: Data, status: Int) { self.data = data; self.status = status }
}

package protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResult
}

package struct URLSessionHTTPClient: HTTPClient {
    package init() {}
    package func send(_ request: URLRequest) async throws -> HTTPResult {
        #if WORKOUT_TEST
        // The iPhone test target never calls real accounts or paid providers.
        throw NetworkFailure.offline
        #else
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw NetworkFailure.unreadable }
        guard data.count <= 50_000_000 else { throw NetworkFailure.unreadable }
        return HTTPResult(data: data, status: response.statusCode)
        #endif
    }
}

package enum NetworkFailure: LocalizedError, Sendable {
    case offline, timedOut, unauthorized, modelUnavailable, limited, server, unreadable, refused
    package var errorDescription: String? {
        switch self {
        case .offline: "You're offline."
        case .timedOut: "The request timed out."
        case .unauthorized: "The provider rejected the API key."
        case .modelUnavailable: "That model isn't available for this key."
        case .limited: "Rate limit reached. Wait a moment and retry."
        case .server: "The provider had a problem. Retry."
        case .unreadable: "The reply couldn't be read."
        case .refused: "The request was refused."
        }
    }

    package static func mapped(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        if let url = error as? URLError {
            if url.code == .notConnectedToInternet || url.code == .networkConnectionLost { return NetworkFailure.offline }
            if url.code == .timedOut { return NetworkFailure.timedOut }
            if url.code == .cancelled { return CancellationError() }
        }
        return error as? NetworkFailure ?? NetworkFailure.unreadable
    }
}

package enum HTTPEncoding {
    package static func form(_ fields: [String: String]) -> Data {
        let permitted = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let text = fields.keys.sorted().map { key in
            let value = fields[key] ?? ""
            return (key.addingPercentEncoding(withAllowedCharacters: permitted) ?? "")
                + "=" + (value.addingPercentEncoding(withAllowedCharacters: permitted) ?? "")
        }.joined(separator: "&")
        return Data(text.utf8)
    }
}
