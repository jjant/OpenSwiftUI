// The rest of SwiftUI that OpenSwiftUI lacks or can't draw here: links out of the
// app, the scene's phase, sharing, the bar material, and accessibility's words (kept, to check).
import SwiftUIWebHost
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI

// MARK: Out of the app

/// What was asked of the system to open, and what it hands over: for the page.
public final class Outside: @unchecked Sendable {
    public static let shared = Outside()
    /// The links the app opened, in order.
    public private(set) var opened: [URL] = []
    var handlers: [(URL) -> Void] = []

    /// What opens a link: the page.
    public var opener: (URL) -> Void = { _ in }

    func open(_ url: URL) {
        opened.append(url)
        opener(url)
    }

    /// Hands the app a link, as the system does when one of its links is tapped.
    public func deliver(_ url: URL) {
        for handler in handlers { handler(url) }
    }
}

public struct OpenURLAction {
    public func callAsFunction(_ url: URL) {
        Outside.shared.open(url)
    }
}

private struct OpenURLKey: EnvironmentKey {
    static let defaultValue = OpenURLAction()
}

public enum ScenePhase: Comparable {
    case background, inactive, active
}

private struct ScenePhaseKey: EnvironmentKey {
    static let defaultValue = ScenePhase.active
}

extension EnvironmentValues {
    public var openURL: OpenURLAction { self[OpenURLKey.self] }
    public var scenePhase: ScenePhase {
        get { self[ScenePhaseKey.self] }
        set { self[ScenePhaseKey.self] = newValue }
    }
}

public struct ShareLink<Label: View>: View {
    let label: Label

    public init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) {
        self.label = label()
    }

    public var body: some View {
        Button {
            Notes.shared.add("the share sheet isn't stood in for: tapping Share does nothing here")
        } label: {
            label
        }
    }
}

extension View {
    public func onOpenURL(perform action: @escaping (URL) -> Void) -> some View {
        onAppear { Outside.shared.handlers = [action] }
    }

    public func scrollContentBackground(_ visibility: Visibility) -> some View { self }
}

// MARK: Materials

extension View {
    // OpenSwiftUI draws nothing for a material off Apple's platforms. More particular than its
    // `background(_:)` over any style, so `.background(.bar)` comes here: a bar's see-through
    // white, which is what `.bar` is over a light page.
    public func background(_ material: Material) -> some View {
        background {
            Chrome.bar.ignoresSafeArea(edges: .bottom)
        }
    }
}

// MARK: Accessibility

extension View {
    /// What VoiceOver would call it is in the list of what's on the screen, so a test can tap a
    /// button that's only a picture by its name, as a person who hears the screen does.
    public func accessibilityLabel(_ label: String) -> some View {
        background(LabelShape(label).fill(Color.black.opacity(0.001)).allowsHitTesting(false))
    }
    public func accessibilityValue(_ value: String) -> some View { self }
    public func accessibilityHidden(_ hidden: Bool) -> some View { self }
    public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> some View { self }
    public func accessibilityAdjustableAction(
        _ handler: @escaping (AccessibilityAdjustmentDirection) -> Void
    ) -> some View { self }
}

// MARK: Calls that OpenSwiftUI finds ambiguous and SwiftUI doesn't

// `background(_:in:)` has an overload for `Shape` and one for `InsettableShape`, as SwiftUI's does;
// here the compiler can't pick between them for a shape that is both.
extension View {
    public func background<S: ShapeStyle>(_ style: S, in shape: Circle) -> some View {
        background { shape.fill(style) }
    }

    public func background<S: ShapeStyle>(_ style: S, in shape: Capsule) -> some View {
        background { shape.fill(style) }
    }

    public func background<S: ShapeStyle>(_ style: S, in shape: RoundedRectangle) -> some View {
        background { shape.fill(style) }
    }
}

// MARK: What OpenSwiftUI has only where CoreText is

extension Font.Width {
    public static let condensed = Font.Width(-0.2)
}
