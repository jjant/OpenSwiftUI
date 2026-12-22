// Drawings from Lucide (https://lucide.dev, ISC License, Copyright (c) Lucide Contributors), some
// changed.
/// A drawing that stands in for one of the system's symbols, on Lucide's 24-unit grid.
public struct SymbolDrawing {
    /// SVG elements, drawn as strokes.
    public var markup: String
    /// The part of the grid that's drawn.
    public var crop: (x: Double, y: Double, width: Double, height: Double)
    /// Filled as well as stroked: the system's `.fill` variants.
    public var filled: Bool

    public init(markup: String, crop: (x: Double, y: Double, width: Double, height: Double), filled: Bool = false) {
        self.markup = markup
        self.crop = crop
        self.filled = filled
    }
}

public enum Symbols {
    /// The drawings by the system's names for them: the ones this module's own views show, and
    /// whatever an app adds.
    nonisolated(unsafe) public static var drawings: [String: SymbolDrawing] = [
        "checkmark": SymbolDrawing(markup: " <path d=\"M20 6 9 17l-5-5\" />", crop: (x: 3, y: 5, width: 18, height: 14), filled: false),
        "chevron.backward": SymbolDrawing(markup: " <path d=\"m15 18-6-6 6-6\" />", crop: (x: 8, y: 5, width: 8, height: 14), filled: false),
        "chevron.right": SymbolDrawing(markup: " <path d=\"m9 18 6-6-6-6\" />", crop: (x: 8, y: 5, width: 8, height: 14), filled: false),
        "delete.left": SymbolDrawing(markup: " <path d=\"M10 5a2 2 0 0 0-1.344.519l-6.328 5.74a1 1 0 0 0 0 1.481l6.328 5.741A2 2 0 0 0 10 19h10a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2z\" /> <path d=\"m12 9 6 6\" /> <path d=\"m18 9-6 6\" />", crop: (x: 1, y: 3, width: 22, height: 18), filled: false),
        "shift": SymbolDrawing(markup: " <path d=\"M9 19a1 1 0 0 0 1 1h4a1 1 0 0 0 1-1v-6a1 1 0 0 1 1-1h3.293a.707.707 0 0 0 .5-1.207l-7.086-7.086a1 1 0 0 0-1.414 0l-7.086 7.086a.707.707 0 0 0 .5 1.207H8a1 1 0 0 1 1 1z\" />", crop: (x: 2, y: 2, width: 20, height: 20), filled: false),
        "square": SymbolDrawing(markup: " <rect width=\"18\" height=\"18\" x=\"3\" y=\"3\" rx=\"2\" />", crop: (x: 2, y: 2, width: 20, height: 20), filled: false),
    ]
}
