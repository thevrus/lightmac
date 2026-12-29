import Synchronization
import SwiftUI

/// The design system's values. They are macOS's own: the person's accent color, the system's text colors and text
/// sizes, so light and dark, Increase Contrast and a chosen accent all work without us. Screens name a role ("muted",
/// "warn"), never a value; `DesignSystemTests` fails when one does not. See docs/design.md.
enum Look {
    // MARK: Text
    // Every text color reads at 4.5:1 or more on every surface text sits on, light and dark (WCAG AA); `faint` is for
    // symbols, which need 3:1. `ContrastTests` measures them. macOS's own greys are lighter than that.
    static let ink = Color.primary
    static let muted = Color(nsColor: Shade.muted.color)
    /// A symbol that only helps, and a word that cannot be used now.
    static let faint = Color(nsColor: Shade.faint.color)

    // MARK: Surfaces. Windows, cards and bars are drawn by macOS, not from here.
    /// A block that is not a form's card: a part of the menu bar panel, a list in a sheet.
    static let block = Color(nsColor: .quaternarySystemFill)
    static let chip = Color(nsColor: .tertiarySystemFill)
    /// The storage bar's unaccounted remainder: the darkest grey that still reads at 3:1 on the bar's lightest ground in dark.
    static let barOther = warmColor(light: (0.52, 0.52, 0.545), dark: (0.52, 0.52, 0.545))
    static let press = Color(nsColor: .secondarySystemFill)
    static let line = Color(nsColor: .separatorColor)
    /// Sidebar, toolbar and page are one sheet of this. Fixed, as macOS tints its own window color by the desktop picture,
    /// and not the same in every part.
    static let page = Color(nsColor: Shade.page.color)
    static let edge = Color(nsColor: Shade.edge.color)
    static let chosen = Color(nsColor: Shade.chosen.color)
    static let field = Color(nsColor: Shade.field.color)
    /// The tint of what floats on its own glass (the menu bar panel, the "…" menu): the window's black, so it reads
    /// as the same black glass over any desktop.
    static let glassTint = themed(light: (1, 1, 1), dark: (0, 0, 0), alpha: 0.82)
    /// The hairline a piece of glass catches the light with, where macOS draws none of its own.
    static let glassEdge = warmMuted.opacity(0.35)
    /// The one tint over the window's blurred desktop: black at 0.40 (Raycast's window), light enough that the wallpaper shows
    /// through the blur as Raycast's does, dark enough that white and small muted words keep their contrast
    /// (measured against near-black pages; see `cleanMuted`). One backdrop per window (`GlassBackdrop` in
    /// Glass.swift); no grey anywhere in it.
    static let pageTint = themed(light: (1, 1, 1), dark: (0, 0, 0), alpha: 0.40, lightAlpha: 0.88)

    static let hardest = Shade(light: 0.90, dark: 0.27)

    /// A color for words: the system's own, moved toward black in light and toward white in dark until it reads at 4.5:1
    /// on the hardest surface, 7:1 when the Mac asks for more contrast. The hue stays the person's or the system's.
    static func readable(_ base: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            var color = NSColor.gray
            appearance.performAsCurrentDrawingAppearance { color = base.usingColorSpace(.sRGB) ?? .gray }
            let look = Lighting(appearance)
            // Asked at every draw; the answer depends only on the resolved color and the lighting, so it is worked
            // out once for each. The base still resolves each time, so a new accent or contrast setting gets its own.
            let key = ReadableKey(
                red: color.redComponent, green: color.greenComponent, blue: color.blueComponent, alpha: color.alphaComponent,
                dark: look.dark, high: look.high)
            if let known = readableCache.withLock({ $0[key] }) { return known }
            let made = readable(color, in: look)
            readableCache.withLock { $0[key] = made }
            return made
        }
    }

    private struct ReadableKey: Hashable {
        var red, green, blue, alpha: CGFloat
        var dark, high: Bool
    }

    /// Dynamic colors resolve on whatever thread draws, so the cache is locked. A handful of entries: a few base
    /// colors, each in at most four lightings (and once more per accent the person picks).
    private static let readableCache = Mutex<[ReadableKey: NSColor]>([:])

    static func readable(_ color: NSColor, in look: Lighting) -> NSColor {
        let ground = NSColor(white: hardest.white(look), alpha: 1)
        let toward: NSColor = look.dark ? .white : .black
        var step: CGFloat = 0
        while step < 1, Contrast.ratio(color.blended(withFraction: step, of: toward) ?? color, ground) < (look.high ? 7 : 4.5) {
            step += 0.05
        }
        return color.blended(withFraction: min(step, 1), of: toward) ?? color
    }

    // MARK: Emphasis
    /// The one accent: the foreground (white on the black theme, near-black on the light one). Progress, data marks and
    /// links all take it.
    static let accent = white
    /// Words in the accent color: a link, the word on a Get button.
    static let link = white
    static let data = white
    static let warn = Color(nsColor: readable(.systemOrange))
    static let bad = Color(nsColor: readable(.systemRed))
    static let good = Color(nsColor: readable(.systemGreen))

    // MARK: Layout
    /// Between the window's edge and what floats over it.
    static let margin = Space.section
    /// The one page column: every screen, its floating bar and Ask, at most this wide, centred beside
    /// the panel, never closer than `margin` to the window's edge. No screen has a width of its own.
    static let pageWidth: CGFloat = 1280
    /// The narrow column, centred on the page column: the floating bottom bar and Ask (CONTAINERS.md 2.3, 2.6).
    static let narrowWidth: CGFloat = 640
    /// What is left at each side of the page column in a view this wide.
    static func gutter(_ width: CGFloat) -> CGFloat { max(margin, (width - pageWidth) / 2) }
    /// What macOS's plain `List` puts each side of its rows.
    static let listRowInset = Space.pair
    /// The search field in a page's header row.
    static let searchWidth: CGFloat = 180
    /// Inside a card (CONTAINERS.md section 2.1).
    static let inset = Space.group
    /// From a column edge (hover band, card edge) to a row's first icon or word, and to its last control.
    static let rowInset = Space.group
    /// The chevron at the end of a row that opens. A row without one leaves this free when it sits under one that has it.
    static let mark: CGFloat = 12
    static let fileIcon: CGFloat = 24
    /// The room a row's picture takes at the start of the row.
    static let iconSlot: CGFloat = 22
    /// A row's button is at least this wide, so Get and Open are the same size.
    static let rowActionWidth: CGFloat = 48
    static let deck = CGSize(width: 520, height: 540)
    static let deckIcon: CGFloat = 96
    static let deckCard: CGFloat = 420
    /// A picture under a row that folds open: the size of the row's own, so only the step in says it belongs to it.
    static let underIcon: CGFloat = 32
    static let window = CGSize(width: 820, height: 520)
    static let windowStart = CGSize(width: 1000, height: 680)
    /// Analyze: the list beside its map.
    static let analyzeList: CGFloat = 300
    static let report = CGSize(width: 520, height: 420)
    static let reportStart = CGSize(width: 560, height: 600)
    /// The window LightMac's own updates run in: one width for every stage, so it only grows downwards.
    static let updateWidth: CGFloat = 340
    static let updateIcon: CGFloat = 64
    /// The clear margin the icon's picture carries, taken off so its edge stands on the words' edge.
    static let updateIconMargin: CGFloat = 6
    static let updateNotes: CGFloat = 200
    /// A button in an alert of our own, as tall as macOS's.
    static let alertButton: CGFloat = 32
    /// A progress bar on its own line, at most.
    static let settingsWidth: CGFloat = 540
    static let settingsListHeight: CGFloat = 360
    /// The widest the sidebar panel may be dragged (Shell.swift clamps it there, and sooner where
    /// the page would fall below its own minimum width or the header below its folded need).
    static let sidebarMaxWidth: CGFloat = 320
    /// A toolbar item's height.
    static let toolbarItem: CGFloat = 32
    static let panel: CGFloat = 340
    static let hero: CGFloat = 108
    static let progressRing: CGFloat = 18
    /// The spinner beside words and in a button, and over the words when a whole page waits.
    static let spinner: CGFloat = 14
    static let pageSpinner: CGFloat = 22
    static let stopMark: CGFloat = 6
    static let stopRadius: CGFloat = 1.5
    static let tileRadius: CGFloat = 5
    /// The map of the disk, and the dot before each part's name under the storage bar.
    static let mapHeight: CGFloat = 240
    static let legendDot: CGFloat = 8

    // MARK: Ask
    static let bubbleRadius: CGFloat = 18
    /// The Ask starters' widest line: two or three chips side by side, never one long strip.
    static let starterRow: CGFloat = 560
    static let fieldRadius: CGFloat = 22
    static let fieldControl: CGFloat = 28
    static let commandRadius: CGFloat = 16
    static let commandName: CGFloat = 84
    /// The room above and below the words typed into the field.
    static let fieldPadding: CGFloat = 6

    // MARK: Readings
    static let chartHeight: CGFloat = 22
    static let chartRadius: CGFloat = 5
    /// The stroke of a chart's line, and of the outline of a part that is left out.
    static let chartStroke: CGFloat = 1.5
    static let panelChartMin: CGFloat = 40
    static let panelChart: CGFloat = 56
    static let panelValue: CGFloat = 84
    static let statCard: CGFloat = 300
    static let usageMeter: CGFloat = 48
    static let usageValue: CGFloat = 72
    static let storageBar: CGFloat = 12
    /// Between two parts of a storage bar, and each part's corners.
    static let storageGap: CGFloat = 3
    static let storagePartRadius: CGFloat = 3

    // MARK: Store
    static let shelfCell: CGFloat = 280
    static let linkCell: CGFloat = 200
    static let linkSymbol: CGFloat = 28
    static let linkRow: CGFloat = 44
    static let appCellHeight: CGFloat = 60
    static let appCellIcon: CGFloat = 56
    static let appCard: CGFloat = 200
    static let appCardIcon: CGFloat = 72
    static let appCardControl: CGFloat = 28
    static let appHeaderIcon = deckIcon
    static let appControl: CGFloat = 80
    /// An app with no icon: a tile with its first letter. Corner, inset and letter as parts of the tile's size.
    static let letterIconCorner: CGFloat = 0.18
    static let letterIconInset: CGFloat = 0.09
    static let letterIconText: CGFloat = 0.42

    static let bar: CGFloat = 320
    static let labeledBar: CGFloat = 420

    // MARK: The five values the theme is made of. Every named colour below is one of these, in both appearances.
    // Named for the dark theme they were measured on: `black` is the page and `white` the foreground, so in light
    // `black` is near-white and `white` near-black. The light stops are a first pass (docs/light-theme.md); dark is the
    // default and Settings > General offers light.
    // Light is macOS's own light look: Apple's page (#F5F5F7), label (#1D1D1F) and secondary label (#6E6E73).
    // Surfaces lift to white over the page, as grouped lists do; tracks sink into it with a few percent of ink.
    static let black = warmColor(light: (0.961, 0.961, 0.969), dark: (0.039, 0.039, 0.043))
    static let surface = warmColor(light: (1, 1, 1), dark: (0.075, 0.075, 0.086))
    static let track = warmColor(light: (0.910, 0.910, 0.925), dark: (0.118, 0.118, 0.129))
    static let white = warmColor(light: (0.114, 0.114, 0.122), dark: (1, 1, 1))
    static let grey = warmColor(light: (0.431, 0.431, 0.451), dark: (0.663, 0.663, 0.682))
    /// The foreground at an opacity, in dark; `light` when the light look wants a different strength.
    static func fg(_ alpha: CGFloat, light: CGFloat? = nil) -> Color {
        themed(light: (0.114, 0.114, 0.122), dark: (1, 1, 1), alpha: alpha, lightAlpha: light)
    }
    /// A surface raised off the glass: white in both, a breath in dark and most of the way to opaque in light.
    static func lift(dark: CGFloat, light: CGFloat) -> Color {
        themed(light: (1, 1, 1), dark: (1, 1, 1), alpha: dark, lightAlpha: light)
    }

    // MARK: One theme. Every page is the same near-black (near-white in light), every surface the same grey, one
    // hairline, one accent (the foreground).
    // Raycast's ladder: on glass every fill is white at a few percent, never a solid grey,
    // so the desktop keeps showing through. 5 for a surface or hover, 10 for a control or the chosen row, 10 for a line.
    /// A surface on the glass: a tooltip, a small card, a logo circle at rest (Raycast's action bar and fields).
    static let inkSurface = lift(dark: 0.05, light: 0.72)
    /// A control or the chosen row on the glass (Raycast's `--color-surface-control`, fg 10%).
    static let inkTrack = fg(0.10, light: 0.06)
    /// A card's edge: none in dark, where its tone sets it off the page; a hairline in light, where white stands on
    /// near-white.
    static let cardEdge = fg(0, light: 0.08)
    /// How strong a row's hue is behind it (`rowTile`): faint, as words stand on it.
    static let shareTint = 0.10
    /// The one separator (Raycast's `--color-border-separator`, fg 10%).
    static let inkHairline = fg(0.10)
    /// A card on the page: the page lifted by a little white, so it reads lighter than whatever is behind the window's
    /// glass, never a dark hole in it (CONTAINERS.md section 1.5).
    static let cardFill = lift(dark: 0.05, light: 0.72)
    /// The page itself: near-black, top lighter by a breath.
    static let warmPage = black
    /// A capsule track floating on the page: the pill nav, a row's button, the sub-tab row.
    static let warmTrack = inkTrack
    /// The one accent: white. What is new, what can be pressed in a row.
    static let warmAccent = white
    /// The fill of a row's pill button.
    static let warmAccentFill = inkTrack
    /// The quiet words under a name, and beside the chosen pill.
    static let warmMuted = grey
    /// Names and headings on the page.
    static let warmInk = white
    /// The brightest words and symbols: white. (The page's one button is `primaryFill`.)
    static let warmPrimary = white
    /// A row under the pointer, or open.
    static let warmHoverRow = fg(0.05, light: 0.04)
    /// Unselected pill words (#AEB1BD sampled on Clean): white at two-thirds over the page.
    static let warmPillMuted = warmColor(light: (0.360, 0.360, 0.380), dark: (0.682, 0.694, 0.741))
    /// The sub-tab row's track and chosen pill, on the one theme.
    static let warmSubNavTrack = fg(0.07, light: 0.05)
    static let warmSubNavSelected = lift(dark: 0.16, light: 1)
    /// The one primary button: white with black words (the owner, 2026-12-22), never a hue.
    static let primaryFill: Color = white
    /// Words and marks on `primaryFill`: black on the white button, white on the black one.
    static let onPrimary: Color = warmColor(light: (1, 1, 1), dark: (0, 0, 0))
    /// The part of the button's progress already moved, laid over `primaryFill` and under its words.
    static let primaryMoved = warmColor(light: (0.961, 0.961, 0.969), dark: (0.039, 0.039, 0.043)).opacity(0.14)
    /// Space macOS can free by itself, beside what is used in the disk's bar: grey, as nothing there is ours to clear.
    static let barPurgeable = grey
    /// A tick that is on: blue, with a white mark.
    static let tickFill = warmColor(light: (0.102, 0.400, 1), dark: (0.102, 0.400, 1))
    static let onTick = warmColor(light: (1, 1, 1), dark: (1, 1, 1))
    /// The chosen pill of a pill row: white in both. In dark it is the primary's white; in light it is Apple's
    /// segmented control, a white segment raised off the track by `chosenShadow`, the words in ink.
    static let navChosen = lift(dark: 1, light: 1)
    /// The primary button when it cannot be used. Dark keeps its look: the white capsule at 40 %, near-black words.
    /// Light is Apple's: a grey fill with quiet grey words that still read (3:1, `themeWordsRead`).
    static let primaryOffFill = themed(light: (0.114, 0.114, 0.122), dark: (1, 1, 1), alpha: 0.4, lightAlpha: 0.08)
    static let primaryOffInk = warmColor(light: (0.490, 0.490, 0.510), dark: (0.023, 0.023, 0.026))
    static let onNavChosen = warmColor(light: (0.114, 0.114, 0.122), dark: (0, 0, 0))
    /// The one shadow: under a chosen segment in light, tight and from above. None in dark, where tone lifts.
    static let chosenShadow = themed(light: (0, 0, 0), dark: (0, 0, 0), alpha: 0, lightAlpha: 0.14)
    /// Every mascot is white with near-black eyes, in both appearances for now (how it stands on a light page is
    /// open: docs/light-theme.md).
    static let mascotWhite = Color.white
    static let mascotEye = warmColor(light: (0.039, 0.039, 0.043), dark: (0.039, 0.039, 0.043))
    /// The mascot's little mouth: the eye ink, faded so the eyes stay the face.
    static let mascotMouth = mascotEye.opacity(0.25)
    /// The circle's sphere: lit white at the upper left, turning a cool light grey at the far edge.
    static let mascotLit = Color(red: 0.93, green: 0.93, blue: 0.95)
    static let mascotShade = Color(red: 0.42, green: 0.44, blue: 0.5)
    /// The core shadow on the side turned away from the light.
    static let mascotCore = black.opacity(0.35)
    /// Light bouncing back onto the sphere's far rim, and the soft shine where the light hits it.
    static let mascotRim = Color(red: 0.75, green: 0.8, blue: 0.9).opacity(0.7)
    static let mascotSpecular = Color.white
    /// The tiny glint in each eye, the light catching it.
    static let mascotGlint = Color.white.opacity(0.85)
    /// What a busy mascot draws round itself: scan rings, cleaning sparkles, thinking dots.
    static let mascotBusy = fg(0.55)

    /// A warm color of our own, with its paper twin in light.
    private static func warmColor(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        themed(light: light, dark: dark, alpha: 1)
    }

    /// One sRGB color in light, another in dark, at `alpha` (or `lightAlpha` in light, when given).
    private static func themed(
        light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat), alpha: CGFloat, lightAlpha: CGFloat? = nil
    ) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let darkLook = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let value = darkLook ? dark : light
                return NSColor(
                    srgbRed: value.0, green: value.1, blue: value.2, alpha: darkLook ? alpha : lightAlpha ?? alpha)
            })
    }

    // MARK: The Settings window (SettingsShell.swift): its two parts smoke the window's glass, the page darker
    // than the sidebar. The desktop still shows through both.
    static let settingsPage = themed(light: (0.961, 0.961, 0.969), dark: (0.055, 0.055, 0.055), alpha: 0.72)
    static let settingsSidebar = themed(light: (0.880, 0.880, 0.900), dark: (0.120, 0.120, 0.116), alpha: 0.60)
    static let settingsField = themed(light: (1, 1, 1), dark: (0, 0, 0), alpha: 0.32, lightAlpha: 0.72)
    static let settingsChosen = fg(0.14, light: 0.10)

    /// A window colour's parts: the wash over the page, top and foot, through which the desktop still shows a little in
    /// dark; the sidebar's glass, brighter so the panel stands off the page as it does without one; and the disc that stands
    /// for it in Settings, strong enough to tell apart in both looks.
    struct WindowTint {
        typealias Blend = (from: Color, to: Color)
        var wash: Blend
        var sidebar: Color
        var disc: Blend
    }

    static func tint(_ color: WindowColor) -> WindowTint? {
        typealias RGB = (CGFloat, CGFloat, CGFloat)
        func end(_ light: RGB, _ dark: RGB) -> Color { themed(light: light, dark: dark, alpha: 0.82, lightAlpha: 0.92) }
        func side(_ light: RGB, _ dark: RGB) -> Color { themed(light: light, dark: dark, alpha: 0.60) }
        func disc(_ red: Double, _ green: Double, _ blue: Double) -> Color { Color(.sRGB, red: red, green: green, blue: blue) }
        return switch color {
        case .none: nil
        case .blue:
            WindowTint(
                wash: (end((0.880, 0.940, 1), (0.050, 0.085, 0.220)), end((0.930, 0.960, 1), (0.085, 0.155, 0.380))),
                sidebar: side((0.815, 0.885, 0.965), (0.115, 0.195, 0.440)), disc: (disc(0.08, 0.14, 0.38), disc(0.20, 0.36, 0.78)))
        case .green:
            WindowTint(
                wash: (end((0.870, 0.970, 0.915), (0.035, 0.120, 0.095)), end((0.925, 0.975, 0.945), (0.060, 0.205, 0.160))),
                sidebar: side((0.810, 0.920, 0.860), (0.085, 0.240, 0.190)), disc: (disc(0.06, 0.22, 0.18), disc(0.20, 0.55, 0.42)))
        case .purple:
            WindowTint(
                wash: (end((0.950, 0.930, 1), (0.115, 0.055, 0.215)), end((0.970, 0.950, 1), (0.205, 0.100, 0.355))),
                sidebar: side((0.895, 0.870, 0.965), (0.245, 0.130, 0.410)), disc: (disc(0.19, 0.09, 0.36), disc(0.47, 0.24, 0.72)))
        case .red:
            WindowTint(
                wash: (end((1, 0.925, 0.940), (0.175, 0.045, 0.095)), end((1, 0.950, 0.960), (0.300, 0.080, 0.160))),
                sidebar: side((0.965, 0.865, 0.885), (0.350, 0.110, 0.195)), disc: (disc(0.30, 0.07, 0.17), disc(0.68, 0.20, 0.36)))
        case .orange:
            WindowTint(
                wash: (end((1, 0.935, 0.880), (0.180, 0.070, 0.035)), end((1, 0.955, 0.920), (0.315, 0.125, 0.065))),
                sidebar: side((0.965, 0.880, 0.815), (0.360, 0.155, 0.090)), disc: (disc(0.33, 0.11, 0.05), disc(0.78, 0.34, 0.16)))
        case .graphite:
            WindowTint(
                wash: (end((0.945, 0.950, 0.962), (0.105, 0.112, 0.128)), end((0.958, 0.962, 0.970), (0.165, 0.175, 0.200))),
                sidebar: side((0.880, 0.888, 0.905), (0.200, 0.212, 0.240)), disc: (disc(0.12, 0.13, 0.15), disc(0.36, 0.38, 0.42)))
        }
    }
    /// The hairline between a card's rows and round it: fainter than `inkHairline`, as a card holds many.
    static let settingsRule = fg(0.06, light: 0.08)

    // MARK: Sizes, measured: the one filled button.
    static let primaryPillHeight: CGFloat = 42.5
    /// A capsule beside a title or a list, and a sheet's: the header's height, as the App Store's Get.
    static let compactPillHeight: CGFloat = headerHeight
    /// The pill nav sits 40 pt from the window top, traffic lights alone above it.
    static let navTop = Space.lead
    /// The header row itself (CONTAINERS.md section 2.2).
    static let headerHeight: CGFloat = 28
    /// Header row bottom to the first content, and after the last content: the lines every screen shares.
    static let contentTop = Space.section
    static let pageBottom = Space.section
    /// Extra space over a hero block that has rows under it.
    static let heroTop = Space.lead
    /// Settled by the owner (2026-12-16): sub-tab pills sit at the content column's left edge, and every
    /// pushed page carries a back pill, where Command [ also leaves. No switches: these are the look.
    /// A sub-tab pill inside the header row (Apps: Uninstall / Updates / Startup).
    static let subNavHeight: CGFloat = 24
    /// The sub-tab track capsule in the header row: its pills plus `Space.line` above and below. The header's
    /// search field takes this height too, so the row's two capsules line up.
    static let subNavTrackHeight: CGFloat = subNavHeight + 2 * Space.line
    /// The overlapping stack a collapsed group row leads with: a little under the row icon (32 pt).
    static let iconStack: CGFloat = 28
    /// List rows: a two-line row with a 32 pt icon, a one-line row, the gap between rows, a section title row.
    static let rowHeight: CGFloat = 56
    static let rowHeightCompact: CGFloat = 32
    static let rowGap = Space.line
    /// A list row's room above and below its words: rows are told apart by space alone, so it is a step more than the
    /// line between a name and its words (owner, 2026-12-17: "more spacious, easier to read").
    static let rowPad = Space.pair
    /// A row under one that folds open: room of its own, less than a row's, so the block still reads as one.
    static let underRowPad = Space.line
    /// Over a section's header in a list: the gap that tells one group from the next, more than any row's.
    static let sectionGap = Space.group
    static let sectionHeader: CGFloat = 32
    /// Grid tiles: the gap between cards, the least tile width and height.
    static let gridGap = Space.item
    static let tileMin: CGFloat = 220
    static let tileMinHeight: CGFloat = 148
    /// The floating bottom bar: its height, and its distance from the window's bottom.
    static let barHeight: CGFloat = 48
    static let barBottom = Space.group
    /// The gap round the bar's button, the same above, below and at the end, so the pill sits concentric in the capsule.
    static let barInset: CGFloat = 6
    /// The bar's buttons: the capsule less its inset on both sides.
    static let barPillHeight = barHeight - 2 * barInset

    // MARK: Corners
    static let cardRadius: CGFloat = 16
    /// A row's own tile, inside a card or on the page.
    static let tileRowRadius: CGFloat = 10
    static let rowRadius: CGFloat = 8
    static let control: CGFloat = 8
    /// A tile of the Analyze map; a small tile's corner is smaller (`MapTile`).
    static let mapRadius: CGFloat = 14
    /// The window's corners, for any chrome clipped to the window frame; macOS draws the rest.
    static let windowRadius: CGFloat = 15
    /// A symbol's column in a menu row.
    static let menuSymbol: CGFloat = 16
    /// A thin mark's corner: a load bar beside a process.
    static let markRadius: CGFloat = 2
    /// The rule under the command bar's field.
    static let paletteRule: CGFloat = 1
    /// A key cap's height: the small words and room for its edge.
    static let keyCapHeight: CGFloat = 16
    /// What a question bubble in Ask leaves free on its leading side.
    static let bubbleIndent = Space.unit * 24
}

enum Tint {
    case blue, green, orange, purple, red, teal, gray, graphite

    var color: Color {
        switch self {
        case .blue: Color(red: 0.20, green: 0.49, blue: 0.83)
        case .green: Color(red: 0.46, green: 0.79, blue: 0.29)
        case .orange: Color(red: 0.95, green: 0.64, blue: 0.20)
        case .purple: Color(red: 0.52, green: 0.39, blue: 0.91)
        case .red: Color(red: 0.88, green: 0.36, blue: 0.43)
        case .teal: Color(red: 0.21, green: 0.69, blue: 0.75)
        case .gray: Color(white: 0.55)
        case .graphite: Color(white: 0.27)
        }
    }
}

/// A color in light and in dark, sRGB components 0...1: a surface whose dark stops were measured and whose
/// light stops are the same warmth lifted for a light window.
struct AppearancePair {
    var light: (CGFloat, CGFloat, CGFloat)
    var dark: (CGFloat, CGFloat, CGFloat)

    var color: Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
            })
    }
}

/// The page's flat surface, and the map's grey for everything past its largest tiles.
enum WarmSurface {
    static let surfaceTop = AppearancePair(light: (0.039, 0.039, 0.043), dark: (0.039, 0.039, 0.043)).color
    static let surfaceMid = AppearancePair(light: (0.039, 0.039, 0.043), dark: (0.039, 0.039, 0.043)).color
    static let surfaceBottom = AppearancePair(light: (0.039, 0.039, 0.043), dark: (0.039, 0.039, 0.043)).color

    static let restTile = AppearancePair(light: (0.910, 0.910, 0.918), dark: (0.235, 0.235, 0.243)).color
}

/// A tile of the Analyze map, in rank order: `Hue.map`'s pastels with ink words in light and dark. `rest`, for everything past the
/// largest tiles, is grey with the foreground's words. A tile under the pointer darkens toward black.
struct MapTone {
    var fill: Color
    var label: Color

    init(fill: Color, label: Color) {
        self.fill = fill
        self.label = label
    }

    private static let ink = Color(white: 0.09)
    static let rest = MapTone(fill: WarmSurface.restTile, label: Look.white)
    static let tones: [MapTone] = Hue.map.map { MapTone(fill: $0, label: ink) }

    static func tone(at rank: Int) -> MapTone {
        tones[((rank % tones.count) + tones.count) % tones.count]
    }

    var pressed: MapTone {
        guard let color = NSColor(fill).usingColorSpace(.sRGB),
            let dark = color.blended(withFraction: 0.12, of: .black)
        else { return self }
        return MapTone(fill: Color(nsColor: dark), label: label)
    }
}

/// The one spacing system: a 4 pt grid, named by how closely two things belong (Gestalt proximity), never by size.
/// The closer two things belong, the smaller the space between them, so the eye groups them before it reads them.
/// Nesting follows from it: a container's inset is at least the largest space inside it and at most the space
/// around it, so what is inside reads as one thing (CONTAINERS.md section 1). A fill or an edge is a grouping of its
/// own (common region), so cards in a grid may stand an `item` apart though each is a `group` inside.
/// Every space in the app is one of these, or 0. `SpacingTests` checks the grid and the order.
enum Space {
    /// One step of the grid.
    static let unit: CGFloat = 4
    /// Lines of one thing: a name over its line under it, a number over its unit, a row's band past its words.
    static let line = unit
    /// A thing and what names it: a symbol and its word, a word and its mark, a control and its caption.
    static let pair = unit * 2
    /// Siblings in one group: the parts of a row, buttons side by side, tiles in a grid.
    static let item = unit * 3
    /// Inside an enclosure (a card, a row's band), and between groups of one section.
    static let group = unit * 4
    /// Between the sections of a page, and inside a sheet: the page's own margin.
    static let section = unit * 6
    /// Between a page's regions: a hero and the rows under it.
    static let region = unit * 8
    /// Over a page's lead: the nav to the window's top, a hero to the header.
    static let lead = unit * 10

    /// The ladder from tightest to loosest. Each tier holds the one before it.
    static let ladder = [line, pair, item, group, section, region, lead]
}

/// macOS's text styles by role. No sizes of our own.
enum Type {
    static let display = Font.largeTitle.weight(.semibold)
    /// A reading in the menu bar panel.
    static let reading = Font.title2.weight(.semibold)
    static let body = Font.body
    /// The one line an answer opens with: what it comes to.
    static let verdict = Font.body.weight(.semibold)
    /// The name at the start of a point under the verdict: an app's name over what it uses.
    static let point = Font.body.weight(.medium)
    static let symbol = Font.title2
    static let card = Font.title2.weight(.semibold)
    static let fact = Font.title3.weight(.semibold)
    static let heading = Font.headline
    /// What is typed in the command bar: a size up from the words, regular, as Raycast's and shadcn's fields.
    static let paletteField = Font.title3
    /// The line under a row's name: secondary words at 11 pt on the tight scale.
    static let small = Font.system(size: 11)
    /// The words under a row's name that say what it is (`detail()`): a point over `small`, so a description reads
    /// without leaning in. Fixed-height readings (Status, a chart's labels) keep `small`.
    static let detail = Font.system(size: 12)
    /// The glyphs on a key cap: 11 pt semibold, the small words made heavier.
    static let keyCap = Font.system(size: 11, weight: .semibold)
    /// What an app costs, under its button.
    static let caption = Font.caption
    /// A word on the floating pill nav at the top of the window: 13 pt semibold.
    static let navPill = Font.body.weight(.semibold)
    /// A sub-tab's word: small and medium, under the nav's own.
    static let subNav = Font.system(size: 11, weight: .medium)
    /// The arrow beside the sort in force.
    static let sortArrow = Font.system(size: 9, weight: .semibold)
    /// A short line under a home hero, in serif.
    static let quote = Font.system(size: 17, weight: .regular, design: .serif)
    /// A list's name over its rows: Updates Available, Installed Apps.
    static let section = Font.subheadline.weight(.semibold)
    /// A sort word at rest, and the one in force.
    static let sortIdle = Font.subheadline
    static let sortActive = Font.subheadline.weight(.semibold)
    static let code = Font.callout.monospaced()
    static let sendLabel = Font.body.weight(.semibold)
    static let mark = Font.caption.weight(.semibold)
    static let side = Font.subheadline.weight(.medium)
    static let tile = Font.system(size: 12, weight: .medium)
    static let stepMark = Font.body.weight(.semibold)
    static let rowAction = Font.body.weight(.semibold)
    /// A control's word in the header: a macOS toolbar's own label, measured beside macOS's buttons there
    /// (13 pt medium on macOS 26), so it reads as one of them.
    static let toolbar = Font.body.weight(.medium)
    /// The page's name in the header, after Back and Forward: a toolbar title on macOS 26.
    static let headerTitle = Font.system(size: 15, weight: .semibold)
    static let menuCheck = Font.body.weight(.semibold)
    static let link = Font.callout.weight(.regular)
}

struct Shade {
    var light: CGFloat
    var dark: CGFloat
    var high: (light: CGFloat, dark: CGFloat)?

    static let muted = Shade(light: 0.40, dark: 0.66, high: (0.28, 0.80))
    static let faint = Shade(light: 0.44, dark: 0.58, high: (0.40, 0.70))
    static let page = Shade(light: 1, dark: 0.12)
    static let edge = Shade(light: 0.90, dark: 0.21, high: (0.5, 0.5))
    static let chosen = Shade(light: 0.93, dark: 0.22)
    static let field = Shade(light: 0.965, dark: 0.16)

    func white(_ look: Lighting) -> CGFloat {
        let high = look.high ? self.high : nil
        return look.dark ? high?.dark ?? dark : high?.light ?? light
    }

    var color: NSColor { NSColor(name: nil) { NSColor(white: white(Lighting($0)), alpha: 1) } }
}

struct Lighting {
    var dark: Bool
    var high: Bool

    init(dark: Bool, high: Bool) {
        self.dark = dark
        self.high = high
    }

    init(_ appearance: NSAppearance) {
        let high: [NSAppearance.Name] = [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
        let name = appearance.bestMatch(from: high + [.aqua, .darkAqua]) ?? .aqua
        dark = [.darkAqua, .accessibilityHighContrastDarkAqua].contains(name)
        self.high = high.contains(name)
    }
}

/// WCAG's contrast ratio between two opaque colors.
enum Contrast {
    static func ratio(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    static func luminance(_ color: NSColor) -> CGFloat {
        guard let c = color.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
}

extension Type {
    /// Every hero's one headline, Clean's, Analyze's and Optimize's alike: SF bold at the large-title size.
    static let hero = Font.largeTitle.weight(.bold)
    /// The tick or dash inside a checked box.
    static let tickMark = Font.system(size: 9, weight: .heavy)
}

extension Look {
    /// Optimize's quiet words: muted in dark, darkened in light until small words read on the warm card
    /// (the shared muted measures 3.8:1 there; this one measures 5.3:1 or better on every Optimize surface).
    static let optimizeMuted = grey
    /// Optimize's own page, measured: neutral warm grey (#3B3735 to #282528), not the maroon other pages use.
    /// Light is the same neutral warmth on porcelain.
    static let optimizeBgTop = black
    static let optimizeBgBottom = black
    /// The page gradient itself, top to bottom.
    static let optimizeBackdrop = LinearGradient(
        colors: [optimizeBgTop, optimizeBgBottom], startPoint: .top, endPoint: .bottom)
    /// The hero mascot's width: the one star, the same size on every hero page.
    static let heroMascotWidth: CGFloat = 238
    /// The same mascot where the page is short (the smallest window, 820 × 548): smaller, so the safety line under
    /// Clean still shows without scrolling.
    static let heroMascotCompact: CGFloat = 168
    /// Below this page height the hero mascot takes `heroMascotCompact`.
    static let heroShortPage: CGFloat = 560
    /// How far down the window a hero's headline sits where its page changes height as it works (Optimize):
    /// fixed, so the headline never jumps between phases.
    static let heroTopShare: CGFloat = 0.28
    static let askMascotAvatar: CGFloat = 20
}

extension Look {
    /// Clean's quiet words on the page: muted in dark, darkened in light until they read
    /// (6.3:1 or better on `warmPage` in both appearances, measured).
    static let cleanMuted = grey
    /// (Clean's hero mascot takes `heroMascotWidth` above, the one star at the one size.)
    /// The main button's height, measured ("Scan your Mac" / "Review results").
    static let cleanButtonHeight: CGFloat = 42
    /// The main button at its shortest: text sets the width beyond this.
    static let cleanButtonMinWidth: CGFloat = 208
    /// The same capsule while Clean runs: room for "Moving 999.9 of 999.9 GB" at one width throughout.
    static let cleanProgressMinWidth: CGFloat = 248
    /// Two lines and a tick: Clean's rows sit a touch tighter than a 65 pt pitch.
    static let cleanRowPitch: CGFloat = 60
}

extension Look {
    /// Status's quiet words on the olive card: lightened in dark and darkened in light until they read (about 5:1).
    static let statusMuted = grey
    /// The battery's green, and a charging accessory's.
    static let statusBatteryGreen = Hue.green
    /// A switch on (#66B093 in Settings and Startup alike).
    static let statusToggleOn = warmColor(light: (0.28, 0.58, 0.46), dark: (0.400, 0.690, 0.576))
    /// The height of a Status card's chart, and of the mascot standing in the same place.
    static let statusChartHeight: CGFloat = 26
    static let statusMascotWidth: CGFloat = 58
}

extension Type {
    /// A Status card's big number: about 28 pt.
    static let statusNumber = Font.title.weight(.semibold)
    /// A Status card's name: the small size at medium weight, in its own case.
    static let statusLabel = Font.callout.weight(.medium)
}

extension Look {
    /// The small pill a Settings choice sits in, on that card.
    static let warmSheetPill = inkSurface
    /// A sheet's width, and its card's corners: a Settings card has about 16 pt corners;
    /// a question over our smaller windows keeps the width it had and takes the corners.
    static let sheetWidth: CGFloat = 520
    /// How tall the list behind a Details row's (i) grows before it scrolls.
    static let reviewListHeight: CGFloat = 380
    /// A sheet's padding on all four sides: the one sheet (CONTAINERS.md section 2.9).
    static let sheetPadding = Space.section
    /// The menu bar panel's width, inside the one `panel()` container.
    static let panelWidth: CGFloat = 340
    /// The command bar's width, and how far below the window's top it hangs.
    /// The dim under the command bar, so the window behind it steps back.
    static let paletteDim = Color.black.opacity(0.22)
    static let paletteWidth: CGFloat = 512
    /// The size the bar grows from as it opens.
    static let paletteArrivalScale: CGFloat = 0.95
    /// The command bar is clear Liquid Glass: the page bends through it, with a breath of tint so the words still read.
    static let paletteTint = themed(light: (1, 1, 1), dark: (0.04, 0.04, 0.045), alpha: 0.28, lightAlpha: 0.45)
    /// A small glass button's own light, and its rim: lit from the upper left, with the light leaving at the lower right.
    static let litTint = themed(light: (1, 1, 1), dark: (1, 1, 1), alpha: 0.12, lightAlpha: 0.35)
    static let litRim = LinearGradient(
        stops: [
            .init(color: lift(dark: 0.55, light: 1), location: 0),
            .init(color: lift(dark: 0.14, light: 0.5), location: 0.4),
            .init(color: lift(dark: 0.14, light: 0.5), location: 0.65),
            .init(color: lift(dark: 0.38, light: 1), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    /// The bar's lip: light catching its top edge, fading down its sides, a faint return along the bottom.
    static let paletteLip = LinearGradient(
        stops: [
            .init(color: lift(dark: 0.34, light: 0.95), location: 0),
            .init(color: lift(dark: 0.06, light: 0.35), location: 0.35),
            .init(color: lift(dark: 0.03, light: 0.25), location: 0.8),
            .init(color: lift(dark: 0.12, light: 0.6), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    /// The line under the field: a breath, not a rule.
    static let paletteDivider = fg(0.07, light: 0.08)
    /// The picked row and the open entry's chip: a lighter pane on the glass with its own faint edge.
    static let paletteSelection = fg(0.12, light: 0.08)
    static let paletteSelectionEdge = fg(0.08, light: 0.06)
    static let paletteRowHeight: CGFloat = 32
    static let paletteIconWidth: CGFloat = 16
    static let paletteListHeight: CGFloat = 300
    /// The one checkbox: an outline square, its corner and its 1 pt edge at rest.
    static let tickSize: CGFloat = 15.5
    /// A meter's bar and its track, the empty part's faint white.
    static let meterHeight: CGFloat = 6
    /// A row's stand-in while its reading comes.
    static let skeletonRow: CGFloat = 18
    static let meterTrack = fg(0.12, light: 0.10)
    /// An app's row in a list: a 61 pt pitch, before the 4 pt between rows.
    static let appRowHeight: CGFloat = 61
    static let tickRadius: CGFloat = 4
    static let tickEdge = fg(0.45, light: 0.55)
    /// The longest a line of prose runs, about 75 characters: answers, notes, a hero's sub-line. Rows stay full width.
    /// About 72 characters of 13 pt text: inside the 60 to 75 a line reads best at.
    static let readingWidth: CGFloat = 470
    /// The first run: the width of a fact with its symbol, the symbol's column, and each place the test file can be.
    static let welcomePoints: CGFloat = 380
    static let welcomeSymbol: CGFloat = 32
    static let welcomePlace: CGFloat = 180
    static let welcomeFile: CGFloat = 88
    /// Extra space between a caption's lines: 12 pt text at about 1.45, so one that wraps still reads as lines.
    static let detailLeading: CGFloat = 3
    /// The narrowest an app's card gets, its inset included.
    static let appCardMin: CGFloat = 232
    /// Ask's command list: the typed command's column.
    static let commandWidth: CGFloat = 84
    static let paletteTop = Space.unit * 24
    static let sheetRadius: CGFloat = 16
    /// The tallest a list in a sheet gets, so the sheet fits the smallest window.
    static let sheetListMost: CGFloat = 220
    /// What a popover's title, button, insets and arrow take beside the part that scrolls.
    static let popoverChrome: CGFloat = 160
}

extension EnvironmentValues {
    /// Set by a page's hero for its buttons: a quiet one there is as wide as the filled capsule it stands in for.
    @Entry var inHero = false
}
