#if os(iOS)
import Foundation
import UIKit
import WorkoutCore

extension WorkoutStore {
    func performCoachWorkspaceAction(_ action: CoachAction, message: CoachMessage, index: Int) throws -> String? {
        let result: String
        var removedChat: UUID?
        var stopVideoAfterSave = false
        var updatedLog: TrainingLog?
        var clipboardText: String?
        var guideRetry:CoachGuideRetryPlan?
        var workspace = coachWorkspace

        switch action.kind {
        case .applyCoachProposal, .dismissCoachProposal:
            let selected = try workspace.proposalMessage(originID: message.id, selector: action.entryID)
            if action.kind == .applyCoachProposal {
                var draft = log
                try workspace.applyProposal(messageID: selected.id, to: &draft)
                updatedLog = draft
                result = "Applied the suggestion to future workouts."
            } else {
                try workspace.dismissProposal(messageID: selected.id)
                result = "Dismissed the program suggestion."
            }
        case .undoCoachProposal:
            var draft = log
            try workspace.undoProposal(in: &draft)
            updatedLog = draft
            result = "Undid the last applied program suggestion."
        case .copyCoachReply:
            clipboardText = try workspace.replyToCopy(originID: message.id, selector: action.entryID)
            result = "Copied the Coach reply."
        case .renameCoachChat:
            let chat = try workspace.conversation(action)
            try workspace.renameConversation(chat.id, title: action.label ?? "")
            result = "Renamed the saved chat."
        case .newCoachChat:
            workspace.newConversation()
            result = "Started a new chat."
        case .switchCoachChat, .deleteCoachChat:
            let origin = workspace.conversations.first { chat in chat.messages.contains { $0.id == message.id } }
            let chat = try workspace.conversation(action, fallbackID: action.kind == .deleteCoachChat ? origin?.id : nil)
            if action.kind == .switchCoachChat {
                workspace.selectedID = chat.id
                result = "Switched to “\(chat.title)”."
            } else {
                guard !coachBusy.contains(chat.id) else {
                    throw FileFormatError.message("Stop the reply or wait for it to finish before deleting this chat.")
                }
                workspace.deleteConversation(chat.id)
                removedChat = chat.id
                result = "Deleted “\(chat.title)”."
            }
        case .retryVideoSearch:
            guard !videoSync.busy else { throw FileFormatError.message("Stop the current guide search or wait for it to finish before retrying.") }
            guideRetry = try workspace.guideRetryPlan(originID:message.id,action:action,settings:videoSync.settingsRetry)
            result = "Requested a retry of \(guideRetry?.exercises.count ?? 0) remaining exercises. Prior successful results are kept."
        case .stopVideoSearch:
            stopVideoAfterSave = videoSync.busy
            result = stopVideoAfterSave ? "Stopping the video search." : "No video search is running."
        case .applyCoachGuides, .useCoachGuide:
            guard let origin = workspace.conversations.first(where: { chat in chat.messages.contains { $0.id == message.id } }) else {
                throw FileFormatError.message("Open the chat that found these results.")
            }
            let items = coachVideos(messageID: action.entryID, conversationID: origin.id)
            let assignments: [(exercise: String, video: WorkoutVideo)]
            if action.kind == .useCoachGuide {
                guard let link = action.guideURL,
                      let url = WorkoutVideo.platformLink(link)?.url ?? WorkoutVideo.publicWebURL(link),
                      let name = CoachVideoResults.match(action.exercise, to: log.videoExerciseNames),
                      let item = items.first(where: { $0.result.video.url == url }) else {
                    throw FileFormatError.message("Choose a video found in this chat and a saved exercise.")
                }
                assignments = [(name, item.result.video)]
                var choices = workspace.videoAssignments ?? [:]
                choices[item.id] = name
                workspace.videoAssignments = choices
            } else {
                assignments = preferredGuideAssignments(items)
            }
            guard !assignments.isEmpty else { throw FileFormatError.message("No results match saved exercises in this chat.") }
            var draft = log
            let changes = CoachVideoResults.apply(assignments, to: &draft)
            updatedLog = changes > 0 ? draft : nil
            result = changes == 0 ? "The selected guides are already up to date." : "Updated \(changes) exercise guide\(changes == 1 ? "" : "s")."
        default:
            return nil
        }

        var received = workspace.conversations.lazy.flatMap(\.messages).first(where: { $0.id == message.id }) ?? message
        received.actionResults = (received.actionResults ?? [:]).merging([index: result]) { old, _ in old }
        workspace.updateMessage(received)
        let saved = if let updatedLog {
            commit(updatedLog, coach: workspace)
        } else {
            saveCoach { $0 = workspace }
        }
        guard saved else { throw FileFormatError.message("The app couldn’t save this action.") }
        if let clipboardText { UIPasteboard.general.string = clipboardText }
        if let removedChat { coachDrafts[removedChat] = nil }
        if action.kind == .newCoachChat { coachEmptyDraft = "" }
        if stopVideoAfterSave { videoSync.stop() }
        if let guideRetry {
            videoSync.start(store:self,coachMessageID:guideRetry.messageID,scope:guideRetry.scope,
                            matchOverride:guideRetry.match,exercises:guideRetry.exercises)
        }
        return result
    }
}
#endif
