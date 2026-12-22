// Stroked shapes: the engine can't yet tell whether a point is on a stroke (it stops
// where CoreGraphics would turn the stroke into an outline), so a tap that reaches a stroked shape
// would stop the app. These draw the same stroke and let taps through it: on a phone the line
// itself would take them, which matters to no screen here (each is drawn over what's tapped).
import OpenCoreGraphicsShims
import OpenSwiftUI

/// The shapes whose strokes are drawn this way: SwiftUI's own, and any of an app that says so.
public protocol Strokable {}

extension Rectangle: Strokable {}
extension Circle: Strokable {}
extension Capsule: Strokable {}
extension Ellipse: Strokable {}
extension RoundedRectangle: Strokable {}

// The engine's own, called where the shape isn't known to be `Strokable`.
private func engineStroke<T: Shape, S: ShapeStyle>(_ shape: T, _ content: S, _ style: StrokeStyle) -> some View {
    shape.stroke(content, style: style)
}

private func engineStrokeBorder<T: InsettableShape, S: ShapeStyle>(_ shape: T, _ content: S, _ style: StrokeStyle) -> some View {
    shape.strokeBorder(content, style: style)
}

extension Shape where Self: Strokable {
    public func stroke<S: ShapeStyle>(_ content: S, style: StrokeStyle) -> some View {
        engineStroke(self, content, style).allowsHitTesting(false)
    }

    public func stroke<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1) -> some View {
        engineStroke(self, content, StrokeStyle(lineWidth: lineWidth)).allowsHitTesting(false)
    }
}

extension InsettableShape where Self: Strokable {
    public func strokeBorder<S: ShapeStyle>(_ content: S, style: StrokeStyle) -> some View {
        engineStrokeBorder(self, content, style).allowsHitTesting(false)
    }

    public func strokeBorder<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1) -> some View {
        engineStrokeBorder(self, content, StrokeStyle(lineWidth: lineWidth)).allowsHitTesting(false)
    }
}
