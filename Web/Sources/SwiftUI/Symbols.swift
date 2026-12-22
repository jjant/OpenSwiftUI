// The system's symbols and labels: `Image(systemName:)` draws a stand-in from
// SymbolTable.swift, or one the app added, at the size and weight of the font around it, in the foreground style.
import SwiftUIWebHost
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI

public struct Image: View {
    enum Source: Equatable {
        case symbol(String)
        /// A picture's address, or its bytes in one (`data:`).
        case picture(String)
    }

    let source: Source

    public init(systemName: String) {
        source = .symbol(systemName)
    }

    init(picture: String) {
        source = .picture(picture)
    }

    public var body: some View {
        switch source {
        case let .symbol(name): SymbolLeaf(name: name)
        // Fills its place, cut to it: the page scales it.
        case let .picture(address): PayloadShape(.image(path: address)).fill(Color.white)
        }
    }
}

private struct SymbolLeaf: View {
    let name: String
    @Environment(\.self) private var environment

    /// A unit of the drawings' 24-unit grid, as a part of the font's size: a symbol that fills
    /// its grid stands a little taller than the letters, as the system's do.
    private static let unit = 0.0533

    var body: some View {
        let spec = TextEnvironment(environment).font()
        let drawing = Symbols.drawings[name] ?? Symbols.drawings["square"]!
        let unit = spec.size * Self.unit
        let weight = spec.weight ?? (spec.style == "headline" ? 0.3 : 0)
        // The stroke, in grid units: 2 is the regular weight's.
        let stroke = 2 + weight * 2.2
        let fill = drawing.filled ? "currentColor" : "none"
        let markup =
            "<g transform=\"translate(\(-drawing.crop.x) \(-drawing.crop.y))\" fill=\"\(fill)\" stroke=\"currentColor\" stroke-width=\"\(stroke)\" stroke-linecap=\"round\" stroke-linejoin=\"round\">\(drawing.markup)</g>"
        PayloadShape(.svg(markup: markup, width: drawing.crop.width, height: drawing.crop.height), label: "symbol:\(name)")
            .fill(.foreground)
            .frame(width: drawing.crop.width * unit, height: drawing.crop.height * unit)
            .onAppear {
                if Symbols.drawings[name] == nil {
                    Notes.shared.add("no drawing for the symbol \(name): a square stands for it")
                }
            }
    }
}

/// How a label sets its title and icon: side by side, or the icon over the title as a tab's.
enum LabelArrangement {
    case row
    case stacked
}

private struct LabelArrangementKey: EnvironmentKey {
    static let defaultValue = LabelArrangement.row
}

extension EnvironmentValues {
    var labelArrangement: LabelArrangement {
        get { self[LabelArrangementKey.self] }
        set { self[LabelArrangementKey.self] = newValue }
    }
}

public struct Label<Title: View, Icon: View>: View {
    let title: Title
    let icon: Icon
    @Environment(\.labelArrangement) private var arrangement

    public init(@ViewBuilder title: () -> Title, @ViewBuilder icon: () -> Icon) {
        self.title = title()
        self.icon = icon()
    }

    public var body: some View {
        switch arrangement {
        case .row:
            HStack(spacing: 6) {
                icon
                title
            }
        case .stacked:
            // A tab's: a large symbol over a small word.
            VStack(spacing: 2) {
                icon.font(.system(size: 21)).frame(height: 26)
                title.font(.system(size: 10, weight: .medium))
            }
        }
    }
}

extension Label where Title == Text, Icon == Image {
    public init(_ title: String, systemImage: String) {
        self.init {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
        }
    }
}
