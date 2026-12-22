// Text: OpenSwiftUI's own stops where CoreText would be. This one sets its words with
// `FontBook`'s fonts (Inter standing in for the system's face) at iOS's sizes and line heights,
// and draws them as a shape filled with the foreground style, so the engine lays it out, colours,
// clips and fades it like any other view.
import SwiftUIWebHost
import Foundation
import TrueType
import OpenCoreGraphicsShims
import OpenSwiftUI

public struct Text: View {
    var string: String
    var ownFont: Font?
    var ownWeight: Font.Weight?
    var ownMonoDigits = false
    var ownUnderline = false

    public init(_ string: String) {
        self.string = string
    }

    public init(verbatim string: String) {
        self.string = string
    }

    public init(_ string: Substring) {
        self.string = String(string)
    }

    public func font(_ font: Font?) -> Text {
        var text = self
        text.ownFont = font
        return text
    }

    public func fontWeight(_ weight: Font.Weight?) -> Text {
        var text = self
        text.ownWeight = weight
        return text
    }

    public func bold() -> Text {
        fontWeight(.bold)
    }

    public func monospacedDigit() -> Text {
        var text = self
        text.ownMonoDigits = true
        return text
    }

    public func underline(_ isActive: Bool = true, color: Color? = nil) -> Text {
        var text = self
        text.ownUnderline = isActive
        return text
    }

    public var body: some View {
        TextLeaf(text: self)
    }
}

/// What's to be set and how: all that the lines and their place depend on.
struct TextRun: Hashable {
    var string: String
    var font: SetFont
    var lineLimit: Int?
    var lineSpacing: Double
    var align: TextAlign
    var underline: Bool

    /// The system face's own proportions, which the stand-in's lines keep: how far above and
    /// below the baseline a line reaches, as parts of the font's size.
    static let ascent = 0.952
    static let descent = 0.241

    /// iOS's line heights for its text styles at the default text size.
    static let styleLines: [String: Double] = [
        "largeTitle": 41, "title": 34, "title2": 28, "title3": 25, "headline": 22, "body": 22, "callout": 21,
        "subheadline": 20, "footnote": 18, "caption": 16, "caption2": 13,
    ]

    static func font(_ spec: FontSpec) -> SetFont {
        // `Font.Weight`'s numbers, as the nearest weight the stand-in face was cut at.
        let asked = spec.weight ?? (spec.style == "headline" ? 0.3 : 0)
        let weight = asked <= 0.1 ? 400 : asked <= 0.26 ? 500 : asked <= 0.35 ? 600 : asked <= 0.5 ? 700 : asked <= 0.59 ? 800 : 900
        let condensed = (spec.width ?? 0) < 0
        let face = condensed ? FontBook.condensedBlack : FontBook.system(weight: weight, size: spec.size)
        let natural = (ascent + descent) * spec.size
        // To the pixel above, as text's size is on a phone of three pixels a point.
        let line = spec.style.flatMap { styleLines[$0] } ?? (natural * 3).rounded(.up) / 3
        return SetFont(
            face: face, size: spec.size, lineHeight: line, baseline: (line - natural) / 2 + ascent * spec.size,
            monoDigits: spec.monoDigits)
    }

    init(_ text: Text, _ environment: TextEnvironment) {
        var spec = environment.font(text.ownFont)
        if let weight = text.ownWeight {
            spec = spec.weighing(weight)
        }
        if text.ownMonoDigits { spec.monoDigits = true }
        var font = Self.font(spec)
        font.tracking = environment.tracking
        self.font = font
        string = environment.uppercase ? text.string.uppercased() : environment.lowercase ? text.string.lowercased() : text.string
        lineLimit = environment.lineLimit
        // iOS takes no space away between lines: a negative spacing is none.
        lineSpacing = max(environment.lineSpacing, 0)
        align = environment.alignment < 0 ? .leading : environment.alignment == 0 ? .center : .trailing
        underline = text.ownUnderline || environment.underline
        if environment.lineSpacing < 0 {
            Notes.shared.add("lineSpacing(\(environment.lineSpacing)) on \"\(text.string.prefix(24))\": iOS ignores a negative line spacing")
        }
    }
}

extension FontSpec {
    func weighing(_ weight: Font.Weight) -> FontSpec {
        var spec = self
        spec.weight = weightNumber(weight)
        return spec
    }
}

/// `Font.Weight`'s number, which it keeps to itself.
func weightNumber(_ weight: Font.Weight) -> Double {
    for child in Mirror(reflecting: weight).children where child.label == "value" {
        if let value = child.value as? CGFloat { return Double(value) }
    }
    return 0
}

/// Paragraphs already set, by what was asked: a screen asks for the same ones again and again.
enum Setter {
    private struct Key: Hashable {
        var run: TextRun
        var width: Double?
        var height: Double?
    }

    nonisolated(unsafe) private static var paragraphs: [Key: Paragraph] = [:]
    nonisolated(unsafe) private static var paths: [Key: Path] = [:]
    private static let lock = NSLock()

    static func paragraph(_ run: TextRun, width: Double?, height: Double?) -> Paragraph {
        let key = Key(run: run, width: width, height: height)
        lock.lock()
        defer { lock.unlock() }
        if let known = paragraphs[key] { return known }
        if paragraphs.count > 4000 { paragraphs.removeAll() }
        let set = run.font.set(
            run.string, width: width, height: height, lineLimit: run.lineLimit, lineSpacing: run.lineSpacing,
            align: run.align)
        paragraphs[key] = set
        return set
    }

    static func path(_ run: TextRun, size: CGSize) -> Path {
        let key = Key(run: run, width: Double(size.width) + 0.4, height: Double(size.height) + 0.4)
        let set = paragraph(run, width: key.width, height: key.height)
        // Asked for at the size the text ended up with: what's cut here is cut on the screen.
        if set.truncated {
            Notes.shared.add("cut short: \"\(run.string.prefix(40))\" shows as \"\(set.lines.map(\.text).joined(separator: " / "))\"")
        }
        lock.lock()
        defer { lock.unlock() }
        if let known = paths[key] { return known }
        if paths.count > 2000 { paths.removeAll() }
        var path = Path()
        // What it says, for whoever lists what's on the screen.
        path.move(to: Labels.shared.point(for: run.string))
        for step in set.outline(font: run.font) {
            switch step {
            case let .move(to): path.move(to: CGPoint(x: to.x, y: to.y))
            case let .line(to): path.addLine(to: CGPoint(x: to.x, y: to.y))
            case let .quad(control, to):
                path.addQuadCurve(to: CGPoint(x: to.x, y: to.y), control: CGPoint(x: control.x, y: control.y))
            case .close: path.closeSubpath()
            }
        }
        if run.underline {
            let thickness = max(run.font.size / 15, 1)
            for line in set.lines {
                path.addRect(
                    CGRect(
                        x: line.x, y: line.top + run.font.baseline + run.font.size * 0.12, width: line.width,
                        height: thickness))
            }
        }
        paths[key] = path
        return path
    }
}

private struct TextLeaf: View {
    let text: Text
    @Environment(\.self) private var environment

    var body: some View {
        let run = TextRun(text, TextEnvironment(environment))
        TextLayout(run: run) {
            // All of its frame takes a touch, as a text's does: not only its letters' ink.
            TextInk(run: run).fill(.foreground).contentShape(Rectangle())
        }
    }
}

/// The words, as a shape.
private struct TextInk: Shape {
    let run: TextRun

    func path(in rect: CGRect) -> Path {
        Setter.path(run, size: rect.size)
    }
}

/// Sizes the text: as wide as its longest line within what's offered, as tall as its lines.
private struct TextLayout: Layout {
    let run: TextRun

    private func limit(_ value: CGFloat?) -> Double? {
        guard let value, value.isFinite else { return nil }
        // `CGFloat` is 32 bits wide here: what was asked for can come back a pixel narrower.
        return Double(value) + 0.4
    }

    private func set(_ proposal: ProposedViewSize) -> Paragraph {
        Setter.paragraph(run, width: limit(proposal.width), height: limit(proposal.height))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let set = set(proposal)
        // To the pixel above, on a phone of three pixels a point.
        return CGSize(width: (set.width * 3).rounded(.up) / 3, height: set.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGFloat? {
        let set = Setter.paragraph(run, width: Double(bounds.width) + 0.4, height: Double(bounds.height) + 0.4)
        if guide == .firstTextBaseline { return bounds.minY + set.firstBaseline }
        if guide == .lastTextBaseline { return bounds.minY + set.lastBaseline }
        return nil
    }
}

/// What a view asked for that's drawn otherwise here, each thing once: for whoever checks a page.
public final class Notes: @unchecked Sendable {
    public static let shared = Notes()
    private var seen: Set<String> = []
    private var order: [String] = []
    private let lock = NSLock()

    public func add(_ note: String) {
        lock.lock()
        defer { lock.unlock() }
        if seen.insert(note).inserted {
            order.append(note)
        }
    }

    public var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return order
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        seen.removeAll()
        order.removeAll()
    }
}
