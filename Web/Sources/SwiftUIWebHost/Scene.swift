// The display list OpenSwiftUI makes of a view, written as SVG: colours, shapes and strokes, clips,
// opacity, transforms and shadows. What a stand-in can't make from shapes (a picture, a symbol)
// travels as a marked shape whose place is drawn with what was registered for it.
import Foundation
import OpenCoreGraphicsShims
@testable import OpenRenderBox
import OpenSwiftUI
@_spi(ForOpenSwiftUIOnly) @_spi(DisplayList_ViewSystem) @testable import OpenSwiftUICore

// MARK: What a marked shape stands for

public enum Payload: Hashable, Sendable {
    /// A picture file, scaled to fill its place and cut to it.
    case image(path: String)
    /// A hole the page shows something of its own through: the map, the trick.
    case hole(String)
    /// SVG markup drawn in a box of `width` by `height`, scaled to fit its place and centred;
    /// `currentColor` in it is the shape's own paint.
    case svg(markup: String, width: Double, height: Double)
}

public final class Payloads: @unchecked Sendable {
    public static let shared = Payloads()
    private var ids: [Payload: Int] = [:]
    private var payloads: [Payload] = []
    private let lock = NSLock()

    public func id(for payload: Payload) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let known = ids[payload] { return known }
        payloads.append(payload)
        ids[payload] = payloads.count - 1
        return payloads.count - 1
    }

    public subscript(id: Int) -> Payload? {
        lock.lock()
        defer { lock.unlock() }
        return payloads.indices.contains(id) ? payloads[id] : nil
    }
}

/// A shape that fills its place and says, to whoever writes the scene, what to draw there.
public struct PayloadShape: Shape {
    /// Far off to the left of anything drawn: where a marked shape's first point is.
    static let mark: CGFloat = -1_000_000
    let id: Int
    let label: String?

    /// `label`: what it's called in the list of what's on the screen, if it's to be there.
    public init(_ payload: Payload, label: String? = nil) {
        id = Payloads.shared.id(for: payload)
        self.label = label
    }

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: Self.mark - CGFloat(id), y: 0))
        if let label {
            path.move(to: Labels.shared.point(for: label))
        }
        path.addRect(rect)
        return path
    }
}

/// A shape that only says what's there, for the list of what's on the screen: it's filled with
/// nothing.
public struct LabelShape: Shape {
    let label: String

    public init(_ label: String) {
        self.label = label
    }

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: Labels.shared.point(for: label))
        path.addRect(rect)
        return path
    }
}

// MARK: What's on the screen, by name

/// Something drawn that a person could point at: a run of text by its words, a symbol by its
/// name. Where it is on the screen, and how much of it shows.
public struct Mark: Equatable, Sendable {
    public var label: String
    /// In the screen's points. Under a rotation or a scale it's where it would be without.
    public var frame: CGRect
    /// The part of `frame` that isn't cut away by what clips it. Empty when none of it shows.
    public var shown: CGRect

    public var center: CGPoint { CGPoint(x: shown.midX, y: shown.midY) }
}

/// The labels of marked shapes, by the number their path carries.
public final class Labels: @unchecked Sendable {
    public static let shared = Labels()
    /// Further off than a payload's mark: where a labelled shape's first point is.
    static let mark: CGFloat = -3_000_000
    private var ids: [String: Int] = [:]
    private var labels: [String] = []
    private let lock = NSLock()

    public func id(for label: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let known = ids[label] { return known }
        labels.append(label)
        ids[label] = labels.count - 1
        return labels.count - 1
    }

    subscript(id: Int) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return labels.indices.contains(id) ? labels[id] : nil
    }

    /// A first point for a path that says what the path is of. It draws nothing.
    public func point(for label: String) -> CGPoint {
        CGPoint(x: Self.mark - CGFloat(id(for: label)), y: 0)
    }
}

// MARK: A path's pieces

struct Stroke {
    var width: CGFloat
    var cap: Int32
    var join: Int32
    var miter: CGFloat
    var dash: [CGFloat]
    var phase: CGFloat
}

/// A run of a path that's drawn one way: filled, or stroked.
struct PathPiece {
    var records: [_ORBPathRecord]
    var stroke: Stroke?
}

extension Path {
    /// The path as plain moves, lines and curves, with what's stroked kept apart from what's
    /// filled: OpenRenderBox can't turn a stroke into its outline off Apple's platforms.
    func pieces() -> [PathPiece] {
        let rbPath = retainRBPath()
        defer { rbPath.release() }
        guard let records = rbPath._records() else { return [] }
        var done: [PathPiece] = []
        var plain: [_ORBPathRecord] = []
        var frames: [(header: _ORBPathRecord, plain: [_ORBPathRecord], done: Int)] = []
        for record in records {
            switch record.element {
            case .transformed, .trimmed, .stroked:
                frames.append((record, plain, done.count))
                plain = []
            case .end:
                guard let frame = frames.popLast() else { continue }
                let inner = _orbExpandedRecords(plain)
                switch frame.header.element {
                case .stroked:
                    let values = frame.header.values
                    done.append(
                        PathPiece(
                            records: inner,
                            stroke: Stroke(
                                width: values[0], cap: frame.header.stroke?.lineCap ?? 0,
                                join: frame.header.stroke?.lineJoin ?? 0, miter: values[1],
                                dash: frame.header.stroke?.dash ?? [], phase: values[2])))
                    plain = frame.plain
                default:
                    plain = frame.plain + _orbFinishFrame(frame.header, inner)
                    for index in frame.done..<done.count {
                        done[index].records = _orbFinishFrame(frame.header, done[index].records)
                    }
                }
            default:
                plain.append(record)
            }
        }
        // A mark's point says what the path is; it's not part of what's drawn.
        plain.removeAll { $0.element == .moveToPoint && $0.values[0] <= PayloadShape.mark / 2 }
        let rest = _orbExpandedRecords(plain)
        if !rest.isEmpty {
            done.insert(PathPiece(records: rest, stroke: nil), at: 0)
        }
        return done
    }
}

private func number(_ value: CGFloat) -> String {
    let rounded = (Double(value) * 1000).rounded() / 1000
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
}

private func pathData(_ records: [_ORBPathRecord]) -> String {
    var data = ""
    for record in records {
        let v = record.values
        switch record.element {
        case .moveToPoint: data += "M\(number(v[0])) \(number(v[1]))"
        case .addLineToPoint: data += "L\(number(v[0])) \(number(v[1]))"
        case .addQuadCurveToPoint: data += "Q\(number(v[0])) \(number(v[1])) \(number(v[2])) \(number(v[3]))"
        case .addCurveToPoint:
            data += "C\(number(v[0])) \(number(v[1])) \(number(v[2])) \(number(v[3])) \(number(v[4])) \(number(v[5]))"
        case .closeSubpath: data += "Z"
        default: break
        }
    }
    return data
}

// MARK: The scene

private struct PaintReader: ResolvedPaintVisitor {
    var color: Color.Resolved?
    var other: String?
    mutating func visitPaint<P>(_ paint: P) where P: ResolvedPaint {
        if let color = paint as? Color.Resolved {
            self.color = color
        } else {
            other = String(describing: P.self)
        }
    }
}

/// A scene as SVG, and what was in the display list that it doesn't draw.
public struct SceneSVG {
    public var svg: String
    /// What wasn't drawn, by kind, with how many times it came up.
    public var notDrawn: [String: Int]
    /// The text and symbols on the screen, in the order they're drawn.
    public var marks: [Mark]
}

struct SceneWriter {
    var defs = ""
    var body = ""
    var notDrawn: [String: Int] = [:]
    var marks: [Mark] = []
    private var serial = 0

    /// A shape's payload and label, from the points its path starts with.
    private func marks(of path: Path) -> (payload: Int?, label: String?) {
        guard case .path = path.storage else { return (nil, nil) }
        let rbPath = path.retainRBPath()
        defer { rbPath.release() }
        var payload: Int?
        var label: String?
        for record in rbPath._records()?.prefix(2) ?? [] {
            guard record.element == .moveToPoint, record.values[0] <= PayloadShape.mark else { break }
            if record.values[0] <= Labels.mark {
                label = Labels.shared[Int((Labels.mark - record.values[0]).rounded())]
            } else {
                payload = Int((PayloadShape.mark - record.values[0]).rounded())
            }
        }
        return (payload, label)
    }

    private mutating func skip(_ what: String) {
        notDrawn[what, default: 0] += 1
    }

    private mutating func id(_ prefix: String) -> String {
        serial += 1
        return "\(prefix)\(serial)"
    }

    private func fill(_ color: Color.Resolved, as attribute: String = "fill") -> String {
        let text = color.description
        let rgb = text.prefix(7)
        let alpha = Double(Int(text.suffix(2), radix: 16) ?? 255) / 255
        return alpha >= 0.999 ? "\(attribute)=\"\(rgb)\"" : "\(attribute)=\"\(rgb)\" \(attribute)-opacity=\"\(number(CGFloat(alpha)))\""
    }

    private func paths(_ path: Path, paint: String, evenOdd: Bool) -> String {
        var out = ""
        for piece in path.pieces() {
            let data = pathData(piece.records)
            if data.isEmpty { continue }
            if let stroke = piece.stroke {
                let caps = ["butt", "round", "square"]
                let joins = ["miter", "round", "bevel"]
                var attributes = "fill=\"none\" \(paint.replacingOccurrences(of: "fill", with: "stroke"))"
                attributes += " stroke-width=\"\(number(stroke.width))\""
                attributes += " stroke-linecap=\"\(caps[Int(stroke.cap) % 3])\" stroke-linejoin=\"\(joins[Int(stroke.join) % 3])\""
                attributes += " stroke-miterlimit=\"\(number(stroke.miter))\""
                if !stroke.dash.isEmpty {
                    attributes += " stroke-dasharray=\"\(stroke.dash.map(number).joined(separator: " "))\""
                    attributes += " stroke-dashoffset=\"\(number(stroke.phase))\""
                }
                out += "<path d=\"\(data)\" \(attributes)/>"
            } else {
                out += "<path d=\"\(data)\" \(paint)\(evenOdd ? " fill-rule=\"evenodd\"" : "")/>"
            }
        }
        return out
    }

    private func clipData(_ path: Path) -> String {
        path.pieces().filter { $0.stroke == nil }.map { pathData($0.records) }.joined()
    }

    private mutating func draw(_ payload: Payload, size: CGSize, ink: Color.Resolved?) {
        switch payload {
        case let .image(path):
            let href = path.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
            body += "<image href=\"\(href)\" width=\"\(number(size.width))\" height=\"\(number(size.height))\" preserveAspectRatio=\"xMidYMid slice\"/>"
        case let .hole(name):
            body += "<rect data-hole=\"\(name)\" width=\"\(number(size.width))\" height=\"\(number(size.height))\" fill=\"none\"/>"
        case let .svg(markup, width, height):
            let colour = ink.map { fill($0, as: "color").replacingOccurrences(of: "color-opacity", with: "opacity") } ?? ""
            body += "<svg width=\"\(number(size.width))\" height=\"\(number(size.height))\" viewBox=\"0 0 \(width) \(height)\" \(colour)>\(markup)</svg>"
        }
    }

    /// `origin`: where the list's own origin is on the screen. `clip`: what of the screen its
    /// items show in. Both for the marks; the SVG's groups carry the same for the drawing.
    mutating func write(_ list: DisplayList, origin: CGPoint = .zero, clip: CGRect = .infinite) {
        for item in list.items {
            let frame = item.frame
            let move = "translate(\(number(frame.minX)) \(number(frame.minY)))"
            let onScreen = frame.offsetBy(dx: origin.x, dy: origin.y)
            switch item.value {
            case .empty:
                break
            case let .content(content):
                switch content.value {
                case let .color(color):
                    body += "<rect x=\"\(number(frame.minX))\" y=\"\(number(frame.minY))\" width=\"\(number(frame.width))\" height=\"\(number(frame.height))\" \(fill(color))/>"
                case let .shape(path, paint, style):
                    var reader = PaintReader()
                    paint.visit(&reader)
                    let (payloadID, label) = marks(of: path)
                    if let label {
                        marks.append(Mark(label: label, frame: onScreen, shown: onScreen.intersection(clip)))
                    }
                    if let id = payloadID, let payload = Payloads.shared[id] {
                        body += "<g transform=\"\(move)\">"
                        draw(payload, size: frame.size, ink: reader.color)
                        body += "</g>"
                    } else if let color = reader.color {
                        body += "<g transform=\"\(move)\">\(paths(path, paint: fill(color), evenOdd: style.isEOFilled))</g>"
                    } else {
                        skip("paint \(reader.other ?? "?")")
                    }
                case let .shadow(path, shadow):
                    let filter = id("shadow")
                    defs += "<filter id=\"\(filter)\" x=\"-50%\" y=\"-50%\" width=\"200%\" height=\"200%\"><feGaussianBlur stdDeviation=\"\(number(shadow.radius / 2))\"/></filter>"
                    let offset = "translate(\(number(frame.minX + shadow.offset.width)) \(number(frame.minY + shadow.offset.height)))"
                    body += "<g transform=\"\(offset)\" filter=\"url(#\(filter))\">\(paths(path, paint: fill(shadow.color), evenOdd: false))</g>"
                case let .flattened(list, inner, _):
                    body += "<g transform=\"translate(\(number(frame.minX + inner.x)) \(number(frame.minY + inner.y)))\">"
                    write(list, origin: CGPoint(x: onScreen.minX + inner.x, y: onScreen.minY + inner.y), clip: clip)
                    body += "</g>"
                case .backdrop: skip("backdrop")
                case .chameleonColor: skip("chameleon colour")
                case .image: skip("image")
                case .platformView: skip("platform view")
                case .platformLayer: skip("platform layer")
                case .text: skip("text")
                case .drawing: skip("drawing")
                case .view: skip("view")
                case .placeholder: skip("placeholder")
                }
            case let .effect(effect, list):
                // An effect's children are placed from the item's own origin.
                var open = "<g transform=\"\(move)\">"
                var close = "</g>"
                var inside = onScreen.origin
                var showing = clip
                switch effect {
                case let .opacity(value):
                    if value <= 0 { continue }
                    open += "<g opacity=\"\(number(CGFloat(value)))\">"
                    close += "</g>"
                case let .transform(transform):
                    let affine: CGAffineTransform
                    switch transform {
                    case let .affine(value): affine = value
                    case let .rotation(data): affine = data.transform
                    case .projection, .rotation3D:
                        skip("3D transform")
                        affine = .identity
                    }
                    open += "<g transform=\"matrix(\(number(affine.a)) \(number(affine.b)) \(number(affine.c)) \(number(affine.d)) \(number(affine.tx)) \(number(affine.ty)))\">"
                    close += "</g>"
                    // For the marks, only how far it moves things is followed.
                    if affine.b == 0, affine.c == 0 {
                        inside.x += affine.tx
                        inside.y += affine.ty
                    }
                case let .clip(path, _, _):
                    let name = id("clip")
                    defs += "<clipPath id=\"\(name)\"><path d=\"\(clipData(path))\"/></clipPath>"
                    open += "<g clip-path=\"url(#\(name))\">"
                    close += "</g>"
                    showing = showing.intersection(onScreen)
                case let .filter(filter):
                    switch filter {
                    case let .shadow(shadow):
                        let name = id("shadow")
                        let colour = shadow.color.description
                        let alpha = Double(Int(colour.suffix(2), radix: 16) ?? 255) / 255
                        defs += "<filter id=\"\(name)\" x=\"-50%\" y=\"-50%\" width=\"200%\" height=\"200%\"><feDropShadow dx=\"\(number(shadow.offset.width))\" dy=\"\(number(shadow.offset.height))\" stdDeviation=\"\(number(shadow.radius / 2))\" flood-color=\"\(colour.prefix(7))\" flood-opacity=\"\(number(CGFloat(alpha)))\"/></filter>"
                        open += "<g filter=\"url(#\(name))\">"
                        close += "</g>"
                    case let .blur(blur):
                        let name = id("blur")
                        defs += "<filter id=\"\(name)\"><feGaussianBlur stdDeviation=\"\(number(blur.radius / 2))\"/></filter>"
                        open += "<g filter=\"url(#\(name))\">"
                        close += "</g>"
                    default:
                        skip("filter \(String(describing: filter).prefix(24))")
                    }
                case .mask: skip("mask")
                case .blendMode: skip("blend mode")
                default: break
                }
                body += open
                write(list, origin: inside, clip: showing)
                body += close
            case let .states(states):
                for (_, list) in states {
                    write(list, origin: origin, clip: clip)
                }
            }
        }
    }
}

extension DisplayList {
    /// The list as an SVG picture of `size` points, `scale` pixels to a point.
    func svg(size: CGSize, scale: CGFloat, background: String?) -> SceneSVG {
        var writer = SceneWriter()
        writer.write(self)
        var svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\""
        svg += " width=\"\(number(size.width * scale))\" height=\"\(number(size.height * scale))\""
        svg += " viewBox=\"0 0 \(number(size.width)) \(number(size.height))\">"
        svg += "<defs>\(writer.defs)</defs>"
        if let background {
            svg += "<rect width=\"100%\" height=\"100%\" fill=\"\(background)\"/>"
        }
        svg += writer.body + "</svg>"
        return SceneSVG(svg: svg, notDrawn: writer.notDrawn, marks: writer.marks)
    }

    /// The list's tree, a line an item: for a probe to read.
    func outline(indent: String = "") -> String {
        var out = ""
        for item in items {
            let frame = "\(number(item.frame.minX)),\(number(item.frame.minY)) \(number(item.frame.width))x\(number(item.frame.height))"
            switch item.value {
            case .empty:
                out += "\(indent)empty \(frame)\n"
            case let .content(content):
                switch content.value {
                case let .color(color): out += "\(indent)color \(frame) \(color.description)\n"
                case let .shape(path, paint, _):
                    var reader = PaintReader()
                    paint.visit(&reader)
                    let pieces = path.pieces().map { "\($0.stroke == nil ? "fill" : "stroke \($0.stroke!.width)") \(pathData($0.records).prefix(60))" }
                    out += "\(indent)shape \(frame) \(reader.color?.description ?? reader.other ?? "?") \(pieces)\n"
                case let .flattened(list, origin, _):
                    out += "\(indent)flattened \(frame) origin \(origin)\n" + list.outline(indent: indent + "  ")
                default:
                    out += "\(indent)content \(frame) \(String(describing: content.value).prefix(40))\n"
                }
            case let .effect(effect, list):
                out += "\(indent)effect \(frame) \(String(describing: effect).prefix(90))\n" + list.outline(indent: indent + "  ")
            case let .states(states):
                out += "\(indent)states \(frame)\n"
                for (_, list) in states {
                    out += list.outline(indent: indent + "  ")
                }
            }
        }
        return out
    }
}
