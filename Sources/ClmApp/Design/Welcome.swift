import SwiftUI

// The first run's parts: a page with no nav, over the window's own glass, and the test file's two places.

/// The whole window, one centred column. It scrolls when a language or a text size makes it taller than the window.
struct WelcomePage<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { window in
            ScrollView {
                VStack(spacing: Space.region) { content() }
                    .padding(.horizontal, Look.margin)
                    // Clear of the traffic lights, and the same below, so the middle stays the middle.
                    .padding(.vertical, Look.navTop)
                    .frame(maxWidth: .infinity, minHeight: window.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { GlassBackdrop() }
        .tint(Look.accent)
        .ignoresSafeArea()
    }
}

/// A screen's title and the one line under it.
struct WelcomeWords: View {
    var title: String
    var line: String

    var body: some View {
        VStack(spacing: Space.item) {
            HeroTitle(title)
            Text(line).foregroundStyle(Look.cleanMuted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).heroLine()
        }
    }
}

/// One plain fact: a bare symbol in its hue, a name and a line.
struct WelcomePoint: View {
    var symbol: String
    var tone: Color
    var title: String
    var line: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.group) {
            Image(systemName: symbol).font(Type.symbol).foregroundStyle(tone).frame(width: Look.welcomeSymbol).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.line) {
                Text(title).font(Type.verdict)
                Text(line).detail().fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: Look.welcomePoints, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The test file and the two places it can be. It travels between them, so the eye sees where it went and that it is the
/// same file that comes back; with less motion it is simply in the other place.
struct TrashTrial: View {
    enum Place { case home, trash }
    var at: Place
    var name: String
    var home: String
    var trash: String
    @Namespace private var file

    var body: some View {
        HStack(spacing: Space.group) {
            place(home, symbol: "laptopcomputer", holds: at == .home)
            place(trash, symbol: "trash", holds: at == .trash)
        }
        .moves(with: at, Motion.settle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(name), \(at == .trash ? trash : home)"))
    }

    private func place(_ title: String, symbol: String, holds: Bool) -> some View {
        VStack(spacing: Space.item) {
            ZStack {
                if holds {
                    VStack(spacing: Space.pair) {
                        FileIcon(path: name, isFolder: false, size: Look.appCellIcon)
                        Text(name).font(Type.small).foregroundStyle(Look.warmInk).lineLimit(1)
                    }
                    .matchedGeometryEffect(id: "file", in: file)
                }
            }
            .frame(maxWidth: .infinity, minHeight: Look.welcomeFile)
            Label(title, systemImage: symbol).font(Type.detail).foregroundStyle(Look.muted)
                // One height whatever the symbol's own, so the two places stand level.
                .frame(height: Space.group)
        }
        .frame(width: Look.welcomePlace)
        .card()
    }
}
