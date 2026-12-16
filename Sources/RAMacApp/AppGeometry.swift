import AppKit
import SwiftUI

enum AppGeometry {
    static let windowCornerRadius: CGFloat = 20
    static let panelCornerRadius: CGFloat = 12
    static let controlCornerRadius: CGFloat = 6

    static let windowEdgeControlInset = windowCornerRadius - controlCornerRadius
    static let panelEdgeControlInset = panelCornerRadius - controlCornerRadius
    static let compactInset: CGFloat = 8
    static let windowContentInset: CGFloat = 20

    static func detailInset(for size: CGSize?) -> CGFloat {
        (size?.width ?? 0) >= 1040 ? 28 : windowEdgeControlInset
    }

    static func sheetSize(preferred: CGSize, parent: CGSize?) -> CGSize {
        guard let parent, parent.width > 0, parent.height > 0 else { return preferred }
        // Leave room for the sheet title bar and a visible edge of the parent.
        return CGSize(
            width: min(preferred.width, max(0, parent.width - 32)),
            height: min(preferred.height, max(0, parent.height - 48))
        )
    }

    static let smallThumbnailRadius: CGFloat = 8
    static let largeThumbnailRadius: CGFloat = 12

    static func innerRadius(outerRadius: CGFloat, inset: CGFloat) -> CGFloat {
        max(0, outerRadius - inset)
    }

    static func thumbnailRadius(for size: CGFloat) -> CGFloat {
        max(controlCornerRadius, size * 0.15)
    }
}

private struct AppWindowSizeKey: EnvironmentKey {
    static let defaultValue: CGSize? = nil
}

extension EnvironmentValues {
    var appWindowSize: CGSize? {
        get { self[AppWindowSizeKey.self] }
        set { self[AppWindowSizeKey.self] = newValue }
    }
}

// Measure the actual window content, including changes from resizing or moving
// between displays. Background measurement preserves the root's minimum size.
private struct WindowMetrics: ViewModifier {
    @State private var size: CGSize?

    func body(content: Content) -> some View {
        content
            .environment(\.appWindowSize, size)
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { size = geometry.size }
                        .onChange(of: geometry.size) { size = $0 }
                }
            }
    }
}

private struct AdaptiveSheet: ViewModifier {
    @Environment(\.appWindowSize) private var parentSize
    let preferred: CGSize

    func body(content: Content) -> some View {
        let size = AppGeometry.sheetSize(preferred: preferred, parent: parentSize)
        content
            .frame(width: size.width, height: size.height)
            .environment(\.appWindowSize, size)
    }
}

struct WindowToolbarLabelStyle: LabelStyle {
    @Environment(\.appWindowSize) private var windowSize

    func makeBody(configuration: Configuration) -> some View {
        if let windowSize, windowSize.width < 1040 {
            Label(configuration).labelStyle(.iconOnly)
        } else {
            Label(configuration).labelStyle(.titleAndIcon)
        }
    }
}

private struct AppRoundedPanelModifier: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            }
    }
}

extension View {
    func trackWindowSize() -> some View {
        modifier(WindowMetrics())
    }

    func adaptiveSheet(width: CGFloat, height: CGFloat) -> some View {
        modifier(AdaptiveSheet(preferred: CGSize(width: width, height: height)))
    }

    func appRoundedPanel(radius: CGFloat = AppGeometry.panelCornerRadius) -> some View {
        modifier(AppRoundedPanelModifier(radius: radius))
    }
}

// Use the proposed panel width because a user can widen the
// sidebar without resizing the window. AnyLayout keeps the child views alive.
struct AdaptivePanelRow<Content: View>: View {
    var horizontalThreshold: CGFloat
    var spacing: CGFloat = 8
    var alignment: VerticalAlignment = .center
    @ViewBuilder let content: (Bool) -> Content
    @State private var compact = false

    var body: some View {
        let layout = compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content(compact) }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { compact = geometry.size.width < horizontalThreshold }
                        .onChange(of: geometry.size.width < horizontalThreshold) { compact = $0 }
                }
            }
    }
}
