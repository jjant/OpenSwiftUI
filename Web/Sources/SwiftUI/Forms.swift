// Forms and what's in them: Form, Section, LabeledContent, TextField, TextEditor and
// Picker. OpenSwiftUI has none of them drawn. These are iOS's grouped form by hand: grey behind,
// each section's rows on a white rounded card with a hairline between them.
import SwiftUIWebHost
import Foundation
import OpenCoreGraphicsShims
import OpenObservation
import OpenSwiftUI

public struct Form<Content: View>: View {
    let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Chrome.grouped)
    }
}

public struct Section<Parent: View, Content: View, Footer: View>: View {
    let parent: Parent
    let content: Content
    let footer: Footer

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            parent
                .font(.footnote)
                .textCase(.uppercase)
                .foregroundStyle(Chrome.secondary)
                .padding(.horizontal, 16)
                .padding(.bottom, 7)
            _VariadicView.Tree(RowsRoot()) {
                content
            }
            footer
                .font(.footnote)
                .foregroundStyle(Chrome.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 7)
        }
        .padding(.bottom, 22)
    }
}

extension Section where Parent == EmptyView, Footer == EmptyView {
    public init(@ViewBuilder content: () -> Content) {
        self.init(parent: EmptyView(), content: content(), footer: EmptyView())
    }
}

extension Section where Parent == Text, Footer == EmptyView {
    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(parent: Text(title), content: content(), footer: EmptyView())
    }
}

extension Section where Parent == EmptyView {
    public init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(parent: EmptyView(), content: content(), footer: footer())
    }
}

/// A section's rows on their card, a hairline between one and the next.
private struct RowsRoot: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        VStack(spacing: 0) {
            ForEach(children) { child in
                child
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, minHeight: Chrome.rowHeight, alignment: .leading)
                    .padding(.horizontal, 16)
                if child.id != last {
                    Chrome.separator.frame(height: 1 / 3).padding(.leading, 16)
                }
            }
        }
        .background(Chrome.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

public struct LabeledContent<Label: View, Content: View>: View {
    let label: Label
    let content: Content

    public var body: some View {
        HStack {
            label
            Spacer(minLength: 8)
            content
        }
    }
}

extension LabeledContent where Label == Text {
    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(label: Text(title), content: content())
    }
}

// MARK: Writing

/// The text fields on the screen, by their titles, and the one that's written in: the page
/// writes into one as a person would with the keyboard, which is only drawn (`KeyboardPicture`).
@Observable
public final class Keyboard: @unchecked Sendable {
    public static let shared = Keyboard()
    /// How tall the keyboard is with the home indicator's strip under it, on the phone stood in.
    static let height: CGFloat = 336

    @ObservationIgnored private var fields: [String: Binding<String>] = [:]
    /// The title of the field that's written in, if one is: the keyboard is up while it is.
    public private(set) var focused: String?

    func set(_ title: String, _ text: Binding<String>) {
        fields[title] = text
    }

    /// Sets a field's text, as typing it would: the field is the one written in from then on.
    /// Returns whether there's such a field.
    @discardableResult
    public func type(_ text: String, into title: String) -> Bool {
        guard let field = fields[title] else { return false }
        focus(title)
        field.wrappedValue = text
        return true
    }

    /// A key of the computer's own keyboard, into the field that's written in.
    public func key(_ key: String) {
        guard let focused, let field = fields[focused] else { return }
        if key == "Backspace" {
            if !field.wrappedValue.isEmpty { field.wrappedValue.removeLast() }
        } else {
            field.wrappedValue += key
        }
    }

    public var titles: [String] { fields.keys.sorted() }

    func focus(_ title: String) {
        if focused != title { focused = title }
    }

    /// The field is gone, or was left: the keyboard goes down if it was this one's.
    func leave(_ title: String) {
        if focused == title { focused = nil }
    }

    /// The keyboard goes down, as its return key or a tap elsewhere has it.
    public func dismiss() {
        if focused != nil { focused = nil }
    }
}

/// What makes a field the one written in: a tap, or the screen's own focus state.
private struct Focusable: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { Keyboard.shared.focus(title) }
            .onDisappear { Keyboard.shared.leave(title) }
    }
}

/// A field that the screen focuses itself (`.focused($state)`): the keyboard follows the state,
/// and the state the keyboard.
private struct FocusFollower: ViewModifier {
    let title: String
    let condition: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content
            .onAppear {
                // The engine has nowhere to take the state to: what the screen asks of it is
                // looked for after each update.
                AfterUpdate.look("focus " + title) { _ in
                    guard let wants = takeFocusAsked(condition) else { return }
                    if wants {
                        Keyboard.shared.focus(title)
                    } else {
                        Keyboard.shared.leave(title)
                    }
                }
            }
            .onDisappear { AfterUpdate.stop("focus " + title) }
    }
}

public struct TextField: View {
    let title: String
    @Binding var text: String
    let axis: Axis
    @Environment(\.self) private var environment

    public init(_ title: String, text: Binding<String>) {
        self.title = title
        _text = text
        axis = .horizontal
    }

    public init(_ title: String, text: Binding<String>, axis: Axis) {
        self.title = title
        _text = text
        self.axis = axis
    }

    public var body: some View {
        Keyboard.shared.set(title, $text)
        // Along a line it's one line; down the page it grows, from the fewest lines asked for.
        let fewest = axis == .vertical ? lowerLineLimit(environment) ?? 1 : 1
        return Group {
            if text.isEmpty {
                Text(title).foregroundStyle(Chrome.faint)
            } else {
                Text(text)
            }
        }
        .lineLimit(axis == .vertical ? environment.lineLimit : 1)
        .frame(maxWidth: .infinity, minHeight: 22 * CGFloat(fewest), alignment: .topLeading)
        .modifier(Focusable(title: title))
    }
}

public struct TextEditor: View {
    static let title = "TextEditor"
    @Binding var text: String

    public init(text: Binding<String>) {
        _text = text
    }

    public var body: some View {
        Keyboard.shared.set(Self.title, $text)
        return Text(text)
            .padding(.horizontal, 5)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .modifier(Focusable(title: Self.title))
    }

    // More particular than OpenSwiftUI's `focused(_:)`, which has no keyboard to bring up.
    public func focused(_ condition: FocusState<Bool>.Binding) -> some View {
        modifier(FocusFollower(title: Self.title, condition: condition))
    }
}

// MARK: Picker

enum PickerKind {
    case menu, segmented, navigationLink
}

private struct PickerKindKey: EnvironmentKey {
    static let defaultValue = PickerKind.menu
}

extension EnvironmentValues {
    var pickerKind: PickerKind {
        get { self[PickerKindKey.self] }
        set { self[PickerKindKey.self] = newValue }
    }
}

extension View {
    // More particular than OpenSwiftUI's `pickerStyle(_:)` over any style, which this module's
    // picker wouldn't hear of.
    public func pickerStyle(_ style: SegmentedPickerStyle) -> some View {
        environment(\.pickerKind, .segmented)
    }

    public func pickerStyle(_ style: NavigationLinkPickerStyle) -> some View {
        environment(\.pickerKind, .navigationLink)
    }
}

public struct Picker<SelectionValue: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: SelectionValue
    let content: Content
    @Environment(\.pickerKind) private var kind

    public init(_ title: String, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.title = title
        _selection = selection
        self.content = content()
    }

    public var body: some View {
        switch kind {
        case .segmented:
            _VariadicView.Tree(SegmentsRoot(selection: $selection)) {
                content
            }
        case .navigationLink, .menu:
            NavigationLink {
                PickerOptions(title: title, selection: $selection, content: content)
            } label: {
                HStack {
                    Text(title)
                    Spacer(minLength: 8)
                    _VariadicView.Tree(PickedRoot(selection: selection)) {
                        content
                    }
                    .foregroundStyle(Chrome.secondary)
                }
            }
            .onAppear {
                if kind == .menu {
                    Notes.shared.add("the picker \"\(title)\" has no style: iOS would show a menu; here it's a link")
                }
            }
        }
    }
}

/// A segmented picker: its options side by side, the picked one raised.
private struct SegmentsRoot<SelectionValue: Hashable>: _VariadicView_MultiViewRoot {
    @Binding var selection: SelectionValue

    func body(children: _VariadicView.Children) -> some View {
        HStack(spacing: 0) {
            ForEach(children) { child in
                let tag = tagValue(of: child, as: SelectionValue.self)
                let picked = tag == selection
                OpenSwiftUI.Button {
                    if let tag {
                        selection = tag
                    }
                } label: {
                    child
                        .font(.system(size: 13, weight: picked ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background {
                            if picked {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white)
                                    .shadow(color: .black.opacity(0.12), radius: 4, y: 3)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Chrome.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// The picked option alone, for the picker's row.
private struct PickedRoot<SelectionValue: Hashable>: _VariadicView_MultiViewRoot {
    let selection: SelectionValue

    func body(children: _VariadicView.Children) -> some View {
        ForEach(children) { child in
            if tagValue(of: child, as: SelectionValue.self) == selection {
                child
            }
        }
    }
}

/// A picker's options as a page: a row each, a tick by the picked one. Picking goes back.
private struct PickerOptions<SelectionValue: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: SelectionValue
    let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            _VariadicView.Tree(OptionsRoot(selection: $selection, dismiss: dismiss)) {
                content
            }
        }
        .navigationTitle(title)
    }
}

private struct OptionsRoot<SelectionValue: Hashable>: _VariadicView_MultiViewRoot {
    @Binding var selection: SelectionValue
    let dismiss: DismissAction

    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        VStack(spacing: 0) {
            ForEach(children) { child in
                let tag = tagValue(of: child, as: SelectionValue.self)
                OpenSwiftUI.Button {
                    if let tag {
                        selection = tag
                    }
                    dismiss()
                } label: {
                    HStack {
                        child
                        Spacer(minLength: 8)
                        if tag == selection {
                            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                        }
                    }
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, minHeight: Chrome.rowHeight, alignment: .leading)
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if child.id != last {
                    Chrome.separator.frame(height: 1 / 3).padding(.leading, 16)
                }
            }
        }
        .background(Chrome.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
