import Foundation

extension CoachMessage {
    package mutating func bindProposal(to program: Program) {
        proposalProgramID = program.id
        proposalProgramRevision = program.record.updatedAt
    }

    package func programForProposal(in log: TrainingLog) throws -> Program {
        let current = log.program
        if let expected = proposalProgramID ?? actionProgramID, expected != current.id {
            throw FileFormatError.message("Switch back to the program this suggestion was prepared for.")
        }
        if let revision = proposalProgramRevision ?? actionProgramRevisions?[current.id], revision != current.record.updatedAt {
            throw FileFormatError.message("The program changed after this suggestion was prepared. Ask Coach to update it.")
        }
        return current
    }
}

extension CoachWorkspace {
    package func replyForConversion(originID:UUID, selector:UUID?) throws -> CoachMessage {
        guard let chat = conversations.first(where:{$0.messages.contains {$0.id == originID}}),
              let reply = chat.messages.last(where: { candidate in
                  candidate.id != originID && candidate.canConvert && (selector == nil || candidate.id == selector)
              }) else { throw FileFormatError.message("Choose an earlier training-advice reply in this chat to prepare as program changes.") }
        return reply
    }

    package func proposalMessage(originID: UUID, selector: UUID?) throws -> CoachMessage {
        guard let chat = conversations.first(where: { $0.messages.contains { $0.id == originID } }),
              let selected = chat.messages.reversed().first(where: {
                  (selector == nil || $0.id == selector) && $0.proposal != nil
                    && $0.proposalStatus != "applied" && $0.proposalStatus != "dismissed"
              }) else { throw FileFormatError.message("This chat has no pending program suggestion that matches.") }
        return selected
    }

    package mutating func applyProposal(messageID: UUID, to log: inout TrainingLog, now: Date = .now) throws {
        guard log.active == nil else { throw FileFormatError.message("Finish or discard the current workout first.") }
        var message = try proposalMessage(originID: messageID, selector: messageID)
        guard let proposal = message.proposal else { throw FileFormatError.message("This program suggestion is no longer available.") }
        let original = try message.programForProposal(in: log)
        let edited = try ProgramChanges.applying(proposal, to: original)
        log.saveProgram(edited, on: now)
        lastProgramSnapshot = original
        lastAppliedMessageID = message.id
        lastAppliedProgramRevision = log.program.record.updatedAt
        message.changeReceipt = CoachChangeReceipt(before: original, after: edited, reason: proposal.reason, date: now)
        message.proposalStatus = "applied"
        updateMessage(message)
    }

    package mutating func dismissProposal(messageID: UUID) throws {
        var message = try proposalMessage(originID: messageID, selector: messageID)
        message.proposalStatus = "dismissed"
        updateMessage(message)
    }

    package mutating func undoProposal(in log: inout TrainingLog, now: Date = .now) throws {
        guard log.active == nil else { throw FileFormatError.message("Finish or discard the current workout first.") }
        guard let snapshot = lastProgramSnapshot else { throw FileFormatError.message("There is no applied suggestion to undo.") }
        guard snapshot.id == log.program.id else { throw FileFormatError.message("Switch to the changed program to undo.") }
        guard lastAppliedProgramRevision == log.program.record.updatedAt else {
            throw FileFormatError.message("This program has been edited since the suggestion was applied.")
        }
        log.saveProgram(snapshot, on: now)
        if let id = lastAppliedMessageID,
           var message = conversations.lazy.flatMap(\.messages).first(where: { $0.id == id }) {
            message.proposalStatus = "dismissed"
            message.proposalUndone = true
            updateMessage(message)
        }
        lastProgramSnapshot = nil
        lastAppliedMessageID = nil
        lastAppliedProgramRevision = nil
    }

    package func replyToCopy(originID: UUID, selector: UUID?) throws -> String {
        guard let chat = conversations.first(where: { $0.messages.contains { $0.id == originID } }),
              let reply = chat.messages.reversed().first(where: { reply in
                  reply.role == .assistant && reply.isError != true
                    && (selector.map { reply.id == $0 } ?? (reply.id != originID))
              }),
              !reply.displayText.isEmpty else { throw FileFormatError.message("Choose a Coach reply in this chat to copy.") }
        return reply.displayText
    }
}
