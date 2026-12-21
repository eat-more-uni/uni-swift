import SwiftUI
import UIKit

/// The + panel's second page: where a new recipe comes from, with a link
/// field at the bottom for the quickest way in. Sharing from an app or the
/// web opens a carousel of how to share to Uni instead of the sources.
struct NewRecipePage: View {
    @Environment(\.openURL) private var openURL
    @State private var link = ""
    @State private var guide: ShareGuide?
    @FocusState private var linkIsFocused: Bool

    let startFromScratch: () -> Void
    let importLink: (String) -> Void

    var body: some View {
        VStack(spacing: UniSpace.s3) {
            ZStack {
                if let guide {
                    ShareGuideCarousel(guide: guide, open: open) { self.guide = nil }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    sources
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .frame(height: 112)

            linkField
        }
        .padding(.horizontal, UniSpace.s5)
        .padding(.bottom, UniSpace.s4)
        .animation(UniMotion.glide, value: guide)
    }

    private var sources: some View {
        HStack(alignment: .top, spacing: UniSpace.s4) {
            SourceTile("App", socialApps: true) { guide = .app }
            SourceTile("Web", systemImage: "globe") { guide = .web }
            SourceTile("Scratch", systemImage: "square.and.pencil", action: startFromScratch)
            SourceTile("Text", systemImage: "text.alignleft", isSoon: true) {}
        }
        .padding(.horizontal, UniSpace.s2)
    }

    private var trimmedLink: String {
        link.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var linkField: some View {
        HStack(spacing: UniSpace.s2) {
            TextField(
                "Link",
                text: $link,
                prompt: Text("\(Image(systemName: "link"))  Link")
                    .fontWeight(.bold)
                    .foregroundStyle(UniColor.ink3)
            )
            .font(UniFont.body.font)
            .foregroundStyle(UniColor.ink1)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.go)
            .focused($linkIsFocused)
            .onSubmit(submitLink)
            .accessibilityIdentifier("import-url")

            if trimmedLink.isEmpty {
                Button {
                    link = UIPasteboard.general.string ?? ""
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 18))
                        .foregroundStyle(UniColor.ink2)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Paste link")
                .accessibilityIdentifier("import-paste")
            } else {
                Button(action: submitLink) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(UniColor.selected)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Import recipe")
                .accessibilityIdentifier("import-start")
            }
        }
        .padding(.leading, UniSpace.s3)
        .padding(.trailing, UniSpace.s2)
        .frame(minHeight: 52)
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.md)
                .strokeBorder(
                    linkIsFocused ? UniColor.selected : UniColor.hairlineStrong,
                    lineWidth: linkIsFocused ? 2 : 1
                )
        }
    }

    private func submitLink() {
        guard !trimmedLink.isEmpty else { return }
        importLink(trimmedLink)
    }

    /// Opens an app by its scheme, or its website when it isn't installed.
    private func open(_ app: URL, fallback: URL) {
        openURL(app) { accepted in
            if !accepted { openURL(fallback) }
        }
    }
}

private struct SourceTile: View {
    let title: String
    let systemImage: String?
    var socialApps = false
    var isSoon = false
    let action: () -> Void

    init(
        _ title: String,
        systemImage: String? = nil,
        socialApps: Bool = false,
        isSoon: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.socialApps = socialApps
        self.isSoon = isSoon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: UniSpace.s2) {
                RoundedRectangle(cornerRadius: UniRadius.lg, style: .continuous)
                    .fill(UniColor.surfaceWarm2)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if socialApps {
                            SocialPlatformIcons()
                        } else if let systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(isSoon ? UniColor.gray : UniColor.ink1)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSoon {
                            Text("Soon")
                                .font(UniFont.badge.font)
                                .foregroundStyle(UniColor.ink2)
                                .fixedSize()
                                .padding(.horizontal, 6)
                                .frame(minHeight: 18)
                                .background(UniColor.hairlineStrong, in: Capsule())
                                .offset(x: 6, y: -6)
                        }
                    }

                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(isSoon ? UniColor.gray : UniColor.ink1)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSoon)
        .accessibilityLabel(isSoon ? "Import from \(title), coming soon" : "Import from \(title)")
    }
}

private struct SocialPlatformIcons: View {
    private let platforms = ["InstagramLogo", "TikTokLogo", "YouTubeLogo"]

    var body: some View {
        HStack(spacing: -5) {
            ForEach(platforms, id: \.self) { platform in
                Image(platform)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 25, height: 25)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(UniColor.surfaceWarm2, lineWidth: 1.5))
                    .accessibilityHidden(true)
            }
        }
    }
}

enum ShareGuide: Hashable {
    case app
    case web

    fileprivate var steps: [ShareStep] {
        switch self {
        case .app:
            [
                ShareStep(caption: "Find a recipe post", screen: .post(highlightsShare: false)),
                ShareStep(caption: "Tap Share", screen: .post(highlightsShare: true)),
                ShareStep(caption: "Choose Uni", screen: .shareSheet),
            ]
        case .web:
            [
                ShareStep(caption: "Open a recipe page", screen: .page(highlightsShare: false)),
                ShareStep(caption: "Tap Share", screen: .page(highlightsShare: true)),
                ShareStep(caption: "Choose Uni", screen: .shareSheet),
            ]
        }
    }
}

private struct ShareStep: Hashable {
    enum Screen: Hashable {
        case post(highlightsShare: Bool)
        case page(highlightsShare: Bool)
        case shareSheet
    }

    let caption: String
    let screen: Screen
}

/// Drawn steps for sharing a recipe to Uni, ending with a way to go and
/// find one.
private struct ShareGuideCarousel: View {
    let guide: ShareGuide
    let open: (_ app: URL, _ fallback: URL) -> Void
    let close: () -> Void

    private let cardWidth: CGFloat = 112

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: UniSpace.s3) {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(UniColor.ink1)
                        .frame(width: 36, height: 36)
                        .background(UniColor.surfaceWarm2, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")

                ForEach(Array(guide.steps.enumerated()), id: \.element) { index, step in
                    card(caption: "\(index + 1). \(step.caption)") {
                        ShareStepScreen(screen: step.screen)
                    }
                }

                card(caption: "Then share to Uni") { launchers }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func card<Screen: View>(caption: String, @ViewBuilder screen: () -> Screen) -> some View {
        VStack(spacing: UniSpace.s2) {
            screen()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    UniColor.surfaceWarm2,
                    in: RoundedRectangle(cornerRadius: UniRadius.md, style: .continuous)
                )
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md, style: .continuous))

            Text(caption)
                .uniText(UniFont.meta)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: cardWidth)
    }

    @ViewBuilder
    private var launchers: some View {
        VStack(spacing: UniSpace.s2) {
            switch guide {
            case .app:
                HStack(spacing: UniSpace.s2) {
                    appLauncher("Instagram", image: "InstagramLogo") {
                        open(URL(string: "instagram://app")!, URL(string: "https://www.instagram.com")!)
                    }
                    appLauncher("TikTok", image: "TikTokLogo") {
                        open(URL(string: "tiktok://")!, URL(string: "https://www.tiktok.com")!)
                    }
                    appLauncher("YouTube", image: "YouTubeLogo") {
                        open(URL(string: "youtube://")!, URL(string: "https://www.youtube.com")!)
                    }
                }
            case .web:
                launcher("Browser") {
                    let web = URL(string: "https://www.google.com")!
                    open(web, web)
                }
            }
        }
        .padding(UniSpace.s2)
    }

    private func launcher(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "arrow.up.right")
            }
            .font(UniFont.badge.font)
            .foregroundStyle(UniColor.white)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(UniColor.canvasInverse, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(title)")
    }

    private func appLauncher(
        _ title: String,
        image: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(image)
                .resizable()
                .scaledToFit()
                .frame(width: 30, height: 30)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(title)")
    }
}

/// A phone screen sketched in a few shapes, enough to point at the Share
/// button and Uni in the share sheet.
private struct ShareStepScreen: View {
    let screen: ShareStep.Screen

    var body: some View {
        switch screen {
        case .post(let highlightsShare):
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(UniColor.terracottaWash)
                    .overlay {
                        Image(systemName: "fork.knife")
                            .font(.system(size: 18))
                            .foregroundStyle(UniColor.terracottaInk)
                    }
                HStack(spacing: 8) {
                    glyph("heart")
                    glyph("bubble.right")
                    glyph("paperplane", highlighted: highlightsShare)
                    Spacer(minLength: 0)
                }
            }
            .padding(10)
        case .page(let highlightsShare):
            VStack(alignment: .leading, spacing: 5) {
                Capsule()
                    .fill(UniColor.hairlineStrong)
                    .frame(height: 10)
                ForEach([1.0, 0.8, 0.9, 0.6], id: \.self) { width in
                    Capsule()
                        .fill(UniColor.hairline)
                        .frame(width: 80 * width, height: 5)
                }
                Spacer(minLength: 0)
                HStack {
                    glyph("chevron.left")
                    Spacer(minLength: 0)
                    glyph("square.and.arrow.up", highlighted: highlightsShare)
                    Spacer(minLength: 0)
                    glyph("book")
                }
            }
            .padding(10)
        case .shareSheet:
            VStack(spacing: 6) {
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        appIcon(nil)
                        appIcon(nil)
                        appIcon(Image("UniMascotSmile"))
                    }
                    Capsule()
                        .fill(UniColor.hairline)
                        .frame(height: 5)
                }
                .padding(8)
                .background(UniColor.canvas, in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(6)
        }
    }

    private func glyph(_ systemImage: String, highlighted: Bool = false) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(highlighted ? UniColor.active : UniColor.ink3)
            .frame(width: 18, height: 18)
            .overlay {
                if highlighted {
                    Circle().strokeBorder(UniColor.active, lineWidth: 1.5).padding(-4)
                }
            }
    }

    private func appIcon(_ image: Image?) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(image == nil ? UniColor.hairlineStrong : UniColor.surfaceWarmLight)
            .frame(width: 22, height: 22)
            .overlay {
                image?.resizable().scaledToFit().padding(3)
            }
            .overlay {
                if image != nil {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(UniColor.active, lineWidth: 1.5)
                        .padding(-3)
                }
            }
    }
}
