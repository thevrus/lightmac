import SwiftUI

/// One line about a Homebrew that works but is worth a word. Blocks nothing.
struct HomebrewNote: View {
    var text: String

    var body: some View {
        Text(text).foregroundStyle(Look.muted).textSelection(.enabled)
    }
}

/// The guide on a page: a calm block centred in the column, as an empty page's headline sits. `fillsPage` centres it in
/// the page's height too, where it is all the page shows (Updates); above the shelves (Install) it keeps its own height.
struct HomebrewCard: View {
    var model: HomebrewModel
    var fillsPage = false
    /// The scroll view's height less the page's margins above and below, as `PageWaiting` measures it.
    @State private var page: CGFloat = 0

    var body: some View {
        HomebrewPanel(model: model)
            .frame(maxWidth: .infinity)
            .frame(minHeight: fillsPage ? page : nil)
            .background {
                if fillsPage {
                    Color.clear.containerRelativeFrame(.vertical)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { page = max(0, $0 - 2 * Look.margin) }
                }
            }
    }
}

/// The install guide, shown where a screen needs Homebrew and it is not usable. Words and actions
/// come from `HomebrewModel`. "Install Homebrew" downloads Homebrew's installer and opens it in Apple's
/// Installer; every other button only hands off to the browser, the clipboard or Terminal.
///
/// One headline, one line, the warning, one white capsule; the other ways in a quiet row of capsules under it, and
/// the fine print last. The words keep to the reading width; the row may run wider, and folds when it cannot.
struct HomebrewPanel: View {
    var model: HomebrewModel
    /// The other ways in stay folded until asked for.
    @State private var showOthers = false

    /// The one filled capsule: Install Homebrew where LightMac can run it, else the download, else the command.
    private enum Primary { case install, download, copy }

    private var primary: Primary {
        model.canInstallForMe ? .install : model.canDownload ? .download : .copy
    }

    var body: some View {
        VStack(spacing: Space.section) {
            heading
            VStack(spacing: Space.pair) {
                HStack(spacing: Space.pair) {
                    primaryButton
                    if model.installing {
                        Button("Cancel") { model.cancelInstall() }.ghostCapsule()
                    }
                }
                if let line = model.installLine {
                    // A measured bar while downloading; a moving one while there is nothing to measure.
                    ProgressView(value: model.installFraction) { Text(line).font(Type.small).monospacedDigit() }
                        .frame(maxWidth: Look.labeledBar)
                }
            }
            VStack(spacing: Space.item) {
                // A disclosure centred under the button, as the page is: its label is the toggle, closed until asked for.
                Button {
                    showOthers.toggle()
                } label: {
                    HStack(spacing: Space.line) {
                        Text("Other ways to set up")
                        Image(systemName: "chevron.right").font(Type.caption)
                            .rotationEffect(.degrees(showOthers ? 90 : 0))
                    }
                    .foregroundStyle(Look.muted)
                }
                .bare()
                .moves(with: showOthers)
                .accessibilityValue(showOthers ? "Expanded" : "Collapsed")
                if showOthers {
                    VStack(spacing: Space.pair) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Space.pair) { otherWays }
                            VStack(spacing: Space.pair) { otherWays }
                        }
                        .quietCapsules()
                        .disabled(model.installing)
                        if let note = model.downloadNote {
                            Text(note).detail().fixedSize(horizontal: false, vertical: true).heroLine()
                        }
                    }
                }
                if let feedback = model.feedback {
                    Text(feedback).foregroundStyle(Look.warmInk).fixedSize(horizontal: false, vertical: true).heroLine()
                }
            }
            VStack(spacing: Space.pair) {
                Text(model.footnote)
            }
            .detail()
            .fixedSize(horizontal: false, vertical: true)
            .heroLine()
        }
        .multilineTextAlignment(.center)
        .textSelection(.enabled)
    }

    private var heading: some View {
        VStack(spacing: Space.pair) {
            Text(model.title).font(Type.hero).foregroundStyle(Look.warmInk)
                .accessibilityAddTraits(.isHeader)
            Text(model.needsTools ? "\(model.what) \(model.password)" : model.what)
                .foregroundStyle(Look.cleanMuted)
                .fixedSize(horizontal: false, vertical: true).heroLine()
            if model.showsProblem, let problem = model.problem { Caution(problem).padding(.top, Space.line) }
        }
    }

    @ViewBuilder private var primaryButton: some View {
        switch primary {
        case .install:
            Button(model.installTitle) { model.startInstall() }
                .primaryCapsule()
                .disabled(model.installing)
                .help(model.installHelp)
        case .download:
            Button(model.downloadTitle) { model.download() }
                .primaryCapsule()
                .help(model.downloadHelp)
        case .copy:
            Button(model.copyTitle) { model.copyCommand() }
                .primaryCapsule()
                .help(model.copyHelp)
        }
    }

    /// Every way that is not the filled capsule, in the order a person tries them.
    @ViewBuilder private var otherWays: some View {
        if model.canDownload, primary != .download {
            Button(model.downloadTitle) { model.download() }
                .help(model.downloadHelp)
        }
        if primary != .copy {
            Button(model.copyTitle) { model.copyCommand() }
                .help(model.copyHelp)
        }
        Button("Open Terminal") { model.openTerminal() }
    }
}
