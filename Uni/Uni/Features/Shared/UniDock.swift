import SwiftUI

/// The navigation dock: a floating round bar of icon-only destinations, with
/// the create button beside it as its own floating circle.
struct UniDock: View {
    @Binding var selection: UniDockItem
    let onCreate: () -> Void

    var body: some View {
        HStack(spacing: UniSpace.s3) {
            HStack(spacing: UniSpace.s1) {
                ForEach(UniDockItem.allCases) { item in
                    dockButton(item)
                }
            }
            .padding(.horizontal, UniSpace.s2)
            .padding(.vertical, UniSpace.s1)
            .uniGlass(in: Capsule())
            .uniShadow(.floatMedium)

            createButton
        }
        .padding(.horizontal, UniSpace.s4)
    }

    private func dockButton(_ item: UniDockItem) -> some View {
        Button {
            withAnimation(UniMotion.standard) { selection = item }
        } label: {
            Image(systemName: item.systemImage)
                .font(.system(size: 21, weight: .regular))
                .foregroundStyle(
                    selection == item ? UniColor.terracottaBright : UniColor.ink3
                )
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.uniPressable)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selection == item ? [.isSelected] : [])
    }

    private var createButton: some View {
        Button(action: onCreate) {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(UniColor.terracotta)
                .frame(width: 54, height: 54)
                .contentShape(Circle())
        }
        .buttonStyle(.uniPressable)
        .uniGlass(in: Circle())
        .uniShadow(.floatMedium)
        .accessibilityLabel("New")
    }
}

enum UniDockItem: String, CaseIterable, Identifiable {
    case feed
    case kitchen
    case pantry
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .feed: "Feed"
        case .kitchen: "Kitchen"
        case .pantry: "Pantry"
        case .profile: "Profile"
        }
    }

    var systemImage: String {
        switch self {
        case .feed: "square.stack"
        case .kitchen: "fork.knife"
        case .pantry: "basket"
        case .profile: "person.crop.circle"
        }
    }
}

/// Press feedback: a gentle scale-down, never a hue change.
struct UniPressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? UniMotion.pressScale : 1)
            .animation(UniMotion.standard, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == UniPressableButtonStyle {
    static var uniPressable: UniPressableButtonStyle { UniPressableButtonStyle() }
}
