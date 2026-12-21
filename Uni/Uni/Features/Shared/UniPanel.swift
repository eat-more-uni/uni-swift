import SwiftUI

/// Which edge a panel comes from. Bottom panels hold actions on what's
/// selected; top panels hold heavier confirmations, like deleting a folder.
enum UniPanelEdge {
    case bottom
    case top
}

/// One choice in a confirming panel.
struct UniPanelChoice {
    enum Role {
        /// Filled in `tint`, shown first.
        case confirm(tint: Color)
        /// Destructive text in an outline, shown after Cancel.
        case destructive
    }

    let title: String
    let role: Role
    let action: () -> Void

    static func confirm(_ title: String, tint: Color = UniColor.selected, action: @escaping () -> Void) -> Self {
        Self(title: title, role: .confirm(tint: tint), action: action)
    }

    static func destructive(_ title: String, action: @escaping () -> Void) -> Self {
        Self(title: title, role: .destructive, action: action)
    }
}

extension View {
    /// A panel with any content: as tall as the content, at most half the
    /// screen, scrolling past that, closed by its grab bar or a tap outside.
    /// The content gets a `dismiss` action.
    func uniPanel<Panel: View>(
        isPresented: Binding<Bool>,
        edge: UniPanelEdge = .bottom,
        title: String? = nil,
        @ViewBuilder content: @escaping (_ dismiss: @escaping () -> Void) -> Panel
    ) -> some View {
        modifier(UniPanelPresenter(isPresented: isPresented, edge: edge, title: title, panel: content))
    }

    /// A bottom panel shown while `item` is set, built from it.
    func uniPanel<Item: Identifiable, Panel: View>(
        item: Binding<Item?>,
        title: @escaping (Item) -> String?,
        @ViewBuilder content: @escaping (Item, _ dismiss: @escaping () -> Void) -> Panel
    ) -> some View {
        sheet(item: item) { value in
            BottomPanel(title: title(value)) {
                content(value) { item.wrappedValue = nil }
            }
        }
    }

    /// A confirmation: a question, an optional supporting line, and the
    /// choice beside Cancel.
    func uniConfirm(
        isPresented: Binding<Bool>,
        edge: UniPanelEdge = .bottom,
        title: String,
        message: String? = nil,
        choice: UniPanelChoice
    ) -> some View {
        uniPanel(isPresented: isPresented, edge: edge, title: edge == .bottom ? title : nil) { dismiss in
            UniConfirmContent(
                title: edge == .top ? title : nil,
                message: message,
                choice: choice,
                dismiss: dismiss
            )
        }
    }
}

/// The body of a confirming panel. A top panel carries its own heading; a
/// bottom panel's title sits in its header.
private struct UniConfirmContent: View {
    let title: String?
    let message: String?
    let choice: UniPanelChoice
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            if let title {
                Text(title)
                    .uniText(UniFont.section)
                    .padding(.top, UniSpace.s2)
            }
            if let message {
                Text(message)
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)
            }
            HStack(spacing: UniSpace.s3) {
                switch choice.role {
                case .confirm(let tint):
                    UniWideButton(choice.title, tint: tint) { dismiss(); choice.action() }
                    cancel
                case .destructive:
                    cancel
                    UniWideButton(choice.title, tint: UniColor.destructive, style: .plain) {
                        dismiss()
                        choice.action()
                    }
                }
            }
            .padding(.top, UniSpace.s2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, UniSpace.s5)
        .padding(.bottom, UniSpace.s4)
    }

    private var cancel: some View {
        UniWideButton("Cancel", tint: UniColor.gray, style: .plain, action: dismiss)
    }
}

private struct UniPanelPresenter<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    let edge: UniPanelEdge
    let title: String?
    let panel: (_ dismiss: @escaping () -> Void) -> Panel

    @State private var isCovering = false

    func body(content: Content) -> some View {
        switch edge {
        case .bottom:
            content.sheet(isPresented: $isPresented) {
                BottomPanel(title: title) {
                    panel { isPresented = false }
                }
            }
        case .top:
            // Presented without the system cover animation, so the panel's
            // own drop from the top is the only motion.
            content
                .fullScreenCover(isPresented: $isCovering) {
                    TopPanel(panel: panel) { isPresented = false }
                        .presentationBackground(.clear)
                }
                .onChange(of: isPresented) { _, presented in
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { isCovering = presented }
                }
        }
    }
}

private struct BottomPanel<Content: View>: View {
    @State private var contentHeight: CGFloat = 0

    let title: String?
    @ViewBuilder let content: Content

    private let headerHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: UniSpace.s3) {
                UniGrabBar()
                if let title {
                    Text(title)
                        .uniText(UniFont.sheetTitle)
                        .lineLimit(1)
                        .padding(.horizontal, UniSpace.s5)
                }
            }
            .frame(height: headerHeight, alignment: .top)
            .padding(.top, UniSpace.s2)

            ScrollView {
                content
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        contentHeight = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            // Content that fits doesn't scroll at all.
            .scrollDisabled(fittedHeight <= UniPanelMetrics.maximumHeight)
        }
        .background(UniColor.canvas)
        .presentationDetents([.height(detentHeight)])
        .presentationDragIndicator(.hidden)
        .presentationBackground(UniColor.canvas)
    }

    private var fittedHeight: CGFloat {
        headerHeight + UniSpace.s2 + contentHeight
    }

    private var detentHeight: CGFloat {
        min(max(fittedHeight, headerHeight * 2), UniPanelMetrics.maximumHeight)
    }
}

private struct TopPanel<Panel: View>: View {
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
                    .frame(
                        maxHeight: UniPanelMetrics.maximumHeight + proxy.safeAreaInsets.top,
                        alignment: .top
                    )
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

enum UniPanelMetrics {
    /// A choice on a panel, like a row in `UniPanelActionList`.
    static let choiceFont = Font.system(size: 18, weight: .bold)

    /// Panels stop growing at half the screen.
    static var maximumHeight: CGFloat {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen }
            .first
        return (screen?.bounds.height ?? 844) / 2
    }
}

/// The bar that says a panel can be swiped away.
struct UniGrabBar: View {
    var body: some View {
        Capsule()
            .fill(UniColor.hairlineStrong)
            .frame(width: 36, height: 5)
            .accessibilityHidden(true)
    }
}

/// One action in a panel's list.
struct UniPanelAction: Identifiable {
    enum Role {
        case normal
        /// Destructive text; the action should confirm before it deletes.
        case destructive
    }

    let title: String
    let role: Role
    let action: () -> Void

    var id: String { title }

    init(_ title: String, role: Role = .normal, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }
}

/// A panel's actions stacked as plain rows on the panel itself, split by a
/// faint hairline: no buttons in boxes, no cards in cards.
struct UniPanelActionList: View {
    let actions: [UniPanelAction]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                if index > 0 {
                    Rectangle()
                        .fill(UniColor.hairline.opacity(0.6))
                        .frame(height: 0.5)
                }
                Button(action: action.action) {
                    Text(action.title)
                        .font(UniPanelMetrics.choiceFont)
                        .foregroundStyle(action.role == .destructive ? UniColor.destructive : UniColor.ink1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, UniSpace.s3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(UniPanelRowStyle())
                .accessibilityIdentifier("panel-action-\(action.id)")
            }
        }
        .padding(.horizontal, UniSpace.s5)
        .padding(.bottom, UniSpace.s2)
    }
}

/// A row dims while pressed instead of growing; it spans the panel.
private struct UniPanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .animation(UniMotion.standard, value: configuration.isPressed)
    }
}
