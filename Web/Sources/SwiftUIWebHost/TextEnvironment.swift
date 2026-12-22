// What the environment says of text, read out of OpenSwiftUI as plain values: its `Font` can't be
// resolved off Apple's platforms (that needs CoreText), so it's taken apart by reflection.
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI
@_spi(ForOpenSwiftUIOnly) @testable import OpenSwiftUICore

/// A font as the screens ask for it, before any face is picked.
public struct FontSpec: Hashable, Sendable {
    /// In points, at the default text size.
    public var size: Double = 17
    /// The text style it came from (`body`, `caption2`...), if one.
    public var style: String? = "body"
    /// `Font.Weight`'s own number (regular 0, semibold 0.3, black 0.62). None: the style's.
    public var weight: Double?
    /// `Font.Width`'s own number: below zero is condensed.
    public var width: Double?
    public var monoDigits = false
    public var italic = false

    public init() {}

    /// Sizes of the text styles at the default text size, as iOS has them.
    static let styleSizes: [String: Double] = [
        "largeTitle": 34, "title": 28, "title2": 22, "title3": 20, "headline": 17, "body": 17, "callout": 16,
        "subheadline": 15, "footnote": 13, "caption": 12, "caption2": 11, "extraLargeTitle": 36,
        "extraLargeTitle2": 28, "caption3": 10,
    ]
}

private func weightValue(_ any: Any) -> Double? {
    // `Font.Weight` or an optional of it: a struct with one number.
    let mirror = Mirror(reflecting: any)
    if mirror.displayStyle == .optional {
        return mirror.children.first.flatMap { weightValue($0.value) }
    }
    for child in mirror.children where child.label == "value" {
        return (child.value as? CGFloat).map { Double($0) }
    }
    return nil
}

private func unwrap(_ any: Any) -> Any? {
    let mirror = Mirror(reflecting: any)
    guard mirror.displayStyle == .optional else { return any }
    return mirror.children.first?.value
}

private func apply(modifier name: String, value: Any?, to spec: inout FontSpec) {
    if name.contains("BoldModifier") {
        spec.weight = 0.4
    } else if name.contains("ItalicModifier") {
        spec.italic = true
    } else if name.contains("MonospacedDigitModifier") {
        spec.monoDigits = true
    } else if name.contains("WeightModifier"), let value {
        for child in Mirror(reflecting: value).children where child.label == "weight" {
            spec.weight = weightValue(child.value) ?? spec.weight
        }
    } else if name.contains("WidthModifier"), let value {
        for child in Mirror(reflecting: value).children where child.label == "width" {
            spec.width = (child.value as? CGFloat).map { Double($0) } ?? weightValue(child.value)
        }
    }
}

private func read(provider: Any, into spec: inout FontSpec) {
    let name = String(describing: type(of: provider))
    let fields = Dictionary(Mirror(reflecting: provider).children.compactMap { child in child.label.map { ($0, child.value) } }) { a, _ in a }
    if name.hasPrefix("SystemProvider") {
        spec.size = (fields["size"] as? CGFloat).map { Double($0) } ?? spec.size
        spec.style = nil
        spec.weight = fields["weight"].flatMap(weightValue)
    } else if name.hasPrefix("TextStyleProvider") {
        let style = fields["style"].map { String(describing: $0) } ?? "body"
        spec.style = style
        spec.size = FontSpec.styleSizes[style] ?? 17
        spec.weight = fields["weight"].flatMap(weightValue)
    } else if name.hasPrefix("ModifierProvider") || name.hasPrefix("StaticModifierProvider") {
        if let base = fields["base"] as? Font {
            read(font: base, into: &spec)
        }
        // One made with `width(_:)` or `weight(_:)` is in a box: the box's type says which it is.
        if let box = fields["modifier"] as? AnyFontModifier {
            let inner = Mirror(reflecting: box).children.first { $0.label == "modifier" }?.value
            apply(modifier: String(describing: type(of: box)), value: inner, to: &spec)
        } else {
            apply(modifier: name, value: fields["modifier"], to: &spec)
        }
    } else if let size = fields["size"] as? CGFloat {
        // A named font: its size is all that's kept.
        spec.size = Double(size)
        spec.style = nil
    }
}

private func read(font: Font, into spec: inout FontSpec) {
    // Font holds a box (a class) whose subclass holds the provider as `base`.
    for child in Mirror(reflecting: font).children where child.label == "provider" {
        for field in Mirror(reflecting: child.value).children where field.label == "base" {
            read(provider: field.value, into: &spec)
        }
    }
}

extension FontSpec {
    public init(_ font: Font) {
        self.init()
        read(font: font, into: &self)
    }
}

/// How text is to be set, as the environment has it.
public struct TextEnvironment: Hashable, Sendable {
    /// The environment's font as it was set, before `fontWeight`, `bold` and the like.
    private var base = FontSpec()
    /// Those, as the changes they make: a spec whose set fields override.
    private var tweaks = FontSpec()
    private var tweaksBold = false
    /// Whether a font was set at all.
    public var hasFont = false
    public var uppercase = false
    public var lowercase = false
    public var lineLimit: Int?
    public var lineSpacing: Double = 0
    /// -1 leading, 0 centre, 1 trailing.
    public var alignment = -1
    public var underline = false
    public var strikethrough = false
    public var tracking: Double = 0
    /// Whether a foreground style was set: a plain button's label takes the tint unless one was.
    public var hasForeground = false
    public var isEnabled = true

    public init() {}

    public init(_ environment: EnvironmentValues) {
        if let font = environment.font {
            base = FontSpec(font)
            hasFont = true
        }
        tweaks.style = nil
        for modifier in environment.fontModifiers {
            let name = String(describing: type(of: modifier))
            var value: Any?
            for child in Mirror(reflecting: modifier).children where child.label == "modifier" {
                value = child.value
            }
            apply(modifier: name, value: value, to: &tweaks)
        }
        switch environment.textCase as OpenSwiftUICore.Text.Case? {
        case .uppercase: uppercase = true
        case .lowercase: lowercase = true
        default: break
        }
        lineLimit = environment.lineLimit
        lineSpacing = Double(environment.lineSpacing)
        switch environment.multilineTextAlignment {
        case .leading: alignment = -1
        case .center: alignment = 0
        case .trailing: alignment = 1
        }
        underline = environment.underlineStyle != nil
        strikethrough = environment.strikethroughStyle != nil
        tracking = Double(environment.defaultTracking + environment.defaultKerning)
        hasForeground = environment.foregroundStyle != nil || environment.foregroundColor != nil
        isEnabled = environment.isEnabled
    }

    /// The font text is set in: its own if it has one, the environment's if not, with what the
    /// environment changes of either.
    public func font(_ own: Font? = nil) -> FontSpec {
        var spec = own.map { FontSpec($0) } ?? base
        if let weight = tweaks.weight { spec.weight = weight }
        if let width = tweaks.width { spec.width = width }
        if tweaks.monoDigits { spec.monoDigits = true }
        if tweaks.italic { spec.italic = true }
        return spec
    }
}

/// The tag a view was given with `.tag(_:)`, read from a variadic child's traits.
public func tagValue<V: Hashable>(of child: _VariadicView.Children.Element, as type: V.Type = V.self) -> V? {
    if case let .tagged(value) = child[TagValueTraitKey<V>.self] {
        return value
    }
    // A picker over an optional takes tags of the wrapped type too.
    return nil
}

/// The fewest lines `lineLimit(_:)` over a range asks to keep room for.
public func lowerLineLimit(_ environment: EnvironmentValues) -> Int? {
    environment.lowerLineLimit
}
