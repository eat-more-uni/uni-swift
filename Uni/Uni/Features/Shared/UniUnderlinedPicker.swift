import SwiftUI
import UIKit

/// A flat page switcher. The selected heading gets a thick underline rather
/// than a surrounding track or filled tab.
struct UniUnderlinedPicker<Option: Hashable>: View {
    @State private var width: CGFloat = 0
    @State private var landingX: CGFloat?

    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var progress: Binding<CGFloat?>? = nil
    var count: (Option) -> Int? = { _ in nil }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                HStack(spacing: UniSpace.s1) {
                    Text(title(option))
                        .font(UniFont.title1.font)
                    if let count = count(option) {
                        Text("\(count)")
                            .font(UniFont.meta.font.monospacedDigit())
                            .foregroundStyle(UniColor.gray)
                    }
                }
                .foregroundStyle(option == selection ? UniColor.ink1 : UniColor.ink3)
                .padding(.bottom, UniSpace.s2)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .accessibilityElement()
                .accessibilityLabel(title(option))
                .accessibilityAddTraits(
                    option == selection ? [.isButton, .isSelected] : .isButton
                )
                .accessibilityAction { select(option) }
            }
        }
        .overlay(alignment: .bottomLeading) {
            Rectangle()
                .fill(UniColor.ink1)
                .frame(width: underlineWidth, height: 4)
                .offset(x: underlineX)
                .allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            guard $0.isFinite, $0 > 0, abs(width - $0) > 0.5 else { return }
            width = $0
        }
        .contentShape(Rectangle())
        .gesture(scrubGesture)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var itemWidth: CGFloat {
        options.isEmpty ? 0 : width / CGFloat(options.count)
    }

    private var displayedProgress: CGFloat {
        if let progress = progress?.wrappedValue { return progress }
        return CGFloat(options.firstIndex(of: selection) ?? 0)
    }

    private var underlineWidth: CGFloat {
        guard !options.isEmpty else { return 0 }
        let lower = min(options.count - 1, max(0, Int(floor(displayedProgress))))
        let upper = min(options.count - 1, lower + 1)
        let fraction = displayedProgress - CGFloat(lower)
        let lowerWidth = textWidth(of: options[lower])
        let upperWidth = textWidth(of: options[upper])
        return lowerWidth + (upperWidth - lowerWidth) * fraction
    }

    private var underlineX: CGFloat {
        itemWidth * displayedProgress + itemWidth / 2 - underlineWidth / 2
    }

    private func textWidth(of option: Option) -> CGFloat {
        (title(option) as NSString).size(withAttributes: [
            .font: UIFont.systemFont(ofSize: UniFont.title1.size, weight: .semibold)
        ]).width.rounded(.up)
    }

    private var scrubGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard itemWidth > 0, !options.isEmpty else { return }
                landingX = value.location.x
                guard abs(value.translation.width) > UniSpace.s1 else { return }
                let maximum = CGFloat(options.count - 1)
                let scrubProgress = min(maximum, max(0, value.location.x / itemWidth - 0.5))
                progress?.wrappedValue = scrubProgress
            }
            .onEnded { _ in
                guard !options.isEmpty, let landingX else { return }
                let index = min(options.count - 1, max(0, Int(landingX / itemWidth)))
                progress?.wrappedValue = nil
                self.landingX = nil
                select(options[index])
            }
    }

    private func select(_ option: Option) {
        guard option != selection else { return }
        withAnimation(UniMotion.glide) { selection = option }
    }
}
