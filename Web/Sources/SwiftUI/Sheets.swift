// Sheets and confirmation dialogs: OpenSwiftUI has neither. What's presented goes up
// to the screen as a preference and is drawn there over everything: a sheet from the bottom at
// one of its detents, a dialog as iOS's sheet of actions.
import SwiftUIWebHost
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI

// MARK: Detents

public struct PresentationDetent: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case medium
        case large
        case height(Double)
        case fraction(Double)
    }

    let kind: Kind

    public static let medium = PresentationDetent(kind: .medium)
    public static let large = PresentationDetent(kind: .large)
    public static func height(_ height: CGFloat) -> PresentationDetent { PresentationDetent(kind: .height(Double(height))) }
    public static func fraction(_ fraction: CGFloat) -> PresentationDetent {
        PresentationDetent(kind: .fraction(Double(fraction)))
    }

    /// How tall the sheet's content is at it, where `most` is the tallest it can be.
    func height(most: CGFloat) -> CGFloat {
        switch kind {
        case .medium: most / 2
        case .large: most
        case let .height(height): min(CGFloat(height), most)
        case let .fraction(fraction): most * CGFloat(fraction)
        }
    }
}

public struct PresentationBackgroundInteraction: Equatable {
    enum Kind: Equatable {
        case automatic
        case enabled
        case disabled
        case upThrough(PresentationDetent)
    }

    let kind: Kind

    public static let automatic = PresentationBackgroundInteraction(kind: .automatic)
    public static let enabled = PresentationBackgroundInteraction(kind: .enabled)
    public static let disabled = PresentationBackgroundInteraction(kind: .disabled)
    public static func enabled(upThrough detent: PresentationDetent) -> PresentationBackgroundInteraction {
        PresentationBackgroundInteraction(kind: .upThrough(detent))
    }
}

/// The detent a sheet is at, where its content keeps it.
struct DetentChoice: Equatable {
    var value: PresentationDetent
    var set: (PresentationDetent) -> Void

    static func == (a: DetentChoice, b: DetentChoice) -> Bool { a.value == b.value }
}

private struct DetentsKey: PreferenceKey {
    static let defaultValue: [PresentationDetent] = []
    static func reduce(value: inout [PresentationDetent], nextValue: () -> [PresentationDetent]) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

private struct DetentChoiceKey: PreferenceKey {
    static let defaultValue: DetentChoice? = nil
    static func reduce(value: inout DetentChoice?, nextValue: () -> DetentChoice?) {
        value = nextValue() ?? value
    }
}

private struct InteractionKey: PreferenceKey {
    static let defaultValue = PresentationBackgroundInteraction.automatic
    static func reduce(value: inout PresentationBackgroundInteraction, nextValue: () -> PresentationBackgroundInteraction) {
        let next = nextValue()
        if next != .automatic { value = next }
    }
}

private struct IndicatorKey: PreferenceKey {
    static let defaultValue = Visibility.automatic
    static func reduce(value: inout Visibility, nextValue: () -> Visibility) {
        let next = nextValue()
        if next != .automatic { value = next }
    }
}

private struct LockedKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

// MARK: What's presented

struct Sheet: Equatable {
    var id: UUID
    var box: ViewBox
    var environment: EnvironmentValues
    var close: () -> Void

    static func == (a: Sheet, b: Sheet) -> Bool { a.id == b.id }
}

private struct SheetsKey: PreferenceKey {
    static let defaultValue: [Sheet] = []
    static func reduce(value: inout [Sheet], nextValue: () -> [Sheet]) {
        value += nextValue()
    }
}

struct Dialog: Equatable {
    var id: UUID
    var title: String
    var showsTitle: Bool
    var actions: ViewBox
    var message: ViewBox
    var environment: EnvironmentValues
    var close: () -> Void

    static func == (a: Dialog, b: Dialog) -> Bool { a.id == b.id }
}

private struct DialogsKey: PreferenceKey {
    static let defaultValue: [Dialog] = []
    static func reduce(value: inout [Dialog], nextValue: () -> [Dialog]) {
        value += nextValue()
    }
}

private struct SheetModifier<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    let sheet: () -> SheetContent
    @State private var id = UUID()
    @State private var box = ViewBox()
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        if isPresented {
            box.view = AnyView(sheet())
        }
        // A sheet has the environment of what presents it, as on iOS.
        let entry = Sheet(id: id, box: box, environment: environment, close: { isPresented = false })
        return content
            .transformPreference(SheetsKey.self) { sheets in
                if isPresented {
                    sheets.append(entry)
                }
            }
            .onChange(of: isPresented) { was, now in
                if was, !now {
                    onDismiss?()
                }
            }
    }
}

/// A sheet for an item. The binding is held here, as a property: that's what has these views
/// made again when the item changes (a binding only read in passing doesn't).
private struct ItemSheetModifier<Item: Identifiable, SheetContent: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let sheet: (Item) -> SheetContent

    func body(content: Content) -> some View {
        let shown = item
        let isPresented = Binding {
            shown != nil
        } set: { up in
            if !up {
                item = nil
            }
        }
        return content.modifier(
            SheetModifier(isPresented: isPresented, onDismiss: onDismiss) {
                shown.map(sheet)
            })
    }
}

/// The detent a sheet's content keeps: held as a property, for the same reason.
private struct DetentChoiceModifier: ViewModifier {
    let detents: Set<PresentationDetent>
    @Binding var selection: PresentationDetent

    func body(content: Content) -> some View {
        content
            .preference(key: DetentsKey.self, value: Array(detents))
            .preference(key: DetentChoiceKey.self, value: DetentChoice(value: selection, set: { selection = $0 }))
    }
}

private struct DialogModifier<Actions: View, Message: View>: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let showsTitle: Bool
    let actions: Actions
    let message: Message
    @State private var id = UUID()
    @State private var actionsBox = ViewBox()
    @State private var messageBox = ViewBox()
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        if isPresented {
            actionsBox.view = AnyView(actions)
            messageBox.view = AnyView(message)
        }
        let entry = Dialog(
            id: id, title: title, showsTitle: showsTitle, actions: actionsBox, message: messageBox,
            environment: environment, close: { isPresented = false })
        return content.transformPreference(DialogsKey.self) { dialogs in
            if isPresented {
                dialogs.append(entry)
            }
        }
    }
}

extension View {
    public func sheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        modifier(ItemSheetModifier(item: item, onDismiss: onDismiss, sheet: content))
    }

    public func sheet<Content: View>(
        isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(SheetModifier(isPresented: isPresented, onDismiss: onDismiss, sheet: content))
    }

    public func confirmationDialog<Actions: View, Message: View>(
        _ title: String, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        @ViewBuilder actions: () -> Actions, @ViewBuilder message: () -> Message
    ) -> some View {
        modifier(
            DialogModifier(
                title: title, isPresented: isPresented, showsTitle: titleVisibility == .visible, actions: actions(),
                message: message()))
    }

    public func presentationDetents(_ detents: Set<PresentationDetent>) -> some View {
        preference(key: DetentsKey.self, value: Array(detents))
    }

    public func presentationDetents(
        _ detents: Set<PresentationDetent>, selection: Binding<PresentationDetent>
    ) -> some View {
        modifier(DetentChoiceModifier(detents: detents, selection: selection))
    }

    public func presentationBackgroundInteraction(_ interaction: PresentationBackgroundInteraction) -> some View {
        preference(key: InteractionKey.self, value: interaction)
    }

    public func presentationDragIndicator(_ visibility: Visibility) -> some View {
        preference(key: IndicatorKey.self, value: visibility)
    }

    public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View {
        transformPreference(LockedKey.self) { $0 = $0 || isDisabled }
    }
}

// MARK: The screen's side

/// Draws what's under it and, over it, the sheets and dialogs it presents.
struct PresentationHost<Content: View>: View {
    let content: Content
    @State private var sheets: [Sheet] = []
    @State private var dialogs: [Dialog] = []

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ZStack {
            content
            ForEach(sheets, id: \.id) { sheet in
                SheetChrome(sheet: sheet)
            }
            ForEach(dialogs, id: \.id) { dialog in
                DialogChrome(dialog: dialog)
            }
        }
        .onPreferenceChange(SheetsKey.self) { sheets = $0 }
        .onPreferenceChange(DialogsKey.self) { dialogs = $0 }
    }
}

/// A rectangle with its top corners round and its bottom ones square.
private struct TopRounded: Shape {
    let radius: CGFloat
    /// How far below its place it goes on: a sheet's own reaches under the home indicator.
    var below: CGFloat = 0

    func path(in place: CGRect) -> Path {
        let rect = CGRect(x: place.minX, y: place.minY, width: place.width, height: place.height + below)
        let r = min(radius, rect.width / 2, rect.height)
        // How far a quarter circle's control points are from its ends.
        let k = r * 0.5523
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addCurve(
            to: CGPoint(x: rect.minX + r, y: rect.minY), control1: CGPoint(x: rect.minX, y: rect.minY + r - k),
            control2: CGPoint(x: rect.minX + r - k, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + r), control1: CGPoint(x: rect.maxX - r + k, y: rect.minY),
            control2: CGPoint(x: rect.maxX, y: rect.minY + r - k))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// How far below the top of the safe area a full-height sheet's top is.
private let sheetGap: CGFloat = 10
private let sheetCorner: CGFloat = 12

/// What a sheet lets its content do with a drag, as iOS does: one that pulls the content up
/// while the sheet could be taller makes it taller, one that pulls it down from its top makes it
/// shorter or sends it away. The content scrolls only when the sheet takes neither.
struct SheetPull {
    /// Takes a drag that ended `moved` points down (up, if negative) with the content at its
    /// top or not. Whether the sheet took it.
    var ended: (_ moved: CGFloat) -> Void
    /// Whether a drag that starts this way is the sheet's and not the content's.
    var takes: (_ down: Bool, _ atTop: Bool) -> Bool
}

private struct SheetPullKey: EnvironmentKey {
    static let defaultValue: SheetPull? = nil
}

extension EnvironmentValues {
    var sheetPull: SheetPull? {
        get { self[SheetPullKey.self] }
        set { self[SheetPullKey.self] = newValue }
    }
}

private struct SheetChrome: View {
    let sheet: Sheet
    @State private var detents: [PresentationDetent] = []
    @State private var choice: DetentChoice?
    /// The detent it's at, when its content doesn't keep it.
    @State private var own: PresentationDetent?
    @State private var interaction = PresentationBackgroundInteraction.automatic
    @State private var indicator = Visibility.automatic
    @State private var locked = false

    var body: some View {
        GeometryReader { screen in
            // The tallest a sheet's content can be: the safe area's height, less the gap above.
            let most = screen.size.height - sheetGap
            let sizes = (detents.isEmpty ? [.large] : detents).sorted { $0.height(most: most) < $1.height(most: most) }
            let chosen = sizes.first { $0 == (choice?.value ?? own) } ?? sizes[0]
            // With the keyboard up a sheet is at its tallest, as on iOS.
            let current = Keyboard.shared.focused == nil ? chosen : sizes[sizes.count - 1]
            let height = current.height(most: most)
            ZStack(alignment: .bottom) {
                if !passesTouches(at: current, most: most) {
                    Chrome.dim
                        .ignoresSafeArea()
                        .onTapGesture {
                            if !locked {
                                sheet.close()
                            }
                        }
                }
                Boxed(box: sheet.box)
                    .environment(\.dismiss, DismissAction(close: sheet.close))
                    .environment(
                        \.sheetPull,
                        SheetPull(
                            ended: { pulled($0, sizes: sizes, current: current) },
                            takes: { down, atTop in
                                down ? atTop : sizes.last != current
                            }))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(height: height)
                    // What its content draws under the home indicator shows: a background does.
                    .clipShape(TopRounded(radius: sheetCorner, below: screen.safeAreaInsets.bottom))
                    .background {
                        TopRounded(radius: sheetCorner)
                            .fill(Chrome.background)
                            .shadow(color: .black.opacity(0.12), radius: 10, y: -2)
                            .ignoresSafeArea(edges: .bottom)
                    }
                    .overlay(alignment: .top) {
                        grabber(sizes: sizes, current: current, most: most)
                    }
                    .onPreferenceChange(DetentsKey.self) { detents = $0 }
                    .onPreferenceChange(DetentChoiceKey.self) { choice = $0 }
                    .onPreferenceChange(InteractionKey.self) { interaction = $0 }
                    .onPreferenceChange(IndicatorKey.self) { indicator = $0 }
                    .onPreferenceChange(LockedKey.self) { locked = $0 }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .environment(\.self, sheet.environment)
    }

    /// Whether what's behind the sheet can be touched while it's at `detent`.
    private func passesTouches(at detent: PresentationDetent, most: CGFloat) -> Bool {
        switch interaction.kind {
        case .automatic, .disabled: false
        case .enabled: true
        case let .upThrough(limit): detent.height(most: most) <= limit.height(most: most) + 0.5
        }
    }

    /// The strip at the sheet's top that's dragged to size it or to send it away, with iOS's
    /// little bar on it when that shows.
    private func grabber(sizes: [PresentationDetent], current: PresentationDetent, most: CGFloat) -> some View {
        let shows = indicator == .visible || (indicator == .automatic && sizes.count > 1)
        return ZStack(alignment: .top) {
            Color.clear
            if shows {
                Capsule().fill(Chrome.faint).frame(width: 36, height: 5).padding(.top, 5)
            }
        }
        // Only its middle takes touches: a bar's buttons beside it are reached.
        .frame(width: 120, height: 20)
        .contentShape(Rectangle())
        .accessibilityLabel("Sheet grabber")
        .gesture(
            DragGesture(minimumDistance: 10).onEnded { drag in
                pulled(drag.translation.height, sizes: sizes, current: current)
            }
        )
    }

    /// A drag on the sheet ended `moved` points down: far enough up, it's a size taller; far
    /// enough down, a size shorter, or away if it's at its shortest and may go.
    private func pulled(_ moved: CGFloat, sizes: [PresentationDetent], current: PresentationDetent) {
        guard let place = sizes.firstIndex(of: current) else { return }
        if moved < -30, place + 1 < sizes.count {
            move(to: sizes[place + 1])
        } else if moved > 30 {
            if place > 0 {
                move(to: sizes[place - 1])
            } else if !locked {
                sheet.close()
            }
        }
    }

    private func move(to detent: PresentationDetent) {
        if let choice {
            choice.set(detent)
        } else {
            own = detent
        }
    }
}

// MARK: Dialog

private struct ButtonRoleKey: _ViewTraitKey {
    static let defaultValue: ButtonRole? = nil
}

extension View {
    /// Marks a view with a button's role, so a dialog can tell its cancel button from the rest.
    func marked(role: ButtonRole?) -> some View {
        _trait(ButtonRoleKey.self, role)
    }
}

private struct DialogChrome: View {
    let dialog: Dialog

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { dialog.close() }
            VStack(spacing: 8) {
                VStack(spacing: 0) {
                    VStack(spacing: 4) {
                        if dialog.showsTitle {
                            Text(dialog.title).font(.footnote.weight(.semibold))
                        }
                        Boxed(box: dialog.message).font(.footnote)
                    }
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Chrome.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    _VariadicView.Tree(DialogActionsRoot(cancel: false, close: dialog.close)) {
                        Boxed(box: dialog.actions)
                    }
                }
                .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                _VariadicView.Tree(DialogActionsRoot(cancel: true, close: dialog.close)) {
                    Boxed(box: dialog.actions)
                }
                .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .buttonStyle(DialogButtonStyle())
        }
        .environment(\.self, dialog.environment)
    }
}

/// A dialog's actions as rows: those that cancel, or the others.
private struct DialogActionsRoot: _VariadicView_MultiViewRoot {
    let cancel: Bool
    let close: () -> Void

    func body(children: _VariadicView.Children) -> some View {
        VStack(spacing: 0) {
            ForEach(children) { child in
                if (child[ButtonRoleKey.self] == .cancel) == cancel {
                    if !cancel {
                        Chrome.separator.frame(height: 1 / 3)
                    }
                    child
                        .fontWeight(cancel ? .semibold : .regular)
                        // Any of them sends the dialog away as well as doing what it does.
                        .simultaneousGesture(TapGesture().onEnded { close() })
                }
            }
        }
    }
}

private struct DialogButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3)
            .foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint))
            .frame(maxWidth: .infinity, minHeight: 57)
            .background(configuration.isPressed ? Chrome.fill : Color.clear)
            .contentShape(Rectangle())
    }
}
