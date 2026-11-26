import SwiftUI
import UIKit

enum StudioChrome {
    static func install() {
        let ink = UIColor(named: "Ink") ?? .label
        let linen = UIColor(named: "Linen") ?? .systemBackground
        let largeBase = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle)
        let inlineBase = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .headline)
        let large = UIFont(descriptor: largeBase.withDesign(.serif) ?? largeBase, size: 0)
        let inline = UIFont(descriptor: inlineBase.withDesign(.serif) ?? inlineBase, size: 0)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = linen
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [.foregroundColor: ink, .font: inline]
        appearance.largeTitleTextAttributes = [.foregroundColor: ink, .font: large]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
    }
}

/// Same palette as FabricStash and Knit Pattern Studio, so the apps feel like a family.
enum Studio {
    static let linen = Color("Linen")
    static let card = Color("Card")
    static let ink = Color("Ink")
    static let inkSecondary = Color("InkSecondary")
    static let madder = Color("Madder")
    static let madderFill = Color("MadderFill")
    static let onMadder = Color("OnMadder")
    static let sewingGreen = Color("SewingGreen")

    static func serif(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .serif).weight(weight)
    }
}

struct StudioCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Studio.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Studio.ink.opacity(0.08), lineWidth: 1)
            )
    }
}

extension View {
    func studioCard() -> some View { modifier(StudioCard()) }
    func studioScreen() -> some View { background(Studio.linen.ignoresSafeArea()) }
}

struct MadderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Studio.onMadder)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Studio.madderFill.opacity(configuration.isPressed ? 0.86 : 1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

extension Color {
    init(hexString: String) {
        let rgba = RGBA(hex: hexString) ?? RGBA(r: 0.5, g: 0.5, b: 0.5)
        self.init(.sRGB, red: Double(rgba.r), green: Double(rgba.g), blue: Double(rgba.b), opacity: Double(rgba.a))
    }
}

/// The unit picked in Settings; inches by default like the other sewing apps.
enum UnitPreference {
    static let key = "lengthUnit"
}
