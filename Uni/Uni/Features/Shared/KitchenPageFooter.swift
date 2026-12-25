import SwiftUI

struct KitchenPageFooter: View {
    let state: KitchenQueryState?
    let loadMore: () -> Void
    let retry: () -> Void

    enum Mode: Equatable {
        case hidden
        case loading
        case failed
        case loadMore
    }

    static func mode(for state: KitchenQueryState?) -> Mode {
        guard let state else { return .hidden }
        switch state.phase {
        case .failed: return .failed
        case .loading, .idle: return .loading
        case .ready: return state.hasNext ? .loadMore : .hidden
        }
    }

    var body: some View {
        switch Self.mode(for: state) {
        case .failed:
            VStack(spacing: UniSpace.s2) {
                Text("Couldn’t load recipes.").uniText(UniFont.meta)
                UniTextButton("Retry", action: retry).accessibilityIdentifier("kitchen-page-retry")
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        case .loading:
            ProgressView().tint(UniColor.ink3).frame(maxWidth: .infinity, minHeight: 44)
        case .loadMore:
            Color.clear.frame(height: 1).onAppear(perform: loadMore)
        case .hidden:
            EmptyView()
        }
    }
}

extension KitchenQueryState {
    var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    var isSettledEmpty: Bool {
        if case .ready = phase { return ids.isEmpty && !hasNext }
        return false
    }
}
