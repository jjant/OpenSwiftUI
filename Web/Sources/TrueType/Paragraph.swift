// Text set in lines: breaking at words, cut to a number of lines with an ellipsis, aligned.
import Foundation

/// A face at a size, with the line it sits in.
public struct SetFont: Hashable, Sendable {
    public var face: Face
    /// In points.
    public var size: Double
    /// How tall a line is, in points.
    public var lineHeight: Double
    /// From a line's top down to its baseline, in points.
    public var baseline: Double
    /// Digits all as wide as the widest.
    public var monoDigits: Bool
    /// Added after every glyph, in points.
    public var tracking: Double

    public init(face: Face, size: Double, lineHeight: Double, baseline: Double, monoDigits: Bool = false, tracking: Double = 0) {
        self.face = face
        self.size = size
        self.lineHeight = lineHeight
        self.baseline = baseline
        self.monoDigits = monoDigits
        self.tracking = tracking
    }

    public static func == (a: SetFont, b: SetFont) -> Bool {
        a.face === b.face && a.size == b.size && a.lineHeight == b.lineHeight && a.baseline == b.baseline
            && a.monoDigits == b.monoDigits && a.tracking == b.tracking
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(face))
        hasher.combine(size)
        hasher.combine(lineHeight)
        hasher.combine(monoDigits)
        hasher.combine(tracking)
    }

    var scale: Double { size / face.unitsPerEm }
}

public enum TextAlign: Hashable, Sendable {
    case leading, center, trailing
}

public struct SetGlyph: Equatable, Sendable {
    public var glyph: UInt16
    /// Where its origin is along the line, in points from the paragraph's left.
    public var x: Double
}

public struct SetLine: Equatable, Sendable {
    public var glyphs: [SetGlyph]
    /// From the paragraph's left, in points.
    public var x: Double
    public var width: Double
    /// The line's top, in points from the paragraph's top.
    public var top: Double
    /// What it says, for a test to read.
    public var text: String
}

public struct Paragraph: Equatable, Sendable {
    public var lines: [SetLine]
    public var width: Double
    public var height: Double
    /// From the top, in points.
    public var firstBaseline: Double
    public var lastBaseline: Double
    /// Whether some of the text didn't fit and an ellipsis stands for it.
    public var truncated: Bool
}

private struct Unit {
    var scalar: Unicode.Scalar
    var glyph: UInt16
    var advance: Double
    /// Where the glyph is drawn within its advance (digits made as wide as the widest are centred).
    var inset: Double
    var isSpace: Bool { scalar == " " || scalar == "\t" }
}

extension SetFont {
    private func unit(_ scalar: Unicode.Scalar, widestDigit: Double) -> Unit {
        // A tab is set as a space; what the face has no glyph for, as its missing glyph.
        let shown: Unicode.Scalar = scalar == "\t" || scalar == "\u{00A0}" ? " " : scalar
        let glyph = face.glyph(for: shown)
        var advance = face.advance(glyph) * scale
        var inset = 0.0
        if monoDigits, ("0"..."9").contains(scalar) {
            inset = (widestDigit - advance) / 2
            advance = widestDigit
        }
        return Unit(scalar: scalar, glyph: glyph, advance: advance + tracking, inset: inset)
    }

    private var widestDigit: Double {
        guard monoDigits else { return 0 }
        return "0123456789".unicodeScalars.map { face.advance(face.glyph(for: $0)) * scale }.max() ?? 0
    }

    /// How wide a string is on one line, in points.
    public func width(of text: String) -> Double {
        let widest = widestDigit
        return text.unicodeScalars.reduce(0) { $0 + unit($1, widestDigit: widest).advance }
    }

    /// Sets `text` in lines no wider than `width` (as wide as they come when nil), and no more
    /// than `lineLimit` of them, nor than fit in `height`: what's left over is cut with an ellipsis.
    public func set(
        _ text: String, width: Double?, height: Double? = nil, lineLimit: Int? = nil, lineSpacing: Double = 0,
        align: TextAlign = .leading
    ) -> Paragraph {
        let widest = widestDigit
        let limit = width.map { max($0, 0) } ?? .infinity
        let step = lineHeight + lineSpacing
        var most = lineLimit.map { max($0, 1) } ?? Int.max
        if let height, height.isFinite, step > 0 {
            most = min(most, max(1, Int(((height + lineSpacing) / step + 1e-6).rounded(.down))))
        }

        // Each of these is a line that starts where the text says so.
        var rows: [[Unit]] = []
        for part in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let units = part.unicodeScalars.map { unit($0, widestDigit: widest) }
            rows.append(contentsOf: Self.wrap(units, limit: limit))
        }
        var truncated = false
        if rows.count > most {
            truncated = true
            // The last line that shows carries on with what followed it, as far as fits.
            var last = rows[most - 1]
            for row in rows[most...] {
                if let end = last.last, !end.isSpace, !row.isEmpty {
                    last.append(unit(" ", widestDigit: widest))
                }
                last.append(contentsOf: row)
            }
            rows = Array(rows[..<(most - 1)])
            rows.append(cut(last, limit: limit, widestDigit: widest, always: true))
        }

        var lines: [SetLine] = []
        for (index, row) in rows.enumerated() {
            var units = row
            while let end = units.last, end.isSpace { units.removeLast() }
            var x = 0.0
            var glyphs: [SetGlyph] = []
            for unit in units {
                if !unit.isSpace {
                    glyphs.append(SetGlyph(glyph: unit.glyph, x: x + unit.inset))
                }
                x += unit.advance
            }
            let text = String(String.UnicodeScalarView(units.map(\.scalar)))
            lines.append(SetLine(glyphs: glyphs, x: 0, width: max(0, x - (units.isEmpty ? 0 : tracking)), top: Double(index) * step, text: text))
        }
        let widthUsed = lines.map(\.width).max() ?? 0
        for index in lines.indices {
            let spare = widthUsed - lines[index].width
            let shift = align == .leading ? 0 : align == .center ? spare / 2 : spare
            lines[index].x = shift
            for glyph in lines[index].glyphs.indices {
                lines[index].glyphs[glyph].x += shift
            }
        }
        let count = max(lines.count, 1)
        return Paragraph(
            lines: lines,
            width: widthUsed,
            height: Double(count) * lineHeight + Double(count - 1) * lineSpacing,
            firstBaseline: baseline,
            lastBaseline: Double(count - 1) * step + baseline,
            truncated: truncated)
    }

    /// The end of a line taken off until it fits with an ellipsis after it.
    private func cut(_ units: [Unit], limit: Double, widestDigit: Double, always: Bool) -> [Unit] {
        let ellipsis = unit("\u{2026}", widestDigit: widestDigit)
        var kept = units
        func width(_ units: [Unit]) -> Double { units.reduce(0) { $0 + $1.advance } }
        if !always, width(kept) <= limit + 0.01 { return kept }
        while !kept.isEmpty, width(kept) + ellipsis.advance > limit + 0.01 {
            kept.removeLast()
        }
        while let end = kept.last, end.isSpace { kept.removeLast() }
        kept.append(ellipsis)
        return kept
    }

    /// Breaks one run of text into lines no wider than `limit`: after a space or a hyphen where
    /// it can, inside a word where it must.
    private static func wrap(_ units: [Unit], limit: Double) -> [[Unit]] {
        guard limit.isFinite else { return [units] }
        var lines: [[Unit]] = []
        var start = 0
        var x = 0.0
        /// The index a new line could start at, after the last space or hyphen of this one.
        var breakAt: Int?
        var index = 0
        while index < units.count {
            let unit = units[index]
            if x + unit.advance > limit + 0.01, index > start, !unit.isSpace {
                let end = breakAt ?? index
                lines.append(Array(units[start..<end]))
                start = end
                // A line doesn't start with the spaces it was broken at.
                while start < units.count, units[start].isSpace { start += 1 }
                index = max(index, start)
                x = units[start..<index].reduce(0) { $0 + $1.advance }
                breakAt = nil
                continue
            }
            x += unit.advance
            if unit.isSpace || unit.scalar == "-" {
                breakAt = index + 1
            }
            index += 1
        }
        lines.append(Array(units[start...]))
        return lines
    }
}

extension Paragraph {
    /// Every glyph's outline, placed: in points, y down, from the paragraph's top left.
    public func outline(font: SetFont) -> [OutlineStep] {
        var steps: [OutlineStep] = []
        let scale = font.size / font.face.unitsPerEm
        for line in lines {
            let baseline = line.top + font.baseline
            for glyph in line.glyphs {
                func place(_ point: FontPoint) -> FontPoint {
                    FontPoint(x: glyph.x + point.x * scale, y: baseline - point.y * scale)
                }
                for step in font.face.outline(glyph.glyph) {
                    switch step {
                    case let .move(to): steps.append(.move(place(to)))
                    case let .line(to): steps.append(.line(place(to)))
                    case let .quad(control, to): steps.append(.quad(control: place(control), to: place(to)))
                    case .close: steps.append(.close)
                    }
                }
            }
        }
        return steps
    }
}

/// The faces there are, by what's asked of the system's: Inter's files stand in for San Francisco,
/// cut at six weights in its text and its display size.
public enum FontBook {
    /// Where the TrueType files are: `Inter-<weight>-<text|display>.ttf`.
    nonisolated(unsafe) public static var directory = "/fonts"
    /// The file that stands in for the system's black condensed face, without its extension.
    nonisolated(unsafe) public static var condensed = "Inter-900-display"

    private nonisolated(unsafe) static var faces: [String: Face] = [:]
    private static let lock = NSLock()

    private static func face(_ file: String) -> Face {
        lock.lock()
        defer { lock.unlock() }
        if let known = faces[file] { return known }
        do {
            let face = try Face(path: "\(directory)/\(file).ttf")
            faces[file] = face
            return face
        } catch {
            fatalError("Can't read the font \(directory)/\(file).ttf: \(error)")
        }
    }

    public static func system(weight: Int, size: Double) -> Face {
        let cut = [400, 500, 600, 700, 800, 900].min { abs($0 - weight) < abs($1 - weight) } ?? 400
        return face("Inter-\(cut)-\(size >= 20 ? "display" : "text")")
    }

    public static var condensedBlack: Face { face(condensed) }
}
