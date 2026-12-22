// ScrollView and LazyVGrid: OpenSwiftUI has neither. The scroll view gives its content
// all the room it wants along its axis, shows what fits and moves it under a drag; the grid sets
// its items in columns of equal width.
import Foundation
import OpenCoreGraphicsShims
import OpenSwiftUI

/// What a scroll view's layout learns that its drag needs: how far there is to scroll.
private final class ScrollExtent {
    var most: CGFloat = 0
}

public struct ScrollView<Content: View>: View {
    let axes: Axis.Set
    let content: Content
    @State private var offset: CGFloat = 0
    @State private var dragStart: CGFloat?
    @State private var extent = ScrollExtent()
    /// Whether the drag under way is the sheet's (it sizes it) and not this view's.
    @State private var pulls = false
    @Environment(\.sheetPull) private var sheetPull

    public init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> Content) {
        self.axes = axes
        self.content = content()
    }

    private var isHorizontal: Bool { axes == .horizontal }

    public var body: some View {
        ScrollLayout(horizontal: isHorizontal, offset: offset, extent: extent) {
            content
        }
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { drag in
                    let moved = isHorizontal ? drag.translation.width : drag.translation.height
                    if dragStart == nil, !isHorizontal, let sheetPull {
                        pulls = sheetPull.takes(moved > 0, offset <= 0)
                    }
                    let start = dragStart ?? offset
                    dragStart = start
                    if !pulls {
                        offset = min(max(start - moved, 0), extent.most)
                    }
                }
                .onEnded { drag in
                    if pulls {
                        sheetPull?.ended(drag.translation.height)
                    }
                    pulls = false
                    dragStart = nil
                }
        )
    }
}

private struct ScrollLayout: Layout {
    let horizontal: Bool
    let offset: CGFloat
    let extent: ScrollExtent

    /// What the content is offered: all it wants along the axis, what there is across it.
    private func offer(_ proposal: ProposedViewSize) -> ProposedViewSize {
        horizontal
            ? ProposedViewSize(width: nil, height: proposal.height)
            : ProposedViewSize(width: proposal.width, height: nil)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let content = subviews.first?.sizeThatFits(offer(proposal)) ?? .zero
        // Along its axis it takes what it's offered; across it, what its content takes.
        if horizontal {
            return CGSize(width: proposal.width ?? content.width, height: content.height)
        }
        return CGSize(width: proposal.width ?? content.width, height: proposal.height ?? content.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let content = subviews.first else { return }
        let offer = offer(ProposedViewSize(bounds.size))
        let size = content.sizeThatFits(offer)
        if horizontal {
            extent.most = max(0, size.width - bounds.width)
            let shown = min(offset, extent.most)
            content.place(at: CGPoint(x: bounds.minX - shown, y: bounds.minY), anchor: .topLeading, proposal: offer)
        } else {
            extent.most = max(0, size.height - bounds.height)
            let shown = min(offset, extent.most)
            content.place(
                at: CGPoint(x: bounds.midX, y: bounds.minY - shown), anchor: .top,
                proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

// MARK: Grid

public struct GridItem {
    public enum Size {
        case fixed(CGFloat)
        case flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity)
        case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity)
    }

    let spacing: CGFloat?

    public init(_ size: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {
        if case .flexible = size {
        } else {
            Notes.shared.add("LazyVGrid: only flexible columns are stood in for; another kind is set as flexible")
        }
        self.spacing = spacing
    }
}

public struct LazyVGrid<Content: View>: View {
    let columns: [GridItem]
    let spacing: CGFloat?
    let content: Content

    public init(
        columns: [GridItem], alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.columns = columns
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        // The system's own spacing, where none is given.
        GridLayout(columns: max(columns.count, 1), across: columns.first?.spacing ?? 8, down: spacing ?? 8) {
            content
        }
    }
}

private struct GridLayout: Layout {
    let columns: Int
    let across: CGFloat
    let down: CGFloat

    private func column(in width: CGFloat) -> CGFloat {
        max(0, (width - across * CGFloat(columns - 1)) / CGFloat(columns))
    }

    private func rows(_ subviews: Subviews, column: CGFloat) -> [CGFloat] {
        var heights: [CGFloat] = []
        for (index, subview) in subviews.enumerated() {
            let height = subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            if index % columns == 0 {
                heights.append(height)
            } else {
                heights[heights.count - 1] = max(heights[heights.count - 1], height)
            }
        }
        return heights
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // With no width offered, each column is as wide as the widest item wants to be.
        let width =
            proposal.width
            ?? (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0) * CGFloat(columns)
            + across * CGFloat(columns - 1)
        let heights = rows(subviews, column: column(in: width))
        return CGSize(width: width, height: heights.reduce(0, +) + down * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = column(in: bounds.width)
        let heights = rows(subviews, column: column)
        var y = bounds.minY
        for (index, subview) in subviews.enumerated() {
            let row = index / columns
            let place = index % columns
            if place == 0, row > 0 {
                y += heights[row - 1] + down
            }
            let x = bounds.minX + CGFloat(place) * (column + across)
            subview.place(
                at: CGPoint(x: x + column / 2, y: y + heights[row] / 2), anchor: .center,
                proposal: ProposedViewSize(width: column, height: heights[row]))
        }
    }
}
