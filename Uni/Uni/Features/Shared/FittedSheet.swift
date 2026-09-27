import SwiftUI

/// A bottom sheet as tall as its content and no taller than half the
/// screen: a grab bar and title across the top, then the content,
/// scrolling only when it outgrows the half. Swiping down closes it.
struct FittedSheet<Content: View>: View {
    @State private var contentHeight: CGFloat = 0

    private let title: String
    private let content: Content

    private let headerHeight: CGFloat = 44

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                content
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        contentHeight = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(UniColor.canvas)
        .presentationDetents([.height(detentHeight)])
        .presentationDragIndicator(.hidden)
        .presentationBackground(UniColor.canvas)
    }

    private var header: some View {
        VStack(spacing: UniSpace.s3) {
            UniGrabBar()
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(UniColor.ink1)
                .lineLimit(1)
                .padding(.horizontal, UniSpace.s5)
        }
        .frame(height: headerHeight)
        .padding(.top, UniSpace.s2)
    }

    private var detentHeight: CGFloat {
        let fitted = headerHeight + UniSpace.s2 + contentHeight
        return min(max(fitted, headerHeight * 2), UniSheetMetrics.maximumHeight)
    }
}

enum UniSheetMetrics {
    /// Sheets and panels stop growing at half the screen.
    static var maximumHeight: CGFloat {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen }
            .first
        return (screen?.bounds.height ?? 844) / 2
    }
}

/// The bar that says a sheet or panel can be swiped away.
struct UniGrabBar: View {
    var body: some View {
        Capsule()
            .fill(UniColor.hairlineStrong)
            .frame(width: 36, height: 5)
            .accessibilityHidden(true)
    }
}
