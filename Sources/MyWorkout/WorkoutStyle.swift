#if os(iOS)
import WorkoutCore
import SwiftUI
import UIKit

enum Palette {
    static let paper = adaptive(0xECF4F7, 0x101C26)
    static let surface = adaptive(0xFBFDFE, 0x1B2A35)
    static let ink = adaptive(0x142737, 0xEBF6FA)
    static let muted = adaptive(0x476174, 0xAEC3CF)
    static let rule = adaptive(0xCEDEE5, 0x334955)
    static let peach = adaptive(0xF0CBAA, 0x724C32)
    static let lilac = adaptive(0xC9EAF2, 0x204650)
    static let accent = adaptive(0x067588, 0x79D8E9)
    static let marine = color(0x103C50)
    static let abyss = color(0x09202F)
    static let glow = color(0xA3EEF1)
    static let heroText = color(0xF2FCFD)
    private static let sky = adaptive(0xDCECFB, 0x173347)

    static func title(_ style: Font.TextStyle) -> Font {
        .system(style, design: .default, weight: .heavy).width(.condensed)
    }

    static var backdrop: some View {
        LinearGradient(colors: [sky, paper, paper], startPoint: .topTrailing, endPoint: .bottomLeading)
            .ignoresSafeArea()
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
        ZStack {
            LinearGradient(colors: [Palette.abyss, Palette.marine], startPoint: .bottomLeading, endPoint: .topTrailing)
            Canvas { context, size in
                for index in 0..<13 {
                    let offset = CGFloat(index) * 10
                    var line = Path()
                    line.move(to: CGPoint(x: size.width * 0.27 + offset, y: -15))
                    line.addQuadCurve(to: CGPoint(x: size.width + 35, y: size.height * 0.91 + offset),
                                      control: CGPoint(x: size.width * 0.84 + offset, y: size.height * 0.14))
                    context.stroke(line, with: .linearGradient(
                        Gradient(colors: [Palette.glow.opacity(0.39), Palette.glow.opacity(0.03)]),
                        startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)), lineWidth: 1)
                }
            }
            .accessibilityHidden(true)
        }
    }
}

struct HeroActionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label.font(.headline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 12)
        if #available(iOS 26.0, *), !reduceTransparency {
            label.foregroundStyle(Palette.heroText)
                .glassEffect(.regular.tint(Palette.glow.opacity(0.23)).interactive(), in: .capsule)
        } else {
            label.foregroundStyle(Palette.abyss)
                .background(Palette.glow.opacity(configuration.isPressed ? 0.75 : 1), in: .capsule)
        }
    }
}

struct GlassDock<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        if #available(iOS 26.0, *), !reduceTransparency {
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
    var color = Palette.ink
    var foreground = Palette.surface

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .foregroundStyle(foreground)
            .background(color, in: .rect(cornerRadius: 15))
            .opacity(configuration.isPressed ? 0.78 : 1)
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
    }
}

struct ExercisePrescription: View {
    let exercise: Exercise
    var store: WorkoutStore?

    var body: some View {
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
        }
        .font(.subheadline.weight(.semibold))
        .padding(.vertical, 11)
        .safeAreaInset(edge: .bottom, alignment: .leading, spacing: 0) {
            ExerciseMuscles(exercise: exercise, store: store).padding(.bottom, 7)
        }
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
                .padding(.vertical, 10)
                .padding(.leading, 8)
        }
    }
}
extension View {
    @ViewBuilder
    func workoutGlassControl() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: .circle)
        } else {
            self.background(Palette.surface, in: .circle)
        }
    }
}
#endif
