import SwiftUI

extension View {
    /// A mostly horizontal swipe calls `onPage` with +1 for a swipe left
    /// (next) or -1 for a swipe right (previous). Swipes that start on a view
    /// marked `ownsHorizontalSwipe()` are left to that view.
    func pageSwipe(onPage: @escaping (Int) -> Void) -> some View {
        modifier(PageSwipe(onPage: onPage))
    }

    /// Marks a view with its own horizontal swipe, such as a row with swipe
    /// actions or a chart with selection, so `pageSwipe` doesn't also fire.
    /// The whole width at the view's height is excluded, as for a List row.
    func ownsHorizontalSwipe() -> some View {
        modifier(OwnsHorizontalSwipe())
    }
}

/// Where the views with their own swipe are, in global coordinates (List rows
/// don't see a named coordinate space set on the List). A plain class:
/// frames change while scrolling and nothing redraws for them.
final class SwipeExclusions {
    fileprivate var frames: [UUID: CGRect] = [:]

    /// Matches on height only: a row sliding aside to show its swipe actions
    /// moves its frame away from where the swipe started, but not up or down.
    /// The band is widened since a row's content is shorter than the row,
    /// which adds padding above and below.
    fileprivate func contains(_ point: CGPoint) -> Bool {
        frames.values.contains { $0.minY - 12...$0.maxY + 12 ~= point.y }
    }
}

extension EnvironmentValues {
    @Entry var swipeExclusions: SwipeExclusions? = nil
}

private struct PageSwipe: ViewModifier {
    let onPage: (Int) -> Void
    @State private var exclusions = SwipeExclusions()

    func body(content: Content) -> some View {
        content
            .environment(\.swipeExclusions, exclusions)
            .simultaneousGesture(
                DragGesture(minimumDistance: 20, coordinateSpace: .global)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > 60, abs(dx) > 2 * abs(dy),
                              !exclusions.contains(value.startLocation) else { return }
                        onPage(dx < 0 ? 1 : -1)
                    })
    }
}

private struct OwnsHorizontalSwipe: ViewModifier {
    @Environment(\.swipeExclusions) private var exclusions
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                exclusions?.frames[id] = frame
            }
            .onDisappear { exclusions?.frames[id] = nil }
    }
}
