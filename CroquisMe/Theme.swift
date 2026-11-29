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

    /// The whole string stays on screen. It wraps onto more lines instead of ending in an ellipsis.
    func studioFullText(alignment: TextAlignment = .leading) -> some View {
        lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(alignment)
    }

    /// A screen title in Studio serif. The system bar title is one line and ellipsizes once
    /// toolbar buttons share a narrow column, so the readable title is drawn under the bar.
    func studioReadableTitle(_ title: String, prominent: Bool = false) -> some View {
        modifier(StudioReadableTitle(title: title, prominent: prominent))
    }
}

private struct StudioReadableTitle: ViewModifier {
    var title: String
    var prominent: Bool

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .background {
                NavigationBarTitleHider(title: title)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                Text(title)
                    .font(prominent ? Studio.serif(.largeTitle) : Studio.serif(.headline))
                    .foregroundStyle(Studio.ink)
                    .studioFullText(alignment: prominent ? .leading : .center)
                    .frame(maxWidth: .infinity, alignment: prominent ? .leading : .center)
                    .padding(.horizontal, 16)
                    .padding(.top, prominent ? 4 : 6)
                    .padding(.bottom, prominent ? 10 : 8)
                    .background(Studio.linen)
                    .accessibilityAddTraits(.isHeader)
            }
    }
}

/// Hides the single-line navigation-bar title without dropping it from the back button.
private struct NavigationBarTitleHider: UIViewRepresentable {
    var title: String

    func makeUIView(context: Context) -> TitleHiderView {
        let view = TitleHiderView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: TitleHiderView, context: Context) {
        view.title = title
        view.hideSystemTitle()
    }
}

private final class ZeroTitleView: UIView {
    override var intrinsicContentSize: CGSize { .zero }
}

private final class TitleHiderView: UIView {
    var title = ""
    private var applying = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        hideSystemTitle()
        DispatchQueue.main.async { [weak self] in self?.hideSystemTitle() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hideSystemTitle()
    }

    func hideSystemTitle() {
        guard window != nil, !applying else { return }
        applying = true
        defer { applying = false }
        guard let item = owningNavigationItem else { return }
        if item.title != title { item.title = title }
        item.largeTitleDisplayMode = .never
        if !(item.titleView is ZeroTitleView) {
            item.titleView = ZeroTitleView(frame: .zero)
        }
        guard let bar = owningNavigationBar else { return }
        clearTitleColor(on: bar)
        hideLabels(matching: title, in: bar)
    }

    private var owningNavigationItem: UINavigationItem? {
        var responder: UIResponder? = self
        while let next = responder {
            if let controller = next as? UIViewController, controller.navigationController != nil {
                return controller.navigationItem
            }
            responder = next.next
        }
        return nil
    }

    private var owningNavigationBar: UINavigationBar? {
        var responder: UIResponder? = self
        while let next = responder {
            if let controller = next as? UIViewController, let bar = controller.navigationController?.navigationBar {
                return bar
            }
            responder = next.next
        }
        return nil
    }

    private func clearTitleColor(on bar: UINavigationBar) {
        let existing = bar.standardAppearance
        var titleAttrs = existing.titleTextAttributes
        var largeAttrs = existing.largeTitleTextAttributes
        if (titleAttrs[.foregroundColor] as? UIColor) == .clear,
           (largeAttrs[.foregroundColor] as? UIColor) == .clear {
            return
        }
        titleAttrs[.foregroundColor] = UIColor.clear
        largeAttrs[.foregroundColor] = UIColor.clear
        let appearance = existing.copy() as? UINavigationBarAppearance ?? UINavigationBarAppearance()
        appearance.titleTextAttributes = titleAttrs
        appearance.largeTitleTextAttributes = largeAttrs
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.compactAppearance = appearance
    }

    private func hideLabels(matching title: String, in view: UIView) {
        if let label = view as? UILabel, label.text == title, !label.isHidden {
            label.isHidden = true
        }
        for child in view.subviews {
            hideLabels(matching: title, in: child)
        }
    }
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
