import SwiftUI

/// The page and, when open, its panel. The edge between them sits on the fold the system reports, and can be
/// dragged to give either side more room. While the phone is partly folded it stays on the fold. Side by side when the open phone is wide, stacked when it is tall.
struct SplitPane<Page: View, Side: View>: View {
    let window: CGSize
    let showsSide: Bool
    @ViewBuilder let page: Page
    @ViewBuilder let side: Side

    @State private var dragged: CGFloat?
    private var look: Look { Look.shared }
    private let gap: CGFloat = 14

    var body: some View {
        GeometryReader { space in
            let area = space.frame(in: .global)
            let stacked = window.height > window.width
            let fold = fold(in: space, stacked: stacked)
            let gap = fold?.isActive == true ? max(fold?.length ?? 0, self.gap) : self.gap
            let edge = showsSide ? edge(in: area, stacked: stacked, fold: fold, gap: gap) : (stacked ? area.height : area.width)
            ZStack(alignment: .topLeading) {
                page.frame(width: stacked ? area.width : edge, height: stacked ? edge : area.height)
                if showsSide {
                    handle(stacked: stacked, area: area)
                        .opacity(fold?.isActive == true ? 0 : 1)
                        .allowsHitTesting(fold?.isActive != true)
                        .frame(width: stacked ? area.width : gap, height: stacked ? gap : area.height)
                        .offset(x: stacked ? 0 : edge, y: stacked ? edge : 0)
                    side
                        .frame(width: stacked ? area.width : area.width - edge - gap,
                               height: stacked ? area.height - edge - gap : area.height)
                        .offset(x: stacked ? 0 : edge + gap, y: stacked ? edge + gap : 0)
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.25), value: showsSide)
            .animation(dragged == nil ? .snappy(duration: 0.25) : nil, value: look.split)
        }
    }

    private struct Fold {
        let start: CGFloat
        let length: CGFloat
        let isActive: Bool
        var middle: CGFloat { start + length / 2 }
    }

    /// The fold across this layout, in its own coordinates. Reported flat or folded; active only when folded.
    private func fold(in space: GeometryProxy, stacked: Bool) -> Fold? {
        space.reservedRegions(kind: .division, options: .includeInactive)
            .first { stacked ? $0.frame.width > $0.frame.height : $0.frame.height > $0.frame.width }
            .map { region in
                Fold(start: stacked ? region.frame.minY : region.frame.minX,
                     length: stacked ? region.frame.height : region.frame.width, isActive: region.isActive)
            }
    }

    /// Where the page ends, inside the area. An even split is the fold itself; other shares are of the window.
    private func edge(in area: CGRect, stacked: Bool, fold: Fold?, gap: CGFloat) -> CGFloat {
        let whole = stacked ? window.height : window.width
        let start = stacked ? area.minY : area.minX
        let length = stacked ? area.height : area.width
        let wanted: CGFloat
        if let fold, fold.isActive {
            wanted = fold.middle - gap / 2
        } else if let fold, dragged == nil, look.split == 0.5 {
            wanted = fold.middle - gap / 2
        } else {
            wanted = (dragged ?? whole * look.split) - start - gap / 2
        }
        // Room for writing above the keyboard, and never a sliver on either side.
        let smallest: CGFloat = stacked ? 250 : 240
        return max(min(wanted, length - gap - smallest), min(120, length / 3))
    }

    private func handle(stacked: Bool, area: CGRect) -> some View {
        Capsule()
            .fill(Color.primary.opacity(dragged == nil ? 0.22 : 0.5))
            .frame(width: stacked ? 40 : 4, height: stacked ? 4 : 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -10))
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { dragged = stacked ? $0.location.y : $0.location.x }
                    .onEnded { value in
                        let whole = stacked ? window.height : window.width
                        let share = Double((stacked ? value.predictedEndLocation.y : value.predictedEndLocation.x) / max(whole, 1))
                        withAnimation(.snappy(duration: 0.25)) {
                            look.split = Look.splits.min { abs($0 - share) < abs($1 - share) } ?? 0.5
                            dragged = nil
                        }
                    }
            )
            .hoverEffect()
            .accessibilityElement()
            .accessibilityLabel("Panel size")
            .accessibilityValue("Page \(Int(look.split * 100)) percent")
            .accessibilityAdjustableAction { direction in
                let index = Look.splits.firstIndex(of: look.split) ?? 1
                let next = index + (direction == .increment ? 1 : -1)
                if Look.splits.indices.contains(next) { look.split = Look.splits[next] }
            }
            .accessibilityIdentifier("splitHandle")
    }
}

/// A sheet of paper inside the browser's frame: rounded at the top, running off the bottom edge.
struct Paper: ViewModifier {
    static let radius: CGFloat = 14
    var color = Color(uiColor: .systemBackground)

    func body(content: Content) -> some View {
        content.background {
            UnevenRoundedRectangle(topLeadingRadius: Paper.radius, topTrailingRadius: Paper.radius, style: .continuous)
                .fill(color)
                .ignoresSafeArea(edges: .bottom)
        }
    }
}
