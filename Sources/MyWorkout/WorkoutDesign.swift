#if os(iOS)
import SwiftUI

enum WorkoutDesign {
    // Shared typography and dimensions from the workout design direction.
    static let sheetRadius: CGFloat = 18
    static let rowHeight: CGFloat = 54
    static let contentGap: CGFloat = 16

    static func font(_ style: Font.TextStyle, bold: Bool = false) -> Font {
        guard bold else { return .system(style) }
        switch style {
        case .largeTitle, .title, .title2: return .system(style, weight: .bold)
        default: return .system(style, weight: .semibold)
        }
    }

    static func mono(_ style: Font.TextStyle, bold: Bool = false) -> Font {
        .system(style, design: .monospaced, weight: bold ? .semibold : .regular)
    }
}
#endif
