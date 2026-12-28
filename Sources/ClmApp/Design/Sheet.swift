import AppKit
import SwiftUI

/// The sheet's card: a warm gradient on a rounded card over the blurred window, the title in ink, the line
/// under it in muted.
struct Sheet<Content: View, Buttons: View>: View {
    var title: String
    var message: String
    @ViewBuilder var content: () -> Content
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: Space.group) {
            // A sheet whose content draws its own heading leaves the title empty, so the two never stack.
            if !title.isEmpty || !message.isEmpty {
                VStack(alignment: .leading, spacing: Space.pair) {
                    if !title.isEmpty {
                        Text(title).font(Type.heading).foregroundStyle(Look.warmInk).accessibilityAddTraits(.isHeader)
                    }
                    if !message.isEmpty { Text(message).font(Type.small).foregroundStyle(Look.warmMuted) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            content()
            // A sheet that places its own way out inside its content passes no buttons, and gets no empty row.
            if Buttons.self != EmptyView.self {
                HStack(spacing: Space.pair) {
                    Spacer()
                    buttons()
                }
                .buttonGroup()
                .compactButtons()
            }
        }
        .controlSize(.large)
        // The one sheet (CONTAINERS.md section 2.9): flat surface, sheetPadding on all sides.
        .rows().rowActions().padding(Look.sheetPadding).environment(\.inPanel, true)
        .frame(width: Look.sheetWidth)
        .liquidPanel(radius: Look.sheetRadius, fallback: Look.surface)
    }
}

/// Every row of a list in a sheet, scrolling past a point: an answer covers only what could be read. The list is
/// never taller than `SheetList.most`, so the sheet fits the smallest window, and while rows are hidden below, its
/// bottom edge fades, and the scroller shows.
struct SheetList<Rows: View>: View {
    var count: Int
    var lines = 2
    @ViewBuilder var rows: () -> Rows
    /// The rows' own height once laid out, so the box fits them and never stays half empty.
    @State private var fits: CGFloat?

    /// The tallest a list in a sheet gets: with the title, a three-line message and the buttons, the sheet stays inside
    /// the window. The smallest window holds `sheetListMost`; a bigger window shows that many more rows.
    @MainActor static var most: CGFloat {
        let window = NSApp.mainWindow?.contentLayoutRect.height ?? Look.window.height
        return max(Look.sheetListMost, window - (Look.window.height - Look.sheetListMost))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.line) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.item) { rows() }.padding(Look.inset).rowActions()
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        fits = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.visible)
            .fadesWhereMoreHides()
            .frame(height: min(Self.most, fits ?? CGFloat(count * (lines + 1)) * Space.group + Look.inset))
            .background(Look.warmTrack, in: RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous))
        }
    }
}

/// The middle of a popover between its title and its button: as tall as what it holds, and past `most` it scrolls, so
/// the title and the button stay on screen however long the list is.
struct PopoverScroll<Content: View>: View {
    var most = Self.windowMost
    @ViewBuilder var content: () -> Content
    /// The content's own height once laid out.
    @State private var fits: CGFloat?

    /// What the window's height leaves after the popover's title, button and insets. A popover hangs off a row inside
    /// the window, so one no taller than the window has room on the screen.
    @MainActor static var windowMost: CGFloat {
        max(NSApp?.mainWindow?.contentLayoutRect.height ?? 0, Look.window.height) - Look.popoverChrome
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.item) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    fits = $0
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .fadesWhereMoreHides()
        .frame(height: min(most, fits ?? most))
    }
}

/// The last rows of what scrolls fade out while more are hidden below.
private struct MoreBelow: ViewModifier {
    @State private var hidden = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.containerSize.height < g.contentSize.height - 2
            } action: { _, more in
                hidden = more
            }
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    Rectangle().fill(.linearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                        .frame(height: hidden ? Space.region : 0)
                }
            }
    }
}

extension View {
    func fadesWhereMoreHides() -> some View { modifier(MoreBelow()) }

    /// A floating surface: the menu bar panel, a dropdown's card. Glass tinted to the page, as the pill nav in
    /// `Glass.swift` draws it; macOS makes it opaque for Reduce Transparency.
    func floatingCard() -> some View { modifier(FloatingCard()) }

    /// A form in a window of its own: its switches on in `Look.statusToggleOn`, as every switch, and the scroller in the
    /// window's margin, never on the switches.
    func settingsForm() -> some View {
        tint(Look.statusToggleOn)
            .contentMargins(.trailing, Space.group, for: .scrollContent)
            .padding(.trailing, -Space.group)
    }
}

private struct FloatingCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Look.cardRadius, style: .continuous)
        if #available(macOS 26, *) {
            // The window's own black over the blur: a glass tint alone leaves it mid-grey over the menu's material.
            content.background(Look.pageTint, in: shape).glassEffect(.regular, in: shape)
        } else {
            content
                .background {
                    ZStack {
                        // One blur per window, the backdrop's: a solid fill here, never a second material on top.
                        shape.fill(Look.surface)
                        shape.fill(Look.pageTint)
                    }
                }
                .overlay { shape.strokeBorder(Look.glassEdge, lineWidth: 1) }
        }
    }
}

extension View {
    func failureAlert(_ failure: Binding<String?>) -> some View {
        alert("Couldn’t Finish", isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } }))
        {
            Button("OK") {}
        } message: {
            Text(failure.wrappedValue ?? "")
        }
    }
}
