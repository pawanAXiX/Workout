#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WorkoutCore

@MainActor
enum WorkoutFileExport {
    static func file(format: CoachFileFormat, log: TrainingLog, program: String?) throws -> SharedFormat {
        switch format {
        case .programJSON:
            return SharedFormat(data: try WorkoutExport.json(log.program(matching: program)),
                                name: "My Workout Program.json", type: .json)
        case .historyCSV:
            return SharedFormat(data: WorkoutExport.csv(log), name: "My Workout History.csv", type: .commaSeparatedText)
        case .historyJSON:
            return SharedFormat(data: try WorkoutExport.json(log.visibleHistory), name: "My Workout History.json", type: .json)
        case .historyPDF:
            return SharedFormat(data: WorkoutExport.pdf(log), name: "My Workout History.pdf", type: .pdf)
        case .nutritionCSV:
            return SharedFormat(data: WorkoutFiles.nutritionCSV(log), name: "My Workout Nutrition.csv", type: .commaSeparatedText)
        case .backupJSON:
            return SharedFormat(data: try WorkoutExport.json(log), name: "My Workout Backup.json", type: .json)
        }
    }
}

struct CoachShareRequest: Identifiable {
    let id = UUID()
    var fileURL: URL? = nil
    var text: String? = nil
    let title: String
    let messageID: UUID
    let index: Int
}

struct CoachShareSheet: UIViewControllerRepresentable {
    let request: CoachShareRequest
    let completion: (Bool, Error?) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let items: [Any]
        if let text = request.text { items = [text] }
        else if let fileURL = request.fileURL { items = [fileURL] }
        else { items = [] }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            completion(completed, error)
            if let fileURL = request.fileURL { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif
