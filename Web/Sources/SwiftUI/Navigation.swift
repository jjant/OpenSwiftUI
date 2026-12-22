// NavigationStack and what goes with it: OpenSwiftUI has none of it. A stack here is its
// pages one over another, each under a bar with its title and its toolbar's items; a page pushed
// is a link's destination, or a `navigationDestination`'s while its flag is up. What a page says of
// itself (title, items, destinations) goes up to the stack as preferences.
import Foundation
import OpenCoreGraphicsShims
import OpenObservation
import OpenSwiftUI

/// A view on its way to where it's drawn: a sheet's content to the screen, a page to its stack,
/// a toolbar's item to its bar. Whoever writes it puts the latest in each time its own body runs;
/// whoever draws it reads `view`, and is told when it changes.
@Observable final class ViewBox {
    var view = AnyView(EmptyView())
}

// MARK: Dismissing

public struct DismissAction {
    let close: () -> Void
    public func callAsFunction() { close() }
}

private struct DismissKey: EnvironmentKey {
    static let defaultValue = DismissAction {
        Notes.shared.add("dismiss() was called where there's nothing to dismiss")
    }
}

extension EnvironmentValues {
    public var dismiss: DismissAction {
        get { self[DismissKey.self] }
        set { self[DismissKey.self] = newValue }
    }
}

// MARK: What a page says of itself

private struct TitleKey: PreferenceKey {
    static let defaultValue: String? = nil
    static func reduce(value: inout String?, nextValue: () -> String?) {
        value = nextValue() ?? value
    }
}

private struct BackHiddenKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct BarItem: Equatable {
    var id: UUID
    var trailing: Bool
    var prominent: Bool
    var box: ViewBox

    static func == (a: BarItem, b: BarItem) -> Bool { a.id == b.id && a.trailing == b.trailing }
}

private struct BarItemsKey: PreferenceKey {
    static let defaultValue: [BarItem] = []
    static func reduce(value: inout [BarItem], nextValue: () -> [BarItem]) {
        value += nextValue()
    }
}

struct Pushed: Equatable {
    var id: UUID
    var box: ViewBox
    var pop: () -> Void

    static func == (a: Pushed, b: Pushed) -> Bool { a.id == b.id }
}

private struct PushedKey: PreferenceKey {
    static let defaultValue: [Pushed] = []
    static func reduce(value: inout [Pushed], nextValue: () -> [Pushed]) {
        value += nextValue()
    }
}

// MARK: The stack

public struct NavigationStack<Root: View>: View {
    let root: Root
    @State private var pushed: [Pushed] = []

    public init(@ViewBuilder root: () -> Root) {
        self.root = root()
    }

    public var body: some View {
        ZStack {
            NavigationPage(back: nil, isTop: pushed.isEmpty) { root }
            ForEach(Array(pushed.enumerated()), id: \.element.id) { depth, page in
                NavigationPage(back: page.pop, isTop: depth == pushed.count - 1) { Boxed(box: page.box) }
            }
        }
        .onPreferenceChange(PushedKey.self) { pages in
            // A page that comes or goes takes the keyboard down, as on iOS.
            if pages.count != pushed.count {
                Keyboard.shared.dismiss()
            }
            pushed = pages
        }
    }
}

private struct NavigationPage<Content: View>: View {
    /// What going back does. None for the stack's first page.
    let back: (() -> Void)?
    let isTop: Bool
    @ViewBuilder let content: () -> Content
    @State private var title: String?
    @State private var items: [BarItem] = []
    @State private var backHidden = false
    @Environment(\.sheetPull) private var sheetPull

    var body: some View {
        VStack(spacing: 0) {
            bar
            Group {
                if let back {
                    content().environment(\.dismiss, DismissAction(close: back))
                } else {
                    content()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Chrome.background)
        .onPreferenceChange(TitleKey.self) { title = $0 }
        .onPreferenceChange(BarItemsKey.self) { items = $0 }
        .onPreferenceChange(BackHiddenKey.self) { backHidden = $0 }
        // A page under another isn't seen or touched, but it's still there, as on iOS.
        .opacity(isTop ? 1 : 0)
        .allowsHitTesting(isTop)
    }

    private var bar: some View {
        ZStack {
            Text(title ?? "")
                .font(.headline)
                .lineLimit(1)
                .foregroundStyle(Color.black)
                .padding(.horizontal, 70)
            HStack(spacing: 16) {
                if let back, !backHidden {
                    Button(action: back) {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.backward").fontWeight(.semibold)
                            Text("Back")
                        }
                    }
                }
                ForEach(items.filter { !$0.trailing }, id: \.id) { Boxed(box: $0.box) }
                Spacer(minLength: 0)
                ForEach(items.filter(\.trailing), id: \.id) { item in
                    Boxed(box: item.box).fontWeight(item.prominent ? .semibold : .regular)
                }
            }
            .font(.body)
        }
        .padding(.horizontal, 16)
        // In a sheet the bar is taller, as iOS's is under the sheet's round corners.
        .frame(height: sheetPull == nil ? Chrome.barHeight : Chrome.sheetBarHeight)
    }
}

// MARK: Links and destinations

public struct NavigationLink<Label: View, Destination: View>: View {
    let destination: Destination
    let label: Label
    @State private var isActive = false
    @State private var id = UUID()
    @State private var box = ViewBox()

    public init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
        self.destination = destination()
        self.label = label()
    }

    public var body: some View {
        if isActive {
            box.view = AnyView(destination)
        }
        let page = Pushed(id: id, box: box, pop: { isActive = false })
        return Button {
            isActive = true
        } label: {
            HStack(spacing: 8) {
                label.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Chrome.faint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .transformPreference(PushedKey.self) { pages in
            if isActive {
                pages.append(page)
            }
        }
    }
}

/// What's in a box, drawn: again whenever something new is put in.
struct Boxed: View {
    let box: ViewBox
    var body: some View { box.view }
}

private struct DestinationModifier<Destination: View>: ViewModifier {
    @Binding var isPresented: Bool
    let destination: Destination
    @State private var id = UUID()
    @State private var box = ViewBox()

    func body(content: Content) -> some View {
        if isPresented {
            box.view = AnyView(destination)
        }
        let page = Pushed(id: id, box: box, pop: { isPresented = false })
        return content.transformPreference(PushedKey.self) { pages in
            if isPresented {
                pages.append(page)
            }
        }
    }
}

public enum NavigationBarItem {
    public enum TitleDisplayMode {
        case automatic, inline, large
    }
}

/// Where a toolbar's item goes. The system's has more places; these are the ones stood in for.
public enum ToolbarItemPlacement {
    case automatic, cancellationAction, confirmationAction, topBarLeading, topBarTrailing, primaryAction
}

public struct ToolbarItem<Content: View>: View {
    let placement: ToolbarItemPlacement
    let content: Content
    @State private var id = UUID()
    @State private var box = ViewBox()

    public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }

    public var body: some View {
        box.view = AnyView(content)
        let leading = placement == .cancellationAction || placement == .topBarLeading
        // It isn't drawn where it's written: it goes up to the page's bar.
        return Color.clear.frame(width: 0, height: 0)
            .preference(
                key: BarItemsKey.self,
                value: [BarItem(id: id, trailing: !leading, prominent: placement == .confirmationAction, box: box)])
    }
}

extension View {
    public func navigationTitle(_ title: String) -> some View {
        preference(key: TitleKey.self, value: title)
    }

    public func navigationBarTitleDisplayMode(_ mode: NavigationBarItem.TitleDisplayMode) -> some View {
        if mode != .inline {
            Notes.shared.add("a navigation title that isn't inline is drawn inline")
        }
        return self
    }

    public func navigationBarBackButtonHidden(_ hidden: Bool = true) -> some View {
        preference(key: BackHiddenKey.self, value: hidden)
    }

    public func navigationDestination<Destination: View>(
        isPresented: Binding<Bool>, @ViewBuilder destination: () -> Destination
    ) -> some View {
        modifier(DestinationModifier(isPresented: isPresented, destination: destination()))
    }

    // More particular than OpenSwiftUI's `toolbar(content:)` over any view (which draws nothing
    // here), so a toolbar of this module's items comes to these.
    public func toolbar<A: View>(@ViewBuilder content: () -> ToolbarItem<A>) -> some View {
        background(content())
    }

    public func toolbar<A: View, B: View>(
        @ViewBuilder content: () -> TupleView<(ToolbarItem<A>, ToolbarItem<B>)>
    ) -> some View {
        background(content())
    }
}
