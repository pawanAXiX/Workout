import CoreFoundation
import Foundation

enum CoachToolCallID: Encodable, Sendable {
    case string(String)
    case integer(Int64)

    init?(_ raw: Any?) {
        if let string = raw as? String, !string.isEmpty, string.count <= 128 {
            self = .string(string)
        } else if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let integer = Int64(number.stringValue) {
            self = .integer(integer)
        } else { return nil }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        }
    }
}

package enum CoachToolExchange {
    package struct Request: Sendable {
        let action: CoachAction
        let id: CoachToolCallID
    }

    private struct Result: Encodable {
        let jsonrpc = "2.0"
        let id: CoachToolCallID
        let result: Content

        struct Content: Encodable {
            let content: [Text]
            let isError: Bool
        }

        struct Text: Encodable {
            let type = "text"
            let text: String
        }
    }

    package static func results(for requests: [Request], log: TrainingLog, workspace:CoachWorkspace? = nil,
                                runtime:CoachAppRuntime? = nil, conversationID:UUID? = nil) -> String {
        var remainingBytes = 120_000
        let responses = requests.map { request -> Result in
            do {
                let text = try LocalCoachTools.read(request.action, from: log,workspace:workspace,runtime:runtime,conversationID:conversationID)
                let bytes = text.utf8.count
                guard bytes <= remainingBytes else {
                    throw FileFormatError.message("This selection is too large for one lookup. Request a narrower range.")
                }
                remainingBytes -= bytes
                return Result(id: request.id, result: .init(content: [.init(text: text)], isError: false))
            } catch {
                return Result(id: request.id, result: .init(content: [.init(text: error.localizedDescription)], isError: true))
            }
        }
        guard let data = try? JSONEncoder().encode(responses) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    @MainActor
    package static func respond(system: String, turns: [ChatTurn],
                                send: (String, [ChatTurn]) async throws -> String,
                                read: ([Request]) async -> String) async throws -> CoachMessage {
        var transcript = turns
        var candidate: (actions: [CoachAction], complete: Bool?)?
        var guidance = system

        for round in 0...3 {
            let reply: String
            do {
                try Task.checkCancellation()
                reply = try await send(guidance, transcript)
                try Task.checkCancellation()
            } catch {
                try Task.checkCancellation()
                guard let candidate else { throw error }
                var partial = CoachMessage(role: .assistant, text: "The data lookup could not finish. The prepared actions are below.")
                partial.carriedActions = candidate.actions
                partial.carriedSequenceComplete = candidate.complete
                return partial
            }

            let controls = CoachActionProtocol.parse(reply).controls
            let actions = controls?.actions ?? []
            let writes = actions.filter { !$0.kind.isReadOnly }
            let reads = actions.enumerated().compactMap { index, action -> Request? in
                guard action.kind.isReadOnly else { return nil }
                let id = controls?.callIDs?[index] ?? .string("local-\(round + 1)-\(index + 1)")
                return Request(action: action, id: id)
            }
            if !writes.isEmpty { candidate = (writes, controls?.completeActionSequence) }

            if reads.isEmpty || round == 3 {
                var message = CoachMessage(role: .assistant, text: reply)
                if let candidate, !reads.isEmpty || writes.isEmpty {
                    message.carriedActions = candidate.actions
                    message.carriedSequenceComplete = candidate.complete
                }
                return message
            }

            let output = await read(reads)
            try Task.checkCancellation()
            transcript += [
                .init(role: .assistant, text: reply),
                .init(role: .user, text: "[App read-only tool results, round \(round + 1)]\n" + output)
            ]
            guidance = system + """

            Use these completed read-only results to answer the original request. Include any still-requested navigation or write calls.
            """ + (round == 2 ? " Finish this turn using the results already available. The app will not run further read calls for this request." : "")
        }

        throw FileFormatError.message("The app could not complete the tool exchange.")
    }
}
