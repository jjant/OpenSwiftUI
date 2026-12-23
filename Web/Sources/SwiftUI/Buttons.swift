// Buttons. OpenSwiftUI's `Button` works with a style of one's own; its system styles
// stop ("may not have Body == Never"). So `Button` here is OpenSwiftUI's with the titles set in
// this module's `Text`, and the system's styles are drawn by hand: the plain one every button
// has until it's given another, and the two bordered ones.
import SwiftUIWebHost
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI

public struct Button<Label: View>: View {
    let role: ButtonRole?
    let action: () -> Void
    let label: Label

    public init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        role = nil
        self.action = action
        self.label = label()
    }

    public init(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.role = role
        self.action = action
        self.label = label()
    }

    public var body: some View {
        OpenSwiftUI.Button(role: role, action: action) { label }
            .marked(role: role)
    }
}

extension Button where Label == Text {
    public init(_ title: String, action: @escaping () -> Void) {
        self.init(action: action) { Text(title) }
    }

    public init(_ title: String, role: ButtonRole?, action: @escaping () -> Void) {
        self.init(role: role, action: action) { Text(title) }
    }
}

/// The system's own style on iOS: the label in the tint, or in the foreground style if one was
/// set around the button; fainter while pressed, grey while it can't be.
struct SystemButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SystemButtonBody(configuration: configuration)
    }
}

private struct SystemButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.self) private var environment

    var body: some View {
        let text = TextEnvironment(environment)
        Group {
            if !text.isEnabled {
                configuration.label.foregroundStyle(Color(white: 0.24, opacity: 0.3))
            } else if configuration.role == .destructive {
                configuration.label.foregroundStyle(Color.red)
            } else if text.hasForeground {
                configuration.label
            } else {
                configuration.label.foregroundStyle(.tint)
            }
        }
        // All of its label's frame takes a touch, as the system's does, and not only what's drawn.
        .contentShape(Rectangle())
        .opacity(configuration.isPressed ? 0.3 : 1)
    }
}

/// `.borderedProminent`: the tint, filled, with white words.
struct ProminentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BorderedBody(configuration: configuration, prominent: true)
    }
}

/// `.bordered`: a faint fill of the tint, with words in the tint.
struct FaintButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BorderedBody(configuration: configuration, prominent: false)
    }
}

private struct BorderedBody: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let grey = Color(white: 0.47, opacity: 0.16)
        configuration.label
            .foregroundStyle(isEnabled ? (prominent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.tint)) : AnyShapeStyle(Color(white: 0.24, opacity: 0.3)))
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isEnabled ? (prominent ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.15))) : AnyShapeStyle(grey))
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    // More particular than OpenSwiftUI's `buttonStyle(_:)` over any style, so these are what
    // `.buttonStyle(.borderedProminent)` and `.buttonStyle(.bordered)` come to.
    public func buttonStyle(_ style: BorderedProminentButtonStyle) -> some View {
        buttonStyle(ProminentButtonStyle())
    }

    public func buttonStyle(_ style: BorderedButtonStyle) -> some View {
        buttonStyle(FaintButtonStyle())
    }
}
