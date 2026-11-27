import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import WorkoutCore

private struct StubYouTubeSearch: HTTPClient {
    let response: HTTPResult

    func send(_ request: URLRequest) async throws -> HTTPResult {
        let url = try #require(request.url)
        #expect(url.host == "www.googleapis.com")
        #expect(url.path == "/youtube/v3/search")
        #expect(request.value(forHTTPHeaderField: "X-Goog-Api-Key") == "test-key")
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.contains(URLQueryItem(name: "type", value: "video")))
        #expect(query.contains(URLQueryItem(name: "videoEmbeddable", value: "true")))
        #expect(query.contains(URLQueryItem(name: "q", value: "Single-arm Landmine Press exercise form tutorial")))
        #expect(!query.contains { $0.name == "key" })
        return response
    }
}

@Test func youtubeSearchUsesEmbeddableVideoResultsAndHandlesQuota() async throws {
    let exercise = "Single-arm Landmine Press"
    let json = """
    {"items":[
      {"id":{"videoId":"AbCd0123_-Z"},"snippet":{"title":"Single Arm Landmine Press Tutorial","channelTitle":"Test Channel"}},
      {"id":{"videoId":"invalid"},"snippet":{"title":"Invalid","channelTitle":"Test Channel"}}
    ]}
    """
    let success = YouTubeVideoSearch(key: "test-key", http: StubYouTubeSearch(response: HTTPResult(data: Data(json.utf8), status: 200)))
    let results = try await success.search(exercise)
    #expect(results.map(\.videoID) == ["AbCd0123_-Z"])
    let quota = Data(#"{"error":{"errors":[{"reason":"quotaExceeded"}]}}"#.utf8)
    let limited = YouTubeVideoSearch(key: "test-key", http: StubYouTubeSearch(response: HTTPResult(data: quota, status: 403)))
    do {
        _ = try await limited.search(exercise)
        Issue.record("Expected YouTube quota error")
    } catch VideoSearchFailure.quota {}
}

private struct StubYouTubeEmbed: HTTPClient {
    let response: HTTPResult

    func send(_ request: URLRequest) async throws -> HTTPResult {
        let url = try #require(request.url)
        #expect(url.host == "www.youtube.com")
        #expect(url.path == "/oembed")
        #expect(request.value(forHTTPHeaderField: "X-Goog-Api-Key") == nil)
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.contains(URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=AbCd0123_-Z")))
        return response
    }
}

@Test func workoutVideoDirectSourceAsksAIAndChecksEmbedWithoutKey() async throws {
    let exercise = "Half-kneeling Landmine Press"
    let data = Data(#"{"type":"video","title":"Half-kneeling Landmine Press Tutorial"}"#.utf8)
    let service = WorkoutVideoLookup(source: .askAI, youtubeKey: nil,
                                     http: StubYouTubeEmbed(response: .init(data: data, status: 200)))
    let guide = try await service.find(exercise) { instructions, input in
        #expect(instructions.contains("direct HTTPS YouTube, Vimeo, or Dailymotion"))
        let fields = try JSONDecoder().decode([String: String].self, from: Data(input.utf8))
        #expect(fields == ["exercise": exercise])
        return "[Guide](https://youtu.be/AbCd0123_-Z?t=30)"
    }
    #expect(guide?.videoID == "AbCd0123_-Z")

    let unavailable = WorkoutVideoLookup(source: .askAI, youtubeKey: nil,
                                         http: StubYouTubeEmbed(response: .init(data: Data(), status: 404)))
    let missing = try await unavailable.find(exercise) { _, _ in "https://youtu.be/AbCd0123_-Z" }
    #expect(missing == nil)
    #expect(WorkoutVideoLookup.directVideo(from: "NONE") == nil)
    #expect(WorkoutVideoLookup.directVideo(from: "https://youtube.com/results?search_query=press") == nil)
    #expect(WorkoutVideoLookup.directVideo(from: "https://youtu.be/AbCd0123_-Z https://youtu.be/AwCd0123_-Z") == nil)
}

@Test func workoutVideoSearchSourceProvidesCandidatesToAI() async throws {
    let data = Data(#"{"items":[{"id":{"videoId":"AbCd0123_-Z"},"snippet":{"title":"Tutorial","channelTitle":"Test Channel"}}]}"#.utf8)
    let service = WorkoutVideoLookup(source: .youtubeSearch, youtubeKey: "test-key",
                                     http: StubYouTubeSearch(response: .init(data: data, status: 200)))
    let guide = try await service.find("Single-arm Landmine Press") { instructions, input in
        #expect(instructions.contains("candidate videoID"))
        #expect(input.contains("AbCd0123_-Z"))
        return "AbCd0123_-Z"
    }
    #expect(guide?.videoID == "AbCd0123_-Z")
}

private struct StubBroadWebSearch: HTTPClient {
    func send(_ request: URLRequest) async throws -> HTTPResult {
        let url = try #require(request.url)
        #expect(url.host == "api.search.brave.com")
        #expect(request.value(forHTTPHeaderField: "X-Subscription-Token") == "test-brave-key")
        #expect(url.query?.contains("test-brave-key") == false)
        let body: String
        switch url.path {
        case "/res/v1/web/search":
            body = """
            {"web":{"results":[]},"discussions":{"results":[
              {"url":"https://www.reddit.com/r/Fitness/comments/abc/","title":"Technique discussion",
               "description":"Here is the video tutorial: https://youtu.be/AbCd0123_-Z"},
              {"url":"https://community.example.com/tutorial","title":"Video guide in the first post"}
            ]}}
            """
        case "/res/v1/videos/search":
            body = #"{"results":[{"url":"https://vimeo.com/123456789","title":"Landmine press demonstration"}]}"#
        default:
            Issue.record("Unexpected web search endpoint")
            body = "{}"
        }
        return .init(data: Data(body.utf8), status: 200)
    }
}

@Test func broadWebLookupOffersVideosAndDiscussionsToAI() async throws {
    let lookup = WorkoutVideoLookup(source: .webSearch, youtubeKey: nil, webKey: "test-brave-key",
                                    match: .broad, http: StubBroadWebSearch())
    let guide = try await lookup.find("Single-arm Landmine Press") { instructions, input in
        #expect(instructions.contains("Accept a close technique guide"))
        #expect(input.contains("vimeo.com"))
        #expect(input.contains("AbCd0123_-Z"))
        #expect(input.contains("www.reddit.com"))
        #expect(input.contains("community.example.com"))
        return "3"
    }
    #expect(guide?.isReference == true)
    #expect(guide?.url?.host == "www.reddit.com")
    let roundTrip = try JSONDecoder().decode(WorkoutVideo.self, from: JSONEncoder().encode(guide))
    #expect(roundTrip.url == guide?.url)
    #expect(WorkoutVideo.platformLink("https://www.dailymotion.com/video/x123")?.url != nil)
    #expect(WorkoutVideo.publicWebURL("https://vimeo.com@evil.example:8080/video") == nil)
}

@Test func directLookupTriesAnotherCandidateWhenFirstIsUnavailable() async throws {
    struct EmbedRetry: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            let url = try #require(request.url)
            if url.host == "www.youtube.com" { return .init(data: Data(), status: 404) }
            #expect(url.host == "vimeo.com")
            return .init(data: Data(#"{"type":"video","title":"Half-kneeling Landmine Press Technique tutorial"}"#.utf8), status: 200)
        }
    }
    let lookup = WorkoutVideoLookup(source: .askAI, youtubeKey: nil, match: .exact, http: EmbedRetry())
    let result = try await lookup.find("Half-kneeling Landmine Press") { prompt, _ in
        #expect(prompt.contains("Reject uncertain matches"))
        return "https://youtu.be/AbCd0123_-Z\nhttps://vimeo.com/123456789"
    }
    #expect(result?.url?.host == "vimeo.com")
}

@Test func coachVideoPanelExtractsStructuredAndLegacyLinks() throws {
    let reply = CoachMessage(role: .assistant, text: """
    **Single-arm Landmine Press** alternatives:
    - [First](https://youtu.be/AbCd0123_-Z)
    - [Second](https://vimeo.com/123456789)
    ```myworkout-videos
    [{"exercise":"Single-arm Landmine Press","title":"First","url":"https://www.youtube.com/watch?v=AbCd0123_-Z"},
     {"exercise":"Single-arm Landmine Press","title":"Discussion","url":"https://www.reddit.com/r/Fitness/comments/xyz/"},
     {"exercise":"Single-arm Landmine Press","title":"Search","url":"https://www.youtube.com/results?search_query=lift"}]
    ```
    """)
    #expect(reply.videoResults.count == 3)
    #expect(reply.videoResults.first?.exercise == "Single-arm Landmine Press")
    #expect(reply.videoResults.contains { $0.video.url?.host == "vimeo.com" })
    #expect(reply.videoResults.contains { $0.video.isReference == true && $0.video.url?.host == "www.reddit.com" })
    #expect(!reply.displayText.contains("myworkout-videos"))
    #expect(reply.displayText.contains("https://vimeo.com"))
    #expect(CoachMessage(role: .user, text: reply.text).videoResults.isEmpty)

    let decoded = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(reply))
    #expect(decoded.videoResults.map(\.id) == reply.videoResults.map(\.id))
}

@Test func coachVideoBulkUpdateResolvesDistinctExercisesAndPreservesOtherGuides() throws {
    var log = TrainingLog()
    let names = log.videoExerciseNames
    #expect(CoachVideoResults.match("Guide for Bulgarian Split Squat", to: names) == "Bulgarian Split Squat")
    #expect(CoachVideoResults.match("Flat Barbell Bench Press and Bulgarian Split Squat", to: names) == nil)
    #expect(CoachVideoResults.match("Bulgarian Split Squat", to: ["Split Squat", "Bulgarian Split Squat"]) == "Bulgarian Split Squat")
    #expect(CoachVideoResults.match("This guide https://example.com/Bulgarian-Split-Squat", to: names) == nil)

    let a = try #require(WorkoutVideo.fromLink("https://youtu.be/AbCd0123_-Z"))
    let b = try #require(WorkoutVideo.fromLink("https://youtu.be/AwCd0123_-Z"))
    log.setVideo(a, for: "Leg Press")
    let updates = [("Bulgarian Split Squat", a), ("Bulgarian Split Squat", b), ("Flat Barbell Bench Press", b), ("Unknown lift", a)]
    #expect(CoachVideoResults.apply(updates, to: &log) == 2)
    #expect(log.video(for: "Bulgarian Split Squat")?.url == a.url)
    #expect(log.video(for: "Flat Barbell Bench Press")?.url == b.url)
    #expect(log.video(for: "Leg Press")?.url == a.url)
    #expect(CoachVideoResults.apply(updates, to: &log) == 0)
}

@Test func openAIGuideLookupUsesCitationsFromCompletedWebSearch() async throws {
    struct Search: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            #expect(request.url?.path == "/v1/responses")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-provider-key")
            let payload = try #require(request.httpBody)
            let body = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
            #expect(body["tool_choice"] as? String == "required")
            #expect(body["store"] as? Bool == false)
            #expect((body["input"] as? String)?.contains("Bulgarian Split Squat") == true)
            let response = """
            {"output":[{"type":"web_search_call","status":"completed"},
              {"type":"message","content":[{"type":"output_text","text":"https://youtu.be/Fake1234_-Z",
                "annotations":[{"type":"url_citation","url":"https://youtu.be/AbCd0123_-Z","title":"Bulgarian Split Squat"}]}]}]}
            """
            return .init(data: Data(response.utf8), status: 200)
        }
    }
    var provider = AIProvider(name: "OpenAI", kind: .openai)
    provider.model = "test-model"
    let client = AIClient(provider: provider, key: "test-provider-key", http: Search())
    let results = try await client.searchGuideSources("Bulgarian Split Squat", match: .balanced)
    #expect(results.map(\.videoID) == ["AbCd0123_-Z"])
}

@Test func webSearchSurvivesFailedVideoIndexAndUsesWorkingGuide() async throws {
    struct MixedWeb: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            switch request.url?.path {
            case "/res/v1/videos/search": return .init(data: Data(), status: 429)
            case "/res/v1/web/search":
                let body = """
                {"web":{"results":[
                 {"url":"https://youtu.be/AbCd0123_-Z","title":"Bulgarian Split Squat Tutorial"},
                 {"url":"https://community.example.com/split-squat","title":"Bulgarian Split Squat Tutorial Video"}
                ]}}
                """
                return .init(data: Data(body.utf8), status: 200)
            case "/oembed": return .init(data: Data(), status: 404)
            default:
                Issue.record("Unexpected request")
                return .init(data: Data(), status: 500)
            }
        }
    }
    let lookup = WorkoutVideoLookup(source: .webSearch, youtubeKey: nil, webKey: "test-brave-key", http: MixedWeb())
    let results = try await lookup.findGuides("Bulgarian Split Squat", ask: { _, _ in "1, 2" })
    #expect(results.count == 1)
    #expect(results.first?.url?.host == "community.example.com")
}

@Test func newCoachRepliesKeepOnlyVerifiedGuideResults() {
    var reply = CoachMessage(role: .assistant, text: "Guide video: https://youtu.be/Fake1234_-Z")
    reply.usesVerifiedGuideResults = true
    #expect(reply.videoResults.isEmpty)
    reply.foundVideos = [.init(video: .init(videoID: "AbCd0123_-Z"), exercise: "Bulgarian Split Squat")]
    #expect(reply.videoResults.map(\.video.videoID) == ["AbCd0123_-Z"])
}

@Test func explicitGuideCommandsResolveKnownSelectionsWithoutAModelReply() throws {
    let log = TrainingLog()
    let single = try #require(CoachAction.guideCommand("Find a guide for Bulgarian Split Squat", in: log))
    #expect(single.exercises == ["Bulgarian Split Squat"])
    let mixed = try #require(CoachAction.guideCommand(
        "Find only missing guides for Push A and Bulgarian Split Squat at Very Low confidence.", in: log
    ))
    #expect(mixed.workouts == ["Push A"])
    #expect(mixed.exercises == ["Bulgarian Split Squat"])
    #expect(mixed.videoScope == .missing)
    #expect(mixed.videoMatch == .veryLow)
    let decoded = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(CoachMessage.guideSearch(mixed)))
    #expect(decoded.controls?.actions?.first?.videoMatch == .veryLow)
    #expect(decoded.videoResults.isEmpty)

    let all = try #require(CoachAction.guideCommand("Sync guides for every exercise", in: log))
    #expect(all.videoScope == .all)
    #expect(all.exercises == nil && all.workouts == nil)
    #expect(try WorkoutVideoScope.all.exercises(in: log, workouts: [], lifts: []) == log.videoExerciseNames)
    #expect(CoachAction.guideCommand("Find videos for Push A and log today's workout", in: log) == nil)
    #expect(CoachAction.guideCommand("Find videos", in: log) == nil)
}

@Test func youtubeSearchWorksWithOnlyTheSearchKey() async throws {
    let data = Data(#"{"items":[{"id":{"videoId":"AbCd0123_-Z"},"snippet":{"title":"Single-arm Landmine Press Tutorial","channelTitle":"Test Channel"}},{"id":{"videoId":"AwCd0123_-Z"},"snippet":{"title":"Arm Workout","channelTitle":"Another Channel"}}]}"#.utf8)
    let service = WorkoutVideoLookup(source: .askAI, youtubeKey: "test-key",
                                     http: StubYouTubeSearch(response: .init(data: data, status: 200)))
    let results = try await service.findGuides("Single-arm Landmine Press")
    #expect(results.map(\.videoID) == ["AbCd0123_-Z"])
}

@Test func openRouterGuideLookupUsesOnlySearchAnnotations() async throws {
    struct Search: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            #expect(request.url?.host == "openrouter.ai")
            #expect(request.url?.path == "/api/v1/chat/completions")
            let payload = try #require(request.httpBody)
            let body = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
            let tools = try #require(body["tools"] as? [[String: Any]])
            #expect(tools.first?["type"] as? String == "openrouter:web_search")
            let response = """
            {"choices":[{"message":{"content":"https://youtu.be/Fake1234_-Z","annotations":[
              {"type":"url_citation","url_citation":{"url":"https://youtu.be/AbCd0123_-Z","title":"Bulgarian Split Squat"}},
              {"type":"url_citation","url_citation":{"url":"https://www.youtube.com/results?search_query=squat","title":"Search results"}}
            ]}}]}
            """
            return .init(data: Data(response.utf8), status: 200)
        }
    }
    var provider = AIProvider(name: "OpenRouter", kind: .openaiCompatible)
    provider.baseURL = "https://openrouter.ai/api/v1"
    provider.model = "test-model"
    let client = AIClient(provider: provider, key: "test-key", http: Search())
    #expect(client.supportsGuideWebSearch)
    let results = try await client.searchGuideSources("Bulgarian Split Squat", match: .balanced)
    #expect(results.map(\.videoID) == ["AbCd0123_-Z"])
}

@Test func batchFallsBackAfterQuotaWithoutRepeatingExhaustedSearch() async throws {
    actor Quota: HTTPClient {
        var attempts = 0
        func send(_ request: URLRequest) async throws -> HTTPResult {
            #expect(request.url?.host == "www.googleapis.com")
            attempts += 1
            return .init(data: Data(#"{"error":{"errors":[{"reason":"quotaExceeded"}]}}"#.utf8), status: 403)
        }
    }
    let http = Quota()
    let lookup = WorkoutVideoLookup(source: .youtubeSearch, youtubeKey: "test-key", http: http)
    var batch = WorkoutVideoLookup.BatchState()
    let library = ["Dumbbell Row", "Bulgarian Split Squat", "Dumbbell Bench Press"]
    let source = try #require(URL(string: "https://fitness.example.com/guide"))
    for exercise in library {
        let results = try await lookup.findGuides(exercise, batch: &batch, searchWithProvider: { name, _ in
            [.init(webURL: source, isReference: true, title: name)]
        })
        #expect(results.first?.title == exercise)
    }
    #expect(await http.attempts == 1)

    var retry = WorkoutVideoLookup.BatchState()
    let results = try await lookup.findGuides(library[0], batch: &retry, searchWithProvider: { name, _ in
        [.init(webURL: source, isReference: true, title: name)]
    })
    #expect(results.first?.title == library[0])
    #expect(await http.attempts == 2)
}

@Test func aSharedGuideRemainsAssignableToEveryExerciseItMatches() throws {
    let video = try #require(WorkoutVideo.fromLink("https://youtu.be/AbCd0123_-Z"))
    let names = ["Bulgarian Split Squat", "Flat Barbell Bench Press"]
    let matches = CoachVideoResults.merge(names.map { .init(video: video, exercise: $0) })
    #expect(matches.map(\.exercise) == names)
    var log = TrainingLog()
    let count = CoachVideoResults.apply(matches.compactMap { result in
        result.exercise.map { ($0, result.video) }
    }, to: &log)
    #expect(count == 2)
    #expect(names.allSatisfy { log.video(for: $0)?.url == video.url })
}

@Test func builtInGuideLibraryCoversThePlanAndChecksLinksWithoutAnAPIKey() async throws {
    let exercises = TrainingLog().videoExerciseNames
    #expect(exercises.count == 34)
    #expect(exercises.allSatisfy { WorkoutGuideCatalog.video(for: $0)?.url != nil })
    #expect(WorkoutGuideCatalog.video(for: "Wide-grip T-Bar Row") == nil)

    struct PublicEmbed: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            let url = try #require(request.url)
            #expect(url.host == "www.youtube.com")
            #expect(url.path == "/oembed")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(query.contains(.init(name: "url", value: "https://www.youtube.com/watch?v=KFl3Re5UbPo")))
            return .init(data: Data(#"{"type":"video","title":"How To: Low To High Cable Fly"}"#.utf8), status: 200)
        }
    }
    let service = WorkoutVideoLookup(source: .askAI, youtubeKey: nil, match: .exact, http: PublicEmbed())
    let result = try await service.findGuides("Cable Low-to-High Fly")
    #expect(result.map(\.videoID) == ["KFl3Re5UbPo"])
}

@Test func coachKeepsAllLiftTargetsWhenTheModelSplitsTheSearch() throws {
    var message = CoachMessage(role: .assistant, text: """
    ```myworkout-tools
    {"actions":[
      {"kind":"syncWorkoutVideo","exercise":"Bulgarian Split Squat","videoScope":"missing"},
      {"kind":"syncWorkoutVideo","workouts":["Push A"],"videoScope":"missing"},
      {"kind":"openScreen","screen":"coachVideos"}
    ]}
    ```
    """)
    message.combineGuideSearches()
    let actions = try #require(message.controls?.actions)
    #expect(actions.map(\.kind) == [.syncWorkoutVideo, .openScreen])
    let search = try #require(actions.first)
    #expect(search.exercises == ["Bulgarian Split Squat"])
    #expect(search.workouts == ["Push A"])
    #expect(search.videoScope == .missing)

    var distinct = CoachMessage(role: .assistant, text: """
    ```myworkout-tools
    {"actions":[
      {"kind":"syncWorkoutVideo","exercise":"Bulgarian Split Squat","videoMatch":"exact"},
      {"kind":"syncWorkoutVideo","exercise":"Barbell Squat","videoMatch":"veryLow"}
    ]}
    ```
    """)
    distinct.combineGuideSearches()
    #expect(distinct.controls?.actions?.map(\.videoMatch) == [.exact, .veryLow])
    #expect(CoachAction.guideCommand("Show me a form video for Barbell Squat", in: TrainingLog())?.exercises == ["Barbell Squat"])
}

@Test func publicIndexFindsAnUnlistedExerciseAndRejectsUnrelatedResults() async throws {
    let log = TrainingLog()
    let search = try #require(CoachAction.guideCommand("Show me a form video for Zottman Curl", in: log))
    #expect(search.exercise == "Zottman Curl")
    #expect(CoachAction.guideCommand("Find a video for my next workout", in: log) == nil)

    struct PublicIndex: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            let url = try #require(request.url)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            if url.host == "api.dailymotion.com" {
                #expect(url.path == "/videos")
                #expect(url.query?.contains("family_filter=true") == true)
                let body = """
                {"list":[{"title":"Cable Curl","url":"https://www.dailymotion.com/video/xwrong"},
                {"title":"Zottman Curls","url":"https://www.dailymotion.com/video/x8a60fv"}]}
                """
                return .init(data: Data(body.utf8), status: 200)
            }
            #expect(url.host == "www.dailymotion.com")
            #expect(url.path == "/services/oembed")
            #expect(url.query?.contains("x8a60fv") == true)
            return .init(data: Data(#"{"type":"video","title":"Zottman Curls"}"#.utf8), status: 200)
        }
    }
    let lookup = WorkoutVideoLookup(source: .askAI, youtubeKey: nil, http: PublicIndex(), usePublicVideoIndex: true)
    let results = try await lookup.findGuides("Zottman Curl")
    #expect(results.map { $0.url?.path } == ["/video/x8a60fv"])
}

@Test func keyFreeGuideSearchBroadensOnlyWhenRequested() async throws {
    struct PublicIndex: HTTPClient {
        func send(_ request: URLRequest) async throws -> HTTPResult {
            let url = try #require(request.url)
            if url.host == "api.dailymotion.com" {
                let body = """
                {"list":[{"title":"Kneeling Dumbbell Shoulder Press","url":"https://www.dailymotion.com/video/xwrong"},
                  {"title":"Landmine Press","url":"https://www.dailymotion.com/video/xrelated"}]}
                """
                return .init(data: Data(body.utf8), status: 200)
            }
            #expect(url.query?.contains("xrelated") == true)
            return .init(data: Data(#"{"type":"video","title":"Landmine Press"}"#.utf8), status: 200)
        }
    }
    let exercise = "Half-kneeling Landmine Press"
    let exact = WorkoutVideoLookup(source: .askAI, youtubeKey: nil, match: .exact,
                                   http: PublicIndex(), usePublicVideoIndex: true)
    let broad = WorkoutVideoLookup(source: .askAI, youtubeKey: nil, match: .broad,
                                   http: PublicIndex(), usePublicVideoIndex: true)
    #expect(try await exact.findGuides(exercise).isEmpty)
    #expect(try await broad.findGuides(exercise).map { $0.url?.path } == ["/video/xrelated"])

    let neutral = WorkoutGuideRelevance("Neutral-Grip Lat Pulldown")
    #expect(neutral.rank("Overhand Lat Pulldown", maximum: .exact) == nil)
    #expect(neutral.rank("Overhand Lat Pulldown", maximum: .veryLow) == 2)
    #expect(neutral.rank("Neutral Grip Lat Pull-Down", maximum: .exact) == 0)
    let cable = WorkoutGuideRelevance("Cable Y Raise")
    #expect(cable.rank("Cable Front Raise", maximum: .veryLow) == nil)
}

@Test func collapsingChatActionsPreservesPendingChangesAndReceipts() throws {
    var message = CoachMessage(role: .assistant, text: """
    ```myworkout-tools
    {"actions":[{"kind":"logNutrition","label":"Lunch","kcal":600}]}
    ```
    """)
    message.appActionsCollapsed = true
    message.actionResults = [0: "Logged Lunch."]
    let reloaded = try JSONDecoder().decode(CoachMessage.self, from: JSONEncoder().encode(message))
    #expect(reloaded.appActionsCollapsed == true)
    #expect(reloaded.controls?.actions?.first?.kind == .logNutrition)
    #expect(reloaded.actionResults?[0] == "Logged Lunch.")
}

@Test func guideRetryRestoresOnlyUnmatchedAndUnfinishedExercisesAfterRestart() throws {
    var checkpoint = WorkoutGuideRetry(scope: .all, exercises: [
        "Barbell Squat", "Zottman Curl", "barbell-squat", "Cable Crunch", "Kettlebell Windmill"
    ])
    checkpoint.markComplete("barbell squat")
    checkpoint.markComplete("Cable Crunch")
    let restored = try JSONDecoder().decode(WorkoutGuideRetry.self, from: JSONEncoder().encode(checkpoint))
    #expect(restored.scope == .all)
    #expect(restored.exercises == ["Zottman Curl", "Kettlebell Windmill"])
    var resumed = restored
    resumed.markComplete("Zottman Curl")
    resumed.markComplete("Kettlebell Windmill")
    #expect(resumed.exercises.isEmpty)
}
