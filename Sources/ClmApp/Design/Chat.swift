import AppKit
import SwiftUI

// A conversation: your words in a bubble on the right, the answer as plain text on the page, and a glass field that
// floats over the end of it. Only the field and the button above it are glass; the words are content and stay solid.

/// Words that open to more under them: the whole line opens it, not only its chevron as in macOS's own.
struct Reveal<Content: View>: View {
    var title: String
    var content: Content
    @State private var open = false

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.pair) {
            RevealButton(title: title, open: $open)
            if open { content }
        }
        .moves(with: open)
    }
}

/// The line that opens a `Reveal`. In a list, where each row is drawn only when it shows, put it in a row and the rows
/// it opens after it.
struct RevealButton: View {
    var title: String
    @Binding var open: Bool

    var body: some View {
        Button {
            open.toggle()
        } label: {
            HStack(spacing: Space.line) {
                Mark("chevron.right").rotationEffect(.degrees(open ? 90 : 0))
                Text(title)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        .moves(with: open)
    }
}

/// Reading, before there is an answer: the spinner, then what is being read. It stands where the mascot will, and as
/// tall as it, so nothing moves when the answer comes.
struct Thinking: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: Space.pair) {
            Spinner()
            Text(text).foregroundStyle(Look.muted)
        }
        .frame(minHeight: Look.askMascotAvatar)
        .accessibilityElement(children: .combine)
    }
}

struct SlashCommand: Identifiable, Equatable {
    var name: String
    var detail: String
    var id: String { name }
    var typed: String { "/" + name }
}

/// How far the open command list reaches above the field, its gap included. It takes no room in the layout, so the page
/// asks for this to fade its words behind the list too. Zero while it is closed.
struct CommandListHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct CommandList: View {
    var commands: [SlashCommand]
    var chosen: Int
    var run: (SlashCommand) -> Void

    private static let row: CGFloat = 34
    private static let inset = Space.pair

    var body: some View {
        ScrollViewReader { list in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(commands.enumerated()), id: \.element.id) { i, command in
                        Button {
                            run(command)
                        } label: {
                            HStack(spacing: Space.item) {
                                Text(command.typed).frame(width: Look.commandWidth, alignment: .leading)
                                Text(command.detail).foregroundStyle(Look.muted).lineLimit(1)
                            }
                            .padding(.horizontal, Space.item)
                            .frame(maxWidth: .infinity, minHeight: Self.row, maxHeight: Self.row, alignment: .leading)
                        }
                        .buttonStyle(RowButtonStyle())
                        .background(
                            i == chosen ? Look.press : .clear, in: RoundedRectangle(cornerRadius: Look.commandRadius, style: .continuous)
                        )
                        .accessibilityAddTraits(i == chosen ? .isSelected : [])
                    }
                }
            }
            // The rows scroll up to the edge of the glass, not to a line inside it.
            .contentMargins(Self.inset, for: .scrollContent)
            // Six rows and half of the next, so it shows that more follow.
            .frame(height: Self.row * (commands.count > 6 ? 6.5 : CGFloat(commands.count)) + (commands.count > 6 ? 1 : 2) * Self.inset)
            .onChange(of: chosen) { if commands.indices.contains(chosen) { list.scrollTo(commands[chosen].id) } }
        }
        .accessibilityLabel("Commands")
        .clipShape(RoundedRectangle(cornerRadius: Look.fieldRadius, style: .continuous))
        .floats(in: RoundedRectangle(cornerRadius: Look.fieldRadius, style: .continuous))
    }
}

struct Composer<Accessory: View>: View {
    var prompt: String
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    /// An answer is on its way: the button, Esc and Command-Period stop it. Return still sends.
    var stops: Bool
    var canSend: Bool
    var send: () -> Void
    var stop: () -> Void
    /// A quiet button before the send one.
    @ViewBuilder var accessory: Accessory
    private var menu: [SlashCommand] = []
    private var chosen = 0
    private var choose: (Int) -> Void = { _ in }
    private var run: (SlashCommand) -> Void = { _ in }
    private var close: () -> Void = {}
    @State private var changed = Date.distantPast

    init(
        prompt: String, text: Binding<String>, focus: FocusState<Bool>.Binding, stops: Bool, canSend: Bool,
        send: @escaping () -> Void, stop: @escaping () -> Void, @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.prompt = prompt
        _text = text
        self.focus = focus
        self.stops = stops
        self.canSend = canSend
        self.send = send
        self.stop = stop
        self.accessory = accessory()
    }

    /// Lists commands over the field while `menu` holds any. Esc closes the list before it stops an answer.
    func commands(
        _ menu: [SlashCommand], chosen: Int, choose: @escaping (Int) -> Void, run: @escaping (SlashCommand) -> Void,
        close: @escaping () -> Void
    ) -> Self {
        var copy = self
        copy.menu = menu
        copy.chosen = chosen
        copy.choose = choose
        copy.run = run
        copy.close = close
        return copy
    }

    var body: some View {
        field.overlay(alignment: .topLeading) {
            if !menu.isEmpty {
                CommandList(commands: menu, chosen: chosen, run: run)
                    .background {
                        GeometryReader { Color.clear.preference(key: CommandListHeight.self, value: $0.size.height + Space.pair) }
                    }
                    // No height of its own, so it stands on the field's top edge and the page does not move.
                    // As wide as the field, right above it.
                    .fixedSize(horizontal: false, vertical: true).frame(height: 0, alignment: .bottom).offset(y: -Space.pair)
            }
        }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: Space.pair) {
            TextField(prompt, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .focused(focus)
                .onSubmit(submit)
                .onKeyPress(keys: [.return], phases: .down) { key in
                    guard key.modifiers.contains(.shift), let editor else { return .ignored }
                    editor.insertNewlineIgnoringFieldEditor(nil)
                    return .handled
                }
                .onKeyPress(keys: [.upArrow, .downArrow, .tab]) { key in
                    guard !menu.isEmpty else { return .ignored }
                    if key.key == .tab { run(menu[chosen]) } else { choose(key.key == .upArrow ? -1 : 1) }
                    return .handled
                }
                // One line is as tall as the buttons beside it, so the bar's inset is the same on every edge.
                .frame(minHeight: Look.fieldControl)
            accessory.quietAction().frame(height: Look.fieldControl)
            // Return sends as often as a click does: Ask and Stop swap in the same frame, with no motion.
            Button(stops ? "Stop" : "Ask", systemImage: stops ? "stop.fill" : "arrow.up", action: press)
                .labelStyle(.titleAndIcon)
                .buttonStyle(SendButton())
                .disabled(!stops && !canSend)
                .help(stops ? "Stop" : "Ask")
        }
        .font(Type.body)
        .padding(.leading, Space.group)
        .padding([.vertical, .trailing], Space.pair)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = true }
        .floats(in: RoundedRectangle(cornerRadius: Look.fieldRadius, style: .continuous))
        .onExitCommand(perform: !menu.isEmpty ? close : stops ? stop : nil)
        .onChange(of: stops) { changed = .now }
    }

    /// The text being edited. A SwiftUI field does not give its insertion point.
    private var editor: NSTextView? { NSApp.keyWindow?.firstResponder as? NSTextView }

    /// Return selects all of a field's text. What was not sent is still being written, so the next key must not replace it.
    private func submit() {
        // The field can keep the handler of an earlier draft, so `canSend` may be old here: `send` checks for itself.
        send()
        Task { @MainActor in if !text.isEmpty { editor?.moveToEndOfDocument(nil) } }
    }

    private func press() {
        guard Date.now.timeIntervalSince(changed) > 0.3 else { return }
        if stops { stop() } else { send() }
    }
}

/// A filled capsule with its word and symbol, that answers on the press. Its 14 and the 8 around it make the field's corner of 22.
private struct SendButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var still

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.sendLabel)
            .foregroundStyle(isEnabled ? AnyShapeStyle(Look.onPrimary) : AnyShapeStyle(Look.faint))
            .padding(.horizontal, Space.item)
            .frame(height: Look.fieldControl)
            .background(isEnabled ? AnyShapeStyle(Look.primaryFill) : AnyShapeStyle(Look.chip), in: .capsule)
            .contentShape(.capsule)
            // A press shrinks it a little; with less motion, the dimming alone answers.
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .moves(with: configuration.isPressed, Motion.quick)
    }
}

extension View {
    func linked() -> some View { inlineLink() }

    func quietAction() -> some View {
        labelStyle(.titleAndIcon).buttonStyle(.borderless).foregroundStyle(Look.muted)
    }

    /// The page's words go out behind a composer this tall, before the line of small print under its field.
    func fadesUnder(_ height: CGFloat) -> some View { modifier(FadesUnder(height: height)) }
    func floats<S: InsettableShape>(in shape: S) -> some View { modifier(Floats(shape: shape)) }
    func floatingCapsule() -> some View { modifier(FloatingCapsule()) }
}

private struct FadesUnder: ViewModifier {
    var height: CGFloat

    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                Rectangle()
                // Eased, as `TopFade` is. It starts just above the field, so a row is already soft where the field's
                // round corner cuts it. The fade is one line's height however tall the composer grows: with the command
                // menu open, no words show in the gap between it and the field.
                Rectangle()
                    .fill(
                        .linearGradient(
                            stops: [
                                .init(color: .black, location: 0), .init(color: .black.opacity(0.7), location: 0.3),
                                .init(color: .black.opacity(0.25), location: 0.65), .init(color: .clear, location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                    )
                    .frame(height: Space.group + Look.fieldControl)
                Color.clear.frame(height: max(0, height - Look.fieldControl))
            }
        }
    }
}

private struct Floats<S: InsettableShape>: ViewModifier {
    var shape: S

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape).overlay { shape.strokeBorder(Look.line) }
        }
    }
}

/// Our own glass, not `.buttonStyle(.glass)`: that one takes the app's white tint and comes out a solid white pill.
private struct FloatingCapsule: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let glass =
            content
            .labelStyle(.titleAndIcon)
            .font(Type.body)
            .foregroundStyle(Look.ink)
            .buttonStyle(CapsuleLabel())
            .litCapsule()
        if #available(macOS 26, *), !still {
            // Glass forms out of the page instead of fading in.
            glass.glassEffectTransition(.materialize)
        } else {
            glass.fades()
        }
    }
}

private struct CapsuleLabel: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, Space.group)
            .frame(height: Look.compactPillHeight)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
