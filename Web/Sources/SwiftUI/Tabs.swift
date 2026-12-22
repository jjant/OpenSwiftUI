// TabView: OpenSwiftUI has none. Its pages one over another, the picked one showing,
// and iOS's bar under them: each tab's label, the picked one in the tint.
import SwiftUIWebHost
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI

private struct TabItemKey: _ViewTraitKey {
    static let defaultValue: AnyView? = nil
}

extension View {
    public func tabItem<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        _trait(TabItemKey.self, AnyView(label()))
    }
}

public struct TabView<SelectionValue: Hashable, Content: View>: View {
    @Binding var selection: SelectionValue
    let content: Content
    /// The tabs that have been shown: iOS makes a tab's page the first time it's picked.
    @State private var visited: Set<SelectionValue> = []

    public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        _selection = selection
        self.content = content()
    }

    public var body: some View {
        _VariadicView.Tree(TabsRoot(selection: $selection, visited: visited.union([selection]))) {
            content
        }
        .onChange(of: selection) { _, picked in
            visited.insert(picked)
        }
    }
}

private struct TabsRoot<SelectionValue: Hashable>: _VariadicView_UnaryViewRoot {
    @Binding var selection: SelectionValue
    let visited: Set<SelectionValue>

    func body(children: _VariadicView.Children) -> some View {
        ZStack(alignment: .bottom) {
            ForEach(children) { child in
                let tag = tagValue(of: child, as: SelectionValue.self)
                if let tag, visited.contains(tag) {
                    child
                        // The bar is over the page's bottom: the page keeps clear of it.
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            Color.clear.frame(height: Chrome.tabBarHeight)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(tag == selection ? 1 : 0)
                        .allowsHitTesting(tag == selection)
                }
            }
            HStack(spacing: 0) {
                ForEach(children) { child in
                    let tag = tagValue(of: child, as: SelectionValue.self)
                    OpenSwiftUI.Button {
                        if let tag {
                            selection = tag
                        }
                    } label: {
                        (child[TabItemKey.self] ?? AnyView(EmptyView()))
                            .environment(\.labelArrangement, .stacked)
                            .foregroundStyle(tag == selection ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(white: 0.6)))
                            .frame(maxWidth: .infinity, minHeight: Chrome.tabBarHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background {
                Chrome.bar.ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) {
                Chrome.separator.frame(height: 1 / 3)
            }
        }
    }
}
