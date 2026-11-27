import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct PublicWorkoutVideoSearch: Sendable {
    let http: any HTTPClient

    func candidates(for exercise: String) async throws -> [WorkoutVideo] {
        var endpoint = URLComponents(string: "https://api.dailymotion.com/videos")!
        endpoint.queryItems = [
            .init(name: "search", value: exercise),
            .init(name: "fields", value: "title,url"),
            .init(name: "limit", value: "12"),
            .init(name: "family_filter", value: "true")
        ]
        let response = try await http.send(URLRequest(url: endpoint.url!, timeoutInterval: 10))
        guard response.status == 200 else {
            if response.status == 429 { throw NetworkFailure.limited }
            throw VideoSearchFailure.response
        }
        let results = try JSONDecoder().decode(Response.self, from: response.data)
        return results.list.prefix(12).compactMap { item in
            let host = URLComponents(string: item.url)?.host?.lowercased()
            guard host == "www.dailymotion.com" || host == "dailymotion.com",
                  let video = WorkoutVideo.platformLink(item.url), let url = video.url else { return nil }
            return .init(webURL: url, isReference: false, title: item.title)
        }
    }

    private struct Response: Decodable {
        struct Item: Decodable {
            var title: String
            var url: String
        }

        var list: [Item]
    }
}
