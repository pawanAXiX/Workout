#if os(iOS)
import WorkoutCore
import SwiftUI
import UIKit

enum Palette {
    // Plate Logic: derived from the app icon (midnight navy, chalk, peach).
    // Every adaptive token carries separate light, dark and Increase Contrast values.
    static let paper = adaptive(0xF4EFE7, 0x12151C, increased: (0xFFFCF6, 0x0B0D12))
    static let surface = adaptive(0xFFFDF9, 0x1B2029, increased: (0xFFFFFF, 0x12161D))
    static let ink = adaptive(0x17213B, 0xF4EFE7, increased: (0x0B1224, 0xFFFBF4))
    static let muted = adaptive(0x5E6578, 0xB7BDCC, increased: (0x3E4558, 0xD9DDE7))
    static let rule = adaptive(0xDED6CA, 0x353C4B, increased: (0xB5A891, 0x5A6478))
    static let controlBorder = adaptive(0xA69783, 0x8C95A8, increased: (0x6F604C, 0xB9C3D6))
    static let peach = adaptive(0xFFE1D6, 0x3A2A26, increased: (0xFFD3C2, 0x472F29))
    static let lilac = adaptive(0xEFE9DF, 0x262C37, increased: (0xE7DFD1, 0x1A1F28))
    static let accent = adaptive(0xA94729, 0xFFB6A0, increased: (0x7A2E12, 0xFFD3C2))
    static let danger = adaptive(0xA82034, 0xFF9DA9, increased: (0x7D1424, 0xFFBEC7))
    static let coachSuccess = adaptive(0x2D6B58, 0xA9D8C3, increased: (0x1B5745, 0xC3F0DC))
    static let coachSuccessSurface = adaptive(0xEDF4EF, 0x162B24, increased: (0xE3F2E7, 0x0D211A))
    static let coachFailureSurface = adaptive(0xFDF2F0, 0x351E24, increased: (0xFCE6E3, 0x2A1318))
    static let onAccent = adaptive(0xFFFFFF, 0x17213B, increased: (0xFFFFFF, 0x0B1224))
    static let action = adaptive(0xFFB6A0, 0xFFB6A0, increased: (0xFFC9B6, 0xFFC9B6))
    static let actionInk = color(0x17213B)
    static let insetSurface = adaptive(0xF3EEE5, 0x252B36, increased: (0xEDE5D8, 0x1A1F28))
    static let comparison = adaptive(0x655D6E, 0xB6BFD3, increased: (0x463E4F, 0xD6DDEC))
    static let hero = color(0x17213B)
    static let marine = color(0x17213B)
    static let abyss = color(0x17213B)
    static let glow = color(0xFFB6A0)
    static let heroText = color(0xFFFFFF)

    static let pageWidth: CGFloat = 640
    static let pageInset: CGFloat = 20
    static let panelRadius: CGFloat = 18
    static let fieldRadius: CGFloat = 12
    static let heroRadius: CGFloat = 24

    static func title(_ style: Font.TextStyle) -> Font {
        WorkoutDesign.font(style, bold: true)
    }

    static var backdrop: some View {
        paper.ignoresSafeArea()
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32, increased: (UInt32, UInt32)) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let value = traits.accessibilityContrast == .high
                ? (isDark ? increased.1 : increased.0)
                : (isDark ? dark : light)
            return uiColor(value)
        })
    }

    private static func color(_ value: UInt32) -> Color { Color(uiColor: uiColor(value)) }

    private static func uiColor(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 255) / 255,
                green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

struct WaterBackdrop: View {
    var body: some View {
        Palette.abyss
    }
}

/// The app icon's barbell-plate motif, used sparingly to encode session/set progress.
struct PlateProgressMark: View {
    let completed: Int
    let total: Int
    var tint: Color = Palette.action
    var track: Color = Palette.rule
    var bar: Color = Palette.muted

    var body: some View {
        let safeTotal = max(1, total)
        let fraction = min(1, max(0, Double(completed) / Double(safeTotal)))
        let heights: [CGFloat] = [14, 24, 36, 24, 14]
        let filled = completed == 0 ? 0 : max(1, Int((fraction * Double(heights.count)).rounded(.up)))
        HStack(spacing: 5) {
            ForEach(heights.indices, id: \.self) { index in
                Capsule()
                    .fill(index < filled ? tint : track)
                    .frame(width: 7, height: heights[index])
            }
        }
        .frame(minWidth: 55, minHeight: 40)
        .overlay { Capsule().fill(bar).frame(height: 3) }
        .accessibilityHidden(true)
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var color = Palette.action
    var foreground = Palette.actionInk

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .foregroundStyle(foreground)
            .background(color, in: .capsule)
            .overlay { if configuration.isPressed { Capsule().fill(.black.opacity(0.12)).allowsHitTesting(false) } }
            .opacity(enabled ? 1 : 0.54)
    }
}

struct OutlineAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var color = Palette.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .foregroundStyle(color)
            .background(configuration.isPressed ? Palette.peach : Palette.surface, in: .capsule)
            .overlay { Capsule().strokeBorder(Palette.controlBorder, lineWidth: 1).allowsHitTesting(false) }
            .opacity(enabled ? 1 : 0.48)
    }
}

struct PlateHeroCard<Content: View>: View {
    let padding: CGFloat
    let spacing: CGFloat
    @ViewBuilder let content: Content

    init(padding: CGFloat = 20, spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Palette.heroText)
            .background(Palette.hero, in: .rect(cornerRadius: Palette.heroRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Palette.heroRadius)
                    .strokeBorder(Palette.heroText.opacity(0.10), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func plateCard(padding: CGFloat = 16, radius: CGFloat = Palette.panelRadius) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(Palette.rule, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    func plateEyebrow(_ color: Color = Palette.muted) -> some View {
        self
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}

struct PlateSectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct PlateIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Palette.ink)
            .frame(minWidth: 44, minHeight: 44)
            .background(configuration.isPressed ? Palette.peach : Palette.surface, in: .circle)
            .overlay { Circle().strokeBorder(Palette.rule, lineWidth: 1).allowsHitTesting(false) }
            .contentShape(.circle)
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

extension View {
    func workoutFormSurface() -> some View {
        self
            .environment(\.defaultMinListRowHeight, 54)
            .tint(Palette.accent)
            .formStyle(.grouped)
            .listSectionSpacing(20)
            .font(.system(.body))
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .scrollDismissesKeyboard(.interactively)
            .workoutKeyboardToolbar()
            .presentationBackground(Palette.paper)
    }
}

struct WorkoutIssue: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(WorkoutDesign.font(.footnote))
            .foregroundStyle(Palette.danger)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.coachFailureSurface, in: .rect(cornerRadius: Palette.fieldRadius))
    }
}

struct TrainingToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) { configuration.label }
            .toggleStyle(.switch)
            .tint(Palette.accent)
    }
}

struct Page<Content: View>: View {
    let spacing: CGFloat
    let inset: CGFloat
    let content: Content
    let maxWidth: CGFloat

    init(spacing: CGFloat = 24, inset: CGFloat = Palette.pageInset, maxWidth: CGFloat = Palette.pageWidth, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.inset = inset
        self.maxWidth = maxWidth
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(inset)
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
        }
        .background { Palette.backdrop }
        .font(.system(.body))
        .foregroundStyle(Palette.ink)
        .scrollDismissesKeyboard(.interactively)
        .workoutKeyboardToolbar()
    }
}

struct WorkoutRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Palette.peach : Color.clear)
    }
}

struct WorkoutSettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .plateEyebrow()
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .buttonStyle(WorkoutRowButtonStyle())
                .background(Palette.surface, in: .rect(cornerRadius: Palette.panelRadius))
                .clipShape(.rect(cornerRadius: Palette.panelRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: Palette.panelRadius)
                        .strokeBorder(Palette.rule, lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
    }
}

struct WorkoutSettingsDivider: View {
    var body: some View {
        Divider()
            .overlay(Palette.rule)
            .padding(.leading, 64)
            .accessibilityHidden(true)
    }
}

struct WorkoutSettingsRow: View {
    let title: String
    let symbol: String
    var detail: String?
    var showsDisclosure: Bool

    init(_ title: String, symbol: String, detail: String? = nil, showsDisclosure: Bool = true) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.showsDisclosure = showsDisclosure
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 34, height: 34)
                .background(Palette.peach, in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsDisclosure {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct WorkoutSummaryStrip: View {
    struct Item: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    @Environment(\.dynamicTypeSize) private var textSize
    let items: [Item]

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    itemView(item, alignment: .leading)
                    if item.id != items.last?.id { Divider().overlay(Palette.rule).accessibilityHidden(true) }
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(items) { item in
                    itemView(item, alignment: .center)
                        .overlay(alignment: .leading) {
                            if item.id != items.first?.id {
                                Rectangle().fill(Palette.rule).frame(width: 1).accessibilityHidden(true)
                            }
                        }
                }
            }
        }
    }

    private func itemView(_ item: Item, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(item.value).font(WorkoutDesign.font(.headline, bold: true))
                .monospacedDigit()
            Text(item.label).font(WorkoutDesign.font(.caption)).foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
        .multilineTextAlignment(alignment == .leading ? .leading : .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.label)
        .accessibilityValue(item.value)
    }
}

struct ExercisePrescription: View {
    let exercise: Exercise
    var store: WorkoutStore?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(exercise.name).fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    target
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name)
                    target
                }
            }.font(.subheadline.weight(.semibold))
            ExerciseMuscles(exercise: exercise, store: store)
            if exercise.supersetID != nil {
                Label("Superset", systemImage: "link").font(.caption.weight(.semibold)).foregroundStyle(Palette.accent)
            }
            if let store { WorkoutVideoButton(store: store, exercise: exercise.name) }
        }.padding(.vertical, 12)
    }

    private var target: some View {
        Text(exercise.target)
            .monospacedDigit()
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: true, vertical: false)
    }
}

struct WorkoutPageSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        NavigationStack {
            Page { content }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationBackground(Palette.paper)
        .presentationDragIndicator(.visible)
    }
}

private struct WorkoutAdaptivePicker: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize
    func body(content:Content) -> some View {
        if textSize >= .xxLarge { content.pickerStyle(.menu).frame(minHeight: 44) }
        else { content.pickerStyle(.segmented) }
    }
}

private struct WorkoutKeyboardToolbar: ViewModifier {
    func body(content:Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement:.keyboard) {
                Spacer()
                Button("Done",systemImage:"keyboard.chevron.compact.down") { WorkoutAccessibility.dismissKeyboard() }
                    .accessibilityLabel("Dismiss keyboard")
            }
        }
    }
}

@MainActor enum WorkoutAccessibility {
    static func dismissKeyboard() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil) }
    static func announce(_ text:String) {
        if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification:.announcement,argument:text) }
    }
}

extension View {
    func workoutAdaptivePicker() -> some View { modifier(WorkoutAdaptivePicker()) }
    func workoutKeyboardToolbar() -> some View { modifier(WorkoutKeyboardToolbar()) }
}
#endif
