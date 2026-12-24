#if os(iOS)
import SwiftUI
import UIKit

/// Shared appearance for editable values in training, settings, and chat.
struct WorkoutField<Content: View>: View {
    let title: String
    var unit: String? = nil
    var issue: String? = nil
    var focused = false
    var showsTitle = true
    var activate: (() -> Void)? = nil
    @ViewBuilder var content: Content

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if showsTitle {
                Text(title).font(.caption.weight(.semibold))
                    .tracking(0.4)
                    .foregroundStyle(issue != nil ? Palette.danger : focused ? Palette.accent : Palette.muted)
                    .accessibilityHidden(true)
            }
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                content
                    .font(.system(.body))
                    .accessibilityHint(issue ?? "")
                    .accessibilityLabel(unit.map { "\(title), \($0)" } ?? title)
                if let unit {
                    Text(unit).font(.footnote)
                        .foregroundStyle(Palette.muted)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .background(focused ? Palette.surface : Palette.insetSurface, in: .rect(cornerRadius: Palette.fieldRadius))
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { activate?() })
            .overlay {
                RoundedRectangle(cornerRadius: Palette.fieldRadius)
                    .strokeBorder(issue != nil ? Palette.danger : focused ? Palette.accent : Palette.controlBorder,
                                  lineWidth: focused || issue != nil || contrast == .increased ? 2 : 1)
                    .allowsHitTesting(false)
            }
            if let issue { WorkoutIssue(message: issue) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WorkoutTextField: View {
    let title: String
    @Binding var text: String
    var prompt = ""
    var unit: String? = nil
    var keyboard: UIKeyboardType = .default
    var literal = false
    var multiline = false
    var issue: String? = nil
    var submitLabel: SubmitLabel = .done
    var validate: ((String) -> String?)? = nil
    @State private var touched = false
    @FocusState private var focused: Bool

    var body: some View {
        WorkoutField(title: title, unit: unit, issue: issue ?? (touched && !focused ? validate?(text) : nil),
                     focused: focused, activate: { focused = true }) {
            TextField(title, text: $text, prompt: Text(prompt).foregroundStyle(Palette.muted), axis: multiline ? .vertical : .horizontal)
                .lineLimit(multiline ? 2...6 : 1...1)
                .textFieldStyle(.plain)
                .keyboardType(keyboard)
                .textInputAutocapitalization(literal ? .never : .sentences)
                .autocorrectionDisabled(literal)
                .focused($focused)
                .submitLabel(submitLabel)
                .onChange(of: focused) { _, active in
                    if !active { touched = true }
                }
        }
    }
}
#endif
