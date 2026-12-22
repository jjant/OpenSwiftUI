// A TrueType file, read just far enough to set text: which glyph a character is, how far each
// glyph advances, and its outline. No shaping: no kerning, ligatures or features.
import Foundation

public struct FontPoint: Equatable, Sendable {
    public var x, y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A step of an outline, in font units with y up.
public enum OutlineStep: Equatable, Sendable {
    case move(FontPoint)
    case line(FontPoint)
    case quad(control: FontPoint, to: FontPoint)
    case close
}

public enum FaceError: Error {
    case notTrueType(String)
    case missingTable(String)
}

public final class Face: @unchecked Sendable {
    public let name: String
    public let unitsPerEm: Double
    /// From `hhea`, in font units: above the baseline, below it (negative), and between lines.
    public let ascender, descender, lineGap: Double
    /// From `OS/2`, in font units. Zero when the file doesn't say.
    public let capHeight, xHeight: Double

    private let bytes: [UInt8]
    private var tables: [String: (offset: Int, length: Int)] = [:]
    private let glyphCount: Int
    private let longMetrics: Int
    private let longLoca: Bool
    private var segments: [(first: UInt32, last: UInt32, map: (UInt32) -> UInt16)] = []
    private var outlines: [UInt16: [OutlineStep]] = [:]
    private let lock = NSLock()

    public convenience init(path: String) throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        try self.init(data: data, name: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
    }

    public init(data: Data, name: String) throws {
        self.name = name
        bytes = [UInt8](data)
        guard bytes.count > 12 else { throw FaceError.notTrueType("too short") }
        let version = Self.u32(bytes, 0)
        guard version == 0x0001_0000 || version == 0x7472_7565 else {
            throw FaceError.notTrueType("sfnt version \(String(version, radix: 16)): not glyf outlines")
        }
        let count = Int(Self.u16(bytes, 4))
        var found: [String: (offset: Int, length: Int)] = [:]
        for index in 0..<count {
            let at = 12 + index * 16
            let tag = String(decoding: bytes[at..<at + 4], as: UTF8.self)
            found[tag] = (Int(Self.u32(bytes, at + 8)), Int(Self.u32(bytes, at + 12)))
        }
        tables = found
        func table(_ tag: String) throws -> Int {
            guard let entry = found[tag] else { throw FaceError.missingTable(tag) }
            return entry.offset
        }
        let head = try table("head")
        unitsPerEm = Double(Self.u16(bytes, head + 18))
        longLoca = Self.i16(bytes, head + 50) != 0
        let hhea = try table("hhea")
        ascender = Double(Self.i16(bytes, hhea + 4))
        descender = Double(Self.i16(bytes, hhea + 6))
        lineGap = Double(Self.i16(bytes, hhea + 8))
        longMetrics = Int(Self.u16(bytes, hhea + 34))
        glyphCount = Int(Self.u16(bytes, try table("maxp") + 4))
        if let os2 = found["OS/2"], Self.u16(bytes, os2.offset) >= 2, os2.length >= 90 {
            xHeight = Double(Self.i16(bytes, os2.offset + 86))
            capHeight = Double(Self.i16(bytes, os2.offset + 88))
        } else {
            xHeight = 0
            capHeight = 0
        }
        _ = try table("hmtx")
        _ = try table("loca")
        _ = try table("glyf")
        try readCharacterMap(at: try table("cmap"))
    }

    // MARK: Characters

    private func readCharacterMap(at cmap: Int) throws {
        let count = Int(Self.u16(bytes, cmap + 2))
        var best: (rank: Int, offset: Int)?
        for index in 0..<count {
            let at = cmap + 4 + index * 8
            let platform = Self.u16(bytes, at)
            let encoding = Self.u16(bytes, at + 2)
            let offset = cmap + Int(Self.u32(bytes, at + 4))
            let format = Self.u16(bytes, offset)
            let rank: Int
            switch (platform, encoding, format) {
            case (3, 10, 12), (0, 4, 12), (0, 6, 12): rank = 3
            case (3, 1, 4), (0, _, 4): rank = 2
            default: continue
            }
            if best == nil || rank > best!.rank {
                best = (rank, offset)
            }
        }
        guard let best else { throw FaceError.missingTable("cmap: no Unicode subtable") }
        let at = best.offset
        if Self.u16(bytes, at) == 12 {
            let groups = Int(Self.u32(bytes, at + 12))
            for group in 0..<groups {
                let entry = at + 16 + group * 12
                let first = Self.u32(bytes, entry)
                let last = Self.u32(bytes, entry + 4)
                let glyph = Self.u32(bytes, entry + 8)
                segments.append((first, last, { UInt16(truncatingIfNeeded: glyph + ($0 - first)) }))
            }
        } else {
            let segCount = Int(Self.u16(bytes, at + 6)) / 2
            let ends = at + 14
            let starts = ends + segCount * 2 + 2
            let deltas = starts + segCount * 2
            let ranges = deltas + segCount * 2
            let bytes = bytes
            for segment in 0..<segCount {
                let last = UInt32(Self.u16(bytes, ends + segment * 2))
                let first = UInt32(Self.u16(bytes, starts + segment * 2))
                let delta = Self.u16(bytes, deltas + segment * 2)
                let rangeAt = ranges + segment * 2
                let range = Int(Self.u16(bytes, rangeAt))
                if first == 0xFFFF { continue }
                if range == 0 {
                    segments.append((first, last, { UInt16(truncatingIfNeeded: $0) &+ delta }))
                } else {
                    segments.append((first, last, { code in
                        let glyph = Self.u16(bytes, rangeAt + range + Int(code - first) * 2)
                        return glyph == 0 ? 0 : glyph &+ delta
                    }))
                }
            }
        }
        segments.sort { $0.first < $1.first }
    }

    /// The glyph of a character. Zero (the missing glyph) when the face has none.
    public func glyph(for scalar: Unicode.Scalar) -> UInt16 {
        let code = scalar.value
        var low = 0
        var high = segments.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let segment = segments[middle]
            if code < segment.first {
                high = middle - 1
            } else if code > segment.last {
                low = middle + 1
            } else {
                return segment.map(code)
            }
        }
        return 0
    }

    // MARK: Advances

    /// How far a glyph advances, in font units.
    public func advance(_ glyph: UInt16) -> Double {
        let hmtx = tables["hmtx"]!.offset
        let index = min(Int(glyph), longMetrics - 1)
        return Double(Self.u16(bytes, hmtx + index * 4))
    }

    // MARK: Outlines

    /// A glyph's outline, in font units with y up. Empty for a space.
    public func outline(_ glyph: UInt16) -> [OutlineStep] {
        lock.lock()
        defer { lock.unlock() }
        if let known = outlines[glyph] { return known }
        let steps = readOutline(glyph, depth: 0)
        outlines[glyph] = steps
        return steps
    }

    private func glyphRange(_ glyph: UInt16) -> (start: Int, end: Int)? {
        guard Int(glyph) < glyphCount else { return nil }
        let loca = tables["loca"]!.offset
        let glyf = tables["glyf"]!.offset
        let start: Int
        let end: Int
        if longLoca {
            start = Int(Self.u32(bytes, loca + Int(glyph) * 4))
            end = Int(Self.u32(bytes, loca + Int(glyph) * 4 + 4))
        } else {
            start = Int(Self.u16(bytes, loca + Int(glyph) * 2)) * 2
            end = Int(Self.u16(bytes, loca + Int(glyph) * 2 + 2)) * 2
        }
        return end > start ? (glyf + start, glyf + end) : nil
    }

    private func readOutline(_ glyph: UInt16, depth: Int) -> [OutlineStep] {
        guard depth < 8, let range = glyphRange(glyph) else { return [] }
        let at = range.start
        let contours = Int(Self.i16(bytes, at))
        return contours >= 0 ? simpleOutline(at: at, contours: contours) : compositeOutline(at: at, depth: depth)
    }

    private func simpleOutline(at: Int, contours: Int) -> [OutlineStep] {
        guard contours > 0 else { return [] }
        var cursor = at + 10
        var ends: [Int] = []
        for _ in 0..<contours {
            ends.append(Int(Self.u16(bytes, cursor)))
            cursor += 2
        }
        let points = ends.last! + 1
        cursor += 2 + Int(Self.u16(bytes, cursor))
        var flags: [UInt8] = []
        while flags.count < points {
            let flag = bytes[cursor]
            cursor += 1
            flags.append(flag)
            if flag & 0x08 != 0 {
                let times = Int(bytes[cursor])
                cursor += 1
                for _ in 0..<times where flags.count < points { flags.append(flag) }
            }
        }
        func coordinates(short: UInt8, same: UInt8) -> [Double] {
            var values: [Double] = []
            var value = 0
            for flag in flags {
                if flag & short != 0 {
                    let delta = Int(bytes[cursor])
                    cursor += 1
                    value += flag & same != 0 ? delta : -delta
                } else if flag & same == 0 {
                    value += Int(Self.i16(bytes, cursor))
                    cursor += 2
                }
                values.append(Double(value))
            }
            return values
        }
        let xs = coordinates(short: 0x02, same: 0x10)
        let ys = coordinates(short: 0x04, same: 0x20)

        var steps: [OutlineStep] = []
        var first = 0
        for end in ends {
            let count = end - first + 1
            defer { first = end + 1 }
            guard count >= 2 else { continue }
            func point(_ index: Int) -> (FontPoint, Bool) {
                let at = first + (index % count + count) % count
                return (FontPoint(x: xs[at], y: ys[at]), flags[at] & 0x01 != 0)
            }
            func middle(_ a: FontPoint, _ b: FontPoint) -> FontPoint {
                FontPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            }
            // Start on a point of the curve: the first one that is, or between two that aren't.
            var startIndex = 0
            var start: FontPoint
            if let onCurve = (0..<count).first(where: { point($0).1 }) {
                startIndex = onCurve
                start = point(onCurve).0
            } else {
                start = middle(point(0).0, point(1).0)
                startIndex = 0
                steps.append(.move(start))
                var control = point(0).0
                for offset in 1...count {
                    let next = point(offset).0
                    let to = offset == count ? start : middle(control, next)
                    steps.append(.quad(control: control, to: to))
                    control = next
                }
                steps.append(.close)
                continue
            }
            steps.append(.move(start))
            var pending: FontPoint?
            for offset in 1...count {
                let (next, on) = point(startIndex + offset)
                if on {
                    if let control = pending {
                        steps.append(.quad(control: control, to: next))
                        pending = nil
                    } else {
                        steps.append(.line(next))
                    }
                } else {
                    if let control = pending {
                        steps.append(.quad(control: control, to: middle(control, next)))
                    }
                    pending = next
                }
            }
            if let control = pending {
                steps.append(.quad(control: control, to: start))
            }
            steps.append(.close)
        }
        return steps
    }

    private func compositeOutline(at: Int, depth: Int) -> [OutlineStep] {
        var steps: [OutlineStep] = []
        var cursor = at + 10
        while true {
            let flags = Self.u16(bytes, cursor)
            let component = Self.u16(bytes, cursor + 2)
            cursor += 4
            var dx = 0.0
            var dy = 0.0
            if flags & 0x0001 != 0 {
                if flags & 0x0002 != 0 {
                    dx = Double(Self.i16(bytes, cursor))
                    dy = Double(Self.i16(bytes, cursor + 2))
                }
                cursor += 4
            } else {
                if flags & 0x0002 != 0 {
                    dx = Double(Int8(bitPattern: bytes[cursor]))
                    dy = Double(Int8(bitPattern: bytes[cursor + 1]))
                }
                cursor += 2
            }
            var a = 1.0, b = 0.0, c = 0.0, d = 1.0
            func fixed() -> Double {
                defer { cursor += 2 }
                return Double(Self.i16(bytes, cursor)) / 16384
            }
            if flags & 0x0008 != 0 {
                a = fixed()
                d = a
            } else if flags & 0x0040 != 0 {
                a = fixed()
                d = fixed()
            } else if flags & 0x0080 != 0 {
                a = fixed()
                b = fixed()
                c = fixed()
                d = fixed()
            }
            func place(_ point: FontPoint) -> FontPoint {
                FontPoint(x: a * point.x + c * point.y + dx, y: b * point.x + d * point.y + dy)
            }
            for step in readOutline(component, depth: depth + 1) {
                switch step {
                case let .move(to): steps.append(.move(place(to)))
                case let .line(to): steps.append(.line(place(to)))
                case let .quad(control, to): steps.append(.quad(control: place(control), to: place(to)))
                case .close: steps.append(.close)
                }
            }
            if flags & 0x0020 == 0 { break }
        }
        return steps
    }

    // MARK: Bytes

    private static func u16(_ bytes: [UInt8], _ at: Int) -> UInt16 {
        UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1])
    }

    private static func i16(_ bytes: [UInt8], _ at: Int) -> Int16 {
        Int16(bitPattern: u16(bytes, at))
    }

    private static func u32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        UInt32(bytes[at]) << 24 | UInt32(bytes[at + 1]) << 16 | UInt32(bytes[at + 2]) << 8 | UInt32(bytes[at + 3])
    }
}
