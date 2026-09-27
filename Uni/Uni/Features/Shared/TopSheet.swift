import SwiftUI

extension View {
    /// A panel that drops down from the top over everything, as tall as its
    /// content and no taller than half the screen,
    /// dock included, for confirmations that should feel heavier than a
    /// bottom sheet. The panel gets a `dismiss` action that slides it away.
    func topSheet<Panel: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder panel: @escaping (_ dismiss: @escaping () -> Void) -> Panel
    ) -> some View {
        modifier(TopSheetPresenter(isPresented: isPresented, panel: panel))
    }
}

/// Presents the panel's host without the system cover animation, so the
/// panel's own slide from the top is the only motion.
private struct TopSheetPresenter<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    let panel: (_ dismiss: @escaping () -> Void) -> Panel

    @State private var isCovering = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isCovering) {
                TopSheetHost(panel: panel) { isPresented = false }
                    .presentationBackground(.clear)
            }
            .onChange(of: isPresented) { _, presented in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { isCovering = presented }
            }
    }
}

private struct TopSheetHost<Panel: View>: View {
    let panel: (_ dismiss: @escaping () -> Void) -> Panel
    let onDismissed: () -> Void

    @State private var isShown = false
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color.black
                    .opacity(isShown ? 0.4 : 0)
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }

                if isShown {
                    VStack(spacing: 0) {
                        panel(dismiss)
                            .frame(maxWidth: .infinity)
                        UniGrabBar()
                            .padding(.vertical, UniSpace.s3)
                    }
                    .padding(.top, proxy.safeAreaInsets.top)
                    // As tall as the panel needs, up to half the screen.
                    .frame(maxHeight: UniSheetMetrics.maximumHeight + proxy.safeAreaInsets.top, alignment: .top)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(
                        UniColor.canvas,
                        in: UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28)
                    )
                    .offset(y: min(0, dragOffset))
                    .gesture(swipeUpToDismiss)
                    .transition(.move(edge: .top))
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .onAppear {
            withAnimation(UniMotion.drop) { isShown = true }
        }
    }

    private var swipeUpToDismiss: some Gesture {
        DragGesture()
            .onChanged { dragOffset = $0.translation.height }
            .onEnded { value in
                if value.translation.height < -60 {
                    dismiss()
                } else {
                    withAnimation(UniMotion.drop) { dragOffset = 0 }
                }
            }
    }

    private func dismiss() {
        withAnimation(UniMotion.lift) { isShown = false }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            onDismissed()
        }
    }
}
