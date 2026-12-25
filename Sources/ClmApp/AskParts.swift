import SwiftUI

// Ask's own parts: the conversation page, a question's bubble, an answer as it is written, and a question the empty
// page offers. Layout only: every size is a token in Design/Tokens.swift.

/// A conversation that keeps its end in view while it grows, until the reader scrolls up. `id` changes with every new
/// question, `length` with every word.
struct ChatPage<Messages: View, Welcome: View, Composer: View>: View {
    var id: Int
    var length: Int
    /// The removal running from an answer, in words while it runs. Nil: no toast. It stands at the foot of the
    /// conversation, above the composer: the one place in view wherever the reader has scrolled to.
    var toast: String? = nil
    /// A removal that just landed, confirmed the same way, with its Undo.
    var success: Binding<SuccessNotice?> = .constant(nil)
    @ViewBuilder var messages: Messages
    @ViewBuilder var welcome: Welcome
    @ViewBuilder var composer: Composer

    @State private var position = ScrollPosition(edge: .bottom)
    @State private var atEnd = true
    @State private var follows = true
    /// How tall the composer stands: the conversation ends that far above the page's foot, so its last line clears the field.
    @State private var foot: CGFloat = 0
    /// How far the open command list reaches above the field; zero while it is closed.
    @State private var commands: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) { messages }
                // Only a new question moves: it rises from the field it was typed in.
                .animation(still ? Motion.fade : Motion.standard, value: id)
                .frame(maxWidth: Look.narrowWidth, alignment: .leading).frame(maxWidth: .infinity)
                .padding(.bottom, foot + Space.group)
        }
        .topFade()
        .fadesUnder(foot + commands)
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .onScrollGeometryChange(for: ScrollPlace.self, of: ScrollPlace.init) { old, new in
            atEnd = new.atEnd
            if new.movedUp(from: old) { follows = false } else if new.atEnd, !old.atEnd { follows = true }
        }
        // Letting go starts with the first touch, before the page has moved.
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { follows = false } else if phase == .idle, atEnd { follows = true }
        }
        .onChange(of: id) { toEnd() }
        .onChange(of: length) { if follows { position.scrollTo(edge: .bottom) } }
        .onChange(of: foot) { if follows { position.scrollTo(edge: .bottom) } }
        // Over the conversation, not under it: the words scroll behind the field's glass, with no band of their own.
        .overlay { floating }
        .onPreferenceChange(CommandListHeight.self) { commands = $0 }
    }

    private var floating: some View {
        VStack(spacing: 0) {
            Color.clear
                .allowsHitTesting(false)
                .overlay { welcome }
                // Above the composer: at the foot of what is in view, never over the field.
                .toast(shown: toast != nil, text: toast ?? "")
                .successToast(success)
            VStack(spacing: 0) {
                // A glass group of its own: the button never melts into the field under it.
                VStack(spacing: 0) {
                    if offersLatest {
                        Button("Go to Latest", systemImage: "arrow.down") { toEnd() }
                            .help("Go to the latest answer")
                            .floatingCapsule()
                            .padding(.bottom, Space.item)
                    }
                }
                .glassGroup(spacing: 0)
                // Measured without the button above it, so the page does not move when that comes and goes.
                VStack(spacing: Space.pair) { composer }
                    .padding(.bottom, Space.item)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { foot = $0 }
            }
            .frame(maxWidth: Look.narrowWidth).frame(maxWidth: .infinity)
            .padding(.top, Space.item)
            .moves(with: offersLatest)
        }
    }

    /// Not while the command list is open: the list lies over it, and its shape showed through the glass.
    private var offersLatest: Bool { !atEnd && !follows && commands == 0 }

    private func toEnd() {
        follows = true
        withAnimation(still ? nil : Motion.standard) { position.scrollTo(edge: .bottom) }
    }
}

private struct ScrollPlace: Equatable {
    var top: CGFloat
    /// The content, the window and the bar: while these stay, only a person moves the page up.
    var sizes: [CGFloat]
    var atEnd: Bool

    init(_ g: ScrollGeometry) {
        top = g.contentOffset.y
        sizes = [g.contentSize.height, g.containerSize.height, g.contentInsets.bottom]
        atEnd = g.visibleRect.maxY >= g.contentSize.height + g.contentInsets.bottom - Space.region
    }

    func movedUp(from old: ScrollPlace) -> Bool { sizes == old.sizes && top < old.top - 1 }
}

struct Bubble: View {
    var text: String
    init(_ text: String) { self.text = text }
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Text(text)
            .textSelection(.enabled)
            .padding(.horizontal, Space.group)
            .padding(.vertical, Space.pair)
            .background(Look.press, in: RoundedRectangle(cornerRadius: Look.sheetRadius, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, Look.bubbleIndent)
            .transition(
                still ? .opacity : .asymmetric(insertion: .offset(y: Space.item).combined(with: .opacity), removal: .opacity))
    }
}

/// An answer as it is written. The first line of a longer answer is its verdict, in bold; a line that starts with
/// `AnswerText.bullet` is a row (the app's picture when it is known, then its name over what it uses). The newest
/// words come in lighter and settle as the next ones arrive.

struct WrittenText: View {
    /// What is on screen so far, and the whole of it for VoiceOver.
    var shown: String
    var whole: String
    var writing: Bool
    /// The installed apps the answer names, for the picture of a row.
    var apps: [AskModel.MentionedApp] = []

    var body: some View {
        let blocks = AnswerText.blocks(shown)
        let hasMore = AnswerText.blocks(whole).count > 1
        // The picture's column only where a row has one: plain bullets hang close to their words. Read from the whole
        // answer, so the rows do not shift as it is written.
        let named = AnswerText.rowNames(whole)
        let mark = apps.contains { named.contains($0.name) } ? FoldColumns.iconWidth : Space.item
        VStack(alignment: .leading, spacing: Space.item) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, lines in
                VStack(alignment: .leading, spacing: Space.line) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { n, line in
                        let last = writing && index == blocks.count - 1 && n == lines.count - 1
                        if let row = AnswerText.row(line) {
                            pointRow(row, mark: mark, fading: last)
                        } else {
                            Text(styled(line, fading: last))
                                .font(index == 0 && hasMore && AnswerText.isVerdict(lines) ? Type.verdict : Type.body)
                        }
                    }
                }
            }
        }
        .lineSpacing(Space.line)
        .textSelection(.enabled)
        .reading()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(whole)
    }

    private func pointRow(_ row: (name: String?, rest: String), mark: CGFloat, fading: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.pair) {
            Group {
                if let name = row.name, let app = apps.first(where: { $0.name == name }) {
                    AppPicture(icon: AppIcons.face(path: app.path, token: app.token, name: app.name), size: FoldColumns.iconWidth)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Space.pair }
                } else {
                    Text("\u{2022}").foregroundStyle(Look.muted)
                }
            }
            .frame(width: mark)
            Text(styled(row, fading: fading))
        }
    }

    private func styled(_ row: (name: String?, rest: String), fading: Bool) -> AttributedString {
        var out = AttributedString(row.name.map { $0 + ":" } ?? "")
        out.font = Type.point
        var rest = AttributedString(row.name == nil ? row.rest : " " + row.rest)
        rest.foregroundColor = Look.muted
        out.append(rest)
        return fading ? fade(out) : out
    }

    private func styled(_ line: String, fading: Bool) -> AttributedString {
        fading ? fade(AttributedString(line)) : AttributedString(line)
    }

    private func fade(_ whole: AttributedString) -> AttributedString {
        var text = whole
        var end = text.endIndex
        for strength in [0.25, 0.5, 0.75] {
            guard end > text.startIndex else { break }
            let start = text.characters[..<end].dropLast().lastIndex(of: " ") ?? text.startIndex
            text[start..<end].foregroundColor = Look.ink.opacity(strength)
            end = start
        }
        return text
    }
}

/// How an answer's plain text is laid out: blocks split by a blank line, a verdict first, bullet lines as rows. The
/// text itself stays plain, so Copy, `clm ask` and VoiceOver read it as it is.
enum AnswerText {
    static let bullet = "\u{2022} "

    static func blocks(_ text: String) -> [[String]] {
        text.components(separatedBy: "\n\n").map { $0.components(separatedBy: "\n") }.filter { !($0.count == 1 && $0[0].isEmpty) }
    }

    /// One short line on its own is a verdict; a longer first paragraph is just text.
    static func isVerdict(_ lines: [String]) -> Bool { lines.count == 1 && lines[0].count <= 140 && row(lines[0]) == nil }

    /// A bullet line, split at its first colon into the app's name and what is said of it.
    static func row(_ line: String) -> (name: String?, rest: String)? {
        guard line.hasPrefix(bullet) else { return nil }
        let body = String(line.dropFirst(bullet.count))
        guard let colon = body.firstIndex(of: ":") else { return (nil, body) }
        let name = String(body[..<colon])
        guard name.count <= 40 else { return (nil, body) }
        return (name, String(body[body.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
    }

    /// The names a bullet line starts with, so the strip under the answer need not show their pictures twice.
    static func rowNames(_ text: String) -> Set<String> {
        Set(blocks(text).flatMap { $0 }.compactMap { row($0)?.name })
    }
}

/// A question to start with: a Liquid Glass capsule that answers the pointer, as the nav does. All starters share
/// one width so the stack reads as a set.
struct Starter: View {
    var text: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text).lineLimit(1)
                .padding(.horizontal, Space.group)
                .padding(.vertical, Space.item)
                .contentShape(Capsule())
        }
        .buttonStyle(RowButtonStyle())
        .liquidCapsule(fallback: Look.cardFill)
    }
}
