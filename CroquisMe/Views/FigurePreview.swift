import SwiftUI

/// Draws a croquis figure with SwiftUI Canvas, sharing CroquisRenderer with exports.
struct FigurePreview: View {
    var figure: CroquisFigure
    var style: CroquisStyle

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                CroquisRenderer.draw(figure, style: style, in: cg, rect: CGRect(origin: .zero, size: size))
            }
        }
        .accessibilityLabel("\(figure.view.label) croquis figure")
    }
}

/// Front and back side by side, always from the same proportions.
struct FrontBackPreview: View {
    var croquis: Croquis

    var body: some View {
        let style = croquis.style
        HStack(spacing: 8) {
            ForEach(FigureView.allCases) { view in
                VStack(spacing: 4) {
                    if croquis.aiImage(view) != nil, let data = croquis.aiImage(view), let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        FigurePreview(figure: croquis.figure(view), style: style)
                    }
                    Text(view.label).font(.caption).foregroundStyle(Studio.inkSecondary)
                }
            }
        }
    }
}
