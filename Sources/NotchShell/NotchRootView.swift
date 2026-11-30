import SwiftUI
import TopNotyCore

struct NotchRootView: View {
    let model: NotchScreenModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let kind = model.shapeKind
        let size = model.geometry.size(for: kind)
        let shape = NotchShape(
            earRadius: NotchMetrics.earRadius,
            bottomRadius: model.geometry.bottomRadius(for: kind)
        )

        ZStack(alignment: .top) {
            if model.state.isExpanded {
                NotchExpandedView(model: model)
                    .transition(expandedTransition)
            } else {
                NotchCollapsedView(model: model)
                    .transition(collapsedTransition)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .overlay(alignment: .bottom) { ring(kind) }
        .padding(.horizontal, NotchMetrics.earRadius)
        .background(shape.fill(NotchColor.background))
        .clipShape(shape)
        .animation(sizeAnimation, value: kind)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func ring(_ kind: NotchShapeKind) -> some View {
        if kind == .live, model.liveActivity?.showsRing == true {
            Rectangle()
                .fill(model.accent)
                .frame(height: NotchMetrics.ringHeight)
        }
    }

    private var sizeAnimation: Animation? {
        reduceMotion
            ? nil
            : .spring(
                response: NotchTiming.resizeResponse,
                dampingFraction: NotchTiming.resizeDampingFraction
            )
    }

    private var expandedTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(
                .easeOut(duration: NotchTiming.expandedContentFade)
                    .delay(NotchTiming.expandedContentDelay)
            ),
            removal: .identity
        )
    }

    private var collapsedTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: NotchTiming.collapsedContentFade)),
            removal: .identity
        )
    }
}

struct NotchCollapsedView: View {
    let model: NotchScreenModel

    var body: some View {
        Button {
            model.send(.clicked)
        } label: {
            wings
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("노치 펼치기")
    }

    @ViewBuilder
    private var wings: some View {
        if let activity = model.liveActivity {
            HStack(spacing: 0) {
                activity.leading
                    .frame(
                        width: NotchMetrics.liveLeadingSize.width,
                        height: NotchMetrics.liveLeadingSize.height
                    )
                Spacer(minLength: 0)
                activity.trailing
                    .frame(maxHeight: NotchMetrics.liveTrailingMaxHeight)
            }
            .padding(.horizontal, NotchMetrics.collapsedWingInset)
            .id(activity.id)
        } else {
            Color.clear
        }
    }
}

extension NotchMetrics {
    static let collapsedWingInset: CGFloat = 12
    static let topBarInset: CGFloat = 12
    static let controlSpacing: CGFloat = 4
}

struct NotchExpandedView: View {
    let model: NotchScreenModel

    var body: some View {
        let expanded = model.geometry.expandedSize
        VStack(spacing: 0) {
            NotchTopBar(model: model)
                .frame(height: model.geometry.barHeight)
            panel
                .frame(
                    width: NotchMetrics.panelSize.width,
                    height: NotchMetrics.panelSize.height
                )
                .padding(.top, NotchMetrics.panelInsetTop)
                .padding(.horizontal, NotchMetrics.panelInsetHorizontal)
                .padding(.bottom, NotchMetrics.panelInsetBottom)
        }
        .frame(width: expanded.width, height: expanded.height, alignment: .top)
    }

    @ViewBuilder
    private var panel: some View {
        if let tab = model.state.selectedTab {
            model.panel(for: tab)
                .id(tab)
        }
    }
}
