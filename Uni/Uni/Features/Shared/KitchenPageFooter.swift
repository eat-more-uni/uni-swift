import SwiftUI

struct KitchenPageFooter: View {
    let state: KitchenQueryState?
    let loadMore: () -> Void
    let retry: () -> Void

    var body: some View {
        switch state?.phase {
        case .failed:
            VStack(spacing: UniSpace.s2) {
                Text("Couldn’t load recipes.").foregroundStyle(.secondary)
                Button("Retry", action: retry).accessibilityIdentifier("kitchen-page-retry")
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        case .loading, .idle, nil:
            ProgressView().frame(maxWidth: .infinity, minHeight: 44)
        case .ready:
            if state?.hasNext == true {
                Color.clear.frame(height: 1).onAppear(perform: loadMore)
            }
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
