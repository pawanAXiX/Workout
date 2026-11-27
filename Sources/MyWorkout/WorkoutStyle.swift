#if os(iOS)
import WorkoutCore
import SwiftUI
import UIKit

enum Palette {
    static let paper = adaptive(0xF2F2F7, 0x000000)
    static let surface = adaptive(0xFFFFFF, 0x1C1C1E)
    static let ink = adaptive(0x111114, 0xF5F5F7)
    static let muted = adaptive(0x57575E, 0xB5B5BD)
    static let rule = adaptive(0xD1D1D6, 0x48484A)
    static let peach = adaptive(0xE1E7FF, 0x303B61)
    static let lilac = adaptive(0xE8E8ED, 0x2C2C2E)
    static let accent = adaptive(0x304DB8, 0xB5C4FF)
    static let danger = adaptive(0xA82034, 0xFF9DA9)
    static let onAccent = adaptive(0xFFFFFF, 0x121B37)
    static let comparison = adaptive(0x656574, 0xAFAFBD)
    static let marine = color(0x1C1C1E)
    static let abyss = color(0x09090B)
    static let glow = color(0xDCE3FF)
    static let heroText = color(0xFFFFFF)

    static func title(_ style: Font.TextStyle) -> Font {
        .system(style, design: .default, weight: .bold)
    }

    static var backdrop: some View {
        paper.ignoresSafeArea()
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { uiColor($0.userInterfaceStyle == .dark ? dark : light) })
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

struct HeroActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 12)
            .foregroundStyle(Palette.abyss)
            .background(Palette.heroText, in: .capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}

struct GlassDock<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        if #available(iOS 26.0, *), !reduceTransparency, contrast != .increased {
            GlassEffectContainer(spacing: 12) {
                content.glassEffect(.regular, in: .rect(cornerRadius: 26))
            }
        } else {
            content
                .background(Palette.surface, in: .rect(cornerRadius: 26))
                .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(Palette.rule, lineWidth: 1).allowsHitTesting(false) }
        }
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var color = Palette.accent
    var foreground = Palette.onAccent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .foregroundStyle(foreground)
            .background(color, in: .rect(cornerRadius: 15))
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.48)
    }
}

struct OutlineAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var color = Palette.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .foregroundStyle(color)
            .background(configuration.isPressed ? Palette.lilac : Palette.surface, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.rule).allowsHitTesting(false) }
            .opacity(enabled ? 1 : 0.48)
    }
}

extension View {
    func workoutFormSurface() -> some View {
        scrollContentBackground(.hidden).background(Palette.paper)
            .scrollDismissesKeyboard(.interactively).workoutKeyboardToolbar()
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
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) { content }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
        }
        .background { Palette.backdrop }
        .foregroundStyle(Palette.ink)
        .scrollDismissesKeyboard(.interactively)
        .workoutKeyboardToolbar()
    }
}

struct ExercisePrescription: View {
    let exercise: Exercise
    var store: WorkoutStore?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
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
        }.padding(.vertical, 10)
    }

    private var target: some View {
        Text(exercise.target)
            .monospacedDigit()
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: true, vertical: false)
    }
}

struct SheetHeader: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var closeTitle = "Done"

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Palette.title(.title)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(closeTitle) { dismiss() }
                .font(.subheadline.weight(.bold))
                .frame(minWidth:44,minHeight:44)
                .padding(.vertical, 10)
                .padding(.leading, 8)
        }
    }
}
private struct WorkoutGlassControl: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content:Content) -> some View {
        if #available(iOS 26.0,*), !reduceTransparency, contrast != .increased {
            content.glassEffect(.regular.interactive(),in:.circle)
        } else {
            content.background(Palette.surface,in:.circle)
                .overlay { Circle().strokeBorder(Palette.ink.opacity(0.35),lineWidth:1).allowsHitTesting(false) }
        }
    }
}

private struct WorkoutAdaptivePicker: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize
    func body(content:Content) -> some View {
        if textSize.isAccessibilitySize { content.pickerStyle(.menu) }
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
    func workoutGlassControl() -> some View { modifier(WorkoutGlassControl()) }
    func workoutKeyboardToolbar() -> some View { modifier(WorkoutKeyboardToolbar()) }
}
#endif
