# Design system

The app has a floating pill nav with a Raycast and Linear finish: one black theme everywhere (light is a choice in
Settings, docs/light-theme.md), tone instead of shadows, compact rows and a tight type
scale (13 body, 11 secondary, one larger title), muted grey secondary words, and one flat hue per kind of thing (see Colour, below).
The window has no title bar and no toolbar: only the traffic lights, inside a floating glass panel at the
left, as in System Settings (the panel is the one Settings uses, `SettingsShell.swift`). Its background is smoked
glass over the desktop (see Glass, below), and glass is also where things float: the panel and the bars at a
list's foot. Screens sit in one of three containers (next section). Command K
opens a command bar over the window that reaches every place in plain words and only ever opens pages.
Everything that decides the look is in `Sources/ClmApp/Design`. Screens say what a thing is, never how it looks,
so a redesign is an edit of that folder.

See every part on one page, with fake data:

```bash
CLM_DEMO=gallery swift run ClmApp -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker 27.2
```

The linker flags matter. macOS draws an app in the look of the SDK its binary names, and `swift build` writes the
oldest supported macOS (15.0) there, which gives the old look. `scripts/release/make-release.sh` passes the real SDK
and refuses to package a binary without it.

Design skills and rule sets from outside (`product-design-rules`, component kits) are advice: where one says otherwise,
this file wins, then `anti-slop`.

## Where to change what

| To change | Edit |
| --- | --- |
| Colors by role | `Look` in `Tokens.swift`: the one black page, surface, track, the alpha ladder (white 5% and 10%), white accent and white button |
| The hues, one per kind, and the Analyze map's tiles | `Hue.swift` |
| Text sizes and weights | `Type` in `Tokens.swift`: 13 body, 11 secondary, one title; key caps are `Type.keyCap` |
| Gaps | `Space` in `Tokens.swift`: a 4 pt grid named by how closely things belong (see Spacing below) |
| Window sizes, bar widths, corners | `Look` (Layout, Corners) in `Tokens.swift`: rows 8 pt, tile rows 10 pt, cards 16 pt, capsules for pills and buttons |
| Glass: the window's own backdrop, the sidebar panel and the bars that float over a list, and both before macOS 26 | `Glass.swift` (`GlassBackdrop` over the desktop, Liquid Glass where the system has it, `.ultraThinMaterial` before) |
| The mascot (white fur on the Clean hero and the icon) | `Mascot.swift`, `Look.mascotWhite`, `Look.heroMascotWidth` |
| The command bar over the window (Command K) | `Palette.swift` (the panel) and `CommandBar.swift` (its entries, which only open pages) |
| Page tops (`HeroTitle`, `Headline`), rows, rows that open or leave, files, words to copy (`.code()`) | `Cards.swift` |
| Readings, small charts, the map's tiles | `Charts.swift` |
| The conversation in Ask: bubble, written answer, field, its slash commands | `Chat.swift` |
| Buttons and checkboxes: one look per place (a row, the page's one button, an inline link) | `Controls.swift` |
| Dropdowns: the closed control and the card of rows it opens | `Dropdown.swift` |
| How things move, and how much when the Mac asks for less | `Motion.swift` |
| The window shell: the sidebar's groups and header, sub-tab pills, the three page containers (`heroPage`, `listPage`, `dashboardPage`) and `panel()` | `Shell.swift` |
| The Settings window: sidebar, header, cards of rows | `SettingsShell.swift` |
| Install and Updates: shelves, app cells, cards, an app's header | `Shelves.swift` |
| Questions and results over the window | `Sheet.swift` |

## Parts

The parts look like BoardUI's (boardui.com; the owner, 2026-12-22: "look more like it was created using these
components", and not a redesign: every screen keeps its layout). The look only, drawn in SwiftUI: none of its code,
icons or assets.

- A card has no edge in dark and 16 pt corners (`cardSurface`); its tone sets it off the page. Light keeps a hairline.
- A card's name is medium, muted and in sentence case, then one large number at medium weight with its unit beside it.
- What is pressed is a full capsule in Liquid Glass, not BoardUI's rounded rectangle (the owner, 2026-12-22: "keep
  using liquid glass", "rounded full buttons as before"): a quiet button, a dropdown, a tab row, search, the nav and the
  floating bar. The main button is the same capsule filled white; a row's verb is one filled with the track.
- Bars stand in quiet columns the chart's full height (`CoreBars`), each as tall as its load. How full something is, is a row of ticks
  (`TickMeter`). Parts of a whole are separate pieces with a gap (`StorageBar`).
- Say a thing once. A heading is left out where its tab already names the list and its button the size (Ready to clean),
  a row's reason where the sentence over the list gives it, and words where a button says them (Update).
- Every Status card has one shape (2026-12-24): symbol, name over one grey line, the number at the right; a
  chart; three rows naming what the number is made of, apps by their icons. The line says how it is ("Busy", "Plenty
  free") or, when there is nothing to say, a plain fact ("14 cores"), never both. An action stands on the row it acts on
  (Quit on the app at fault, never on the others). The name opens the readings on hover or a click. Storage is the one
  disk card, two columns wide. Status has no chips.
- A row's size stands right before its button, never after it or at the far edge.
- A row that has a size may be a tile with its hue behind it as far as its share goes (`rowTile`: System Data).

## Colour

Reference: BoardUI's dark dashboards (boardui.com, 2026-12-22, the owner: "make the app more colourful"). The page,
the cards and the words stay black, white and grey; the data carries the colour.

- One flat hue per kind (`Hue`), the same wherever the kind shows: CPU sky, GPU purple, memory pink, battery green,
  disk blue, network teal, temperature indigo, health lime; apps blue, your files teal, developer lime, caches pink,
  AI purple, Homebrew indigo. Tools and the store's categories have a hue each.
- A hue goes on a symbol, a chart, a share of a bar, or faintly behind a row as its share (`rowTile`). Never on a word,
  a number or a whole card.
- The empty part of a ring, and of the menu bar panel's meters, is the same hue at 20% (`Hue.track`); of columns and ticks, grey (`Look.meterTrack`).
- No kind is yellow, orange or red: those only ask for a look. Amber (`Hue.amber`) is what waits on a decision,
  orange (`Look.warn`) a warning, red (`Look.bad`) a problem.
- `Look.bad` outranks the hue: a card that warns turns red whole, symbol, number and chart. A word says it too.
- The page's one button is white with black words (`Look.primaryFill`; the owner, 2026-12-22), never a hue. Blue is
  a tick that is on (`Look.tickFill`). No gradients and no glows.
- The Analyze map is the exception: its tiles are flat pastels by rank (`Hue.map`), only to tell neighbours apart.
  Ink words at the bottom left, no icons, the same in light and dark (the owner, 2026-12-24).
- Folders has two pills: the map, and Biggest files (`BiggestFilesView`), one list from the whole home folder. Nothing is
  read before its button or selected for you; files in folders LightMac never moves from get Show in Finder, not Trash.
- What macOS manages (purgeable space too), and what is nobody's kind, stays grey.

## Glass

- The finish follows Raycast's. One theme, black, on every screen, sheet and the menu bar panel. No gradients.
  Colour is not Raycast's: see Colour. Dark is the default; light is in docs/light-theme.md.
- The window background itself is glass, as Raycast's is: one backdrop per window (`GlassBackdrop` in
  `Glass.swift`, painted by `Shell` in the main window). On macOS 26 it is the system's Liquid Glass
  (`NSGlassEffectView`), before it the dark window blur; either way black at 40% over it (`Look.pageTint`,
  Raycast's `--color-window-bg`). Pages paint no surface of their own (`plainSheet()` only hides the scroll
  background). Reduce Transparency makes the glass opaque and the smoke keeps it dark.
- Nothing on the window is a solid grey: Raycast's alpha ladder. White 5% for a surface or a row under the pointer
  (`Look.inkSurface`, `warmHoverRow`), white 10% for a control, the chosen row and the one line (`Look.inkTrack`,
  `warmTrack`, `warmAccentFill`, `inkHairline`). Only words, the one white button and a label over a chart are solid;
  macOS 15 fallbacks take the solid `Look.surface` and `Look.track`.
- Liquid Glass is also on what floats: the sidebar panel, the bar under a selected list, popovers, the command
  bar (`.glassEffect` on macOS 26, a solid fill and a hairline before). Lists, cards and content are never glass.
- Settings: the sidebar is one floating glass panel, as in macOS's own System Settings, and Back and Forward, every
  button and every dropdown are glass capsules. The cards under them stay fills, or the capsules would lie glass on glass.
- Judge glass from the screen, not from `screencapture -l`: a window capture leaves out the desktop behind the
  window, so it shows the glass as flat grey.
- Glass never lies on glass: inside a `bottomBar` the button is filled white (`PrimaryPillButton`), not glass.
- Navigation: no title bar, no toolbar. Only the traffic lights remain, inside the sidebar panel. The panel
  is System Settings' own component (`SettingsShell.swift`, shared with the Settings window): a search field
  over grouped rows, dragged wider or narrower at its right edge (its width remembered, double-click back to
  standard). Clean stands first alone, with its size on its row once known; then Storage (Folders, Duplicates,
  System Data, Developer), Apps (Uninstall, Updates, Install, Homebrew) and Mac (Status, Startup, Tidy Up,
  Tools). What the app asks of the person stands at the panel's foot: Disk Access Off while access is off, and
  Settings stays in the app menu (Command comma). Over the page, a
  header set as a macOS 26 toolbar: Back and Forward (the window's history), the page's own name right after them,
  always at the same place, and at the far edge the page's controls in one order: the lists that share the page,
  its actions, its search. Every control is a glass capsule of one height (`HeaderButtonStyle`): words in a capsule
  of their own, symbols that belong together in one (`HeaderGroup`). In a small window the search folds to its symbol.
  Tools (`ToolsView`) is a grid of tiles (`ToolTile`, on Status's card surface), one per tool, in two groups:
  Quick tools (Keep Screen On, Clean Screen, Hide Desktop Icons; a switch shows a green "On" or a quiet "Off")
  and More tools (Ask, Tidy Up, Startup, AI Tools where AI tools are installed, History). Each tile is a symbol,
  a name and one plain line; clicking it runs the tool, flips the switch or opens the page. The lists the
  sidebar does not carry keep their pills in the header's trailing edge: Clean's Results and Folders (`sectionTabs`).
  Lists sort by plain words at the right of their header (`SortHeader`): the order in force bold, the rest
  quiet. The keys stay: Command 1 to 5 for the sections, 6 to 8 for Ask, Tidy Up and Startup, Command Y for
  History, Command Shift [ and ] between a section's tabs, Command K for the command bar, Command F for a
  page's own search where it has one, else the sidebar's.
- Every screen sits in exactly one of the three containers in `Shell.swift`, and nothing else positions a page:
  `heroPage` (centred reading column: mascot or headline, one line, one capsule button), `listPage` (full width
  at the one side margin, an optional bottom bar in its slot) and `dashboardPage` (same margin, fills the rest).
  Sheets and the menu bar panel share `panel()` in `Cards.swift`. `LayoutTests.pagesSitInTheContainers` holds it.
- Keys, as everywhere in Raycast and Linear: Return presses the page's main button (never a removal that asks);
  Command R is every page's refresh (`RefreshButton` carries it); Command Z is every page's Undo; Command A
  ticks every tickable row on a checkbox list; Space presses the focused tick; Command Delete opens a list's
  Move to Trash or Uninstall (it still asks). Ask's New Chat is Command N. Command K opens the command bar:
  every section and page, every Tools tile, the app menu's rows, Scan, the Settings pages and Ask's slash commands, in plain
  words; unmatched words become a question waiting in Ask. It never removes, installs or updates (a test holds
  that), so it adds nothing to any screen and the one-button rule is untouched.
- The mascot is happy but never babyish: it always smiles, wide and shallow, over small slim eyes with one point
  of light. No big shiny eyes, second sparkles, steep eye lean, open grin or hopping (`theBuddySmilesLikeAGrownUp`).
  The measures are `MascotGeometry.eyeSize` and `.smile`; the website (`Mascot.astro`, `AppScreen.astro`), the app
  icon and the share image draw the same face, so change them together
  (the icon's layers, `fur.png`, `eyes.svg`, `smile.svg` and `lights.svg`, `AppIcon.png`, the favicons and the fur ball are pictures `design/mascot/export.sh` writes; `og.png` is redrawn by hand).
- Settings > General > Appearance also picks the window color (`WindowColor`, a wash over the page and the sidebar's glass;
  None is the default) and the app icon (`AppIconChoice`: the original, or the mascot winking on blue, orange or black).
  The color is `Design/WindowColor.swift` with its values in `Tokens.swift`; the icon is `Personal.swift`, its pictures in `Catalog/app-icons`, written by
  `design/mascot/alternates.sh`. The picked icon shows while LightMac runs; closed, macOS shows the app's own.
- The mascot is white and lives on the Clean hero and the app icon only (owner, 2026-12-24;
  `theMascotLivesOnTheHeroesOnly`; the Folders start page still has it until that page is rebuilt). It is
  calm: it breathes a little, turns slowly only while a scan runs, never follows the pointer and does nothing
  when clicked. Every other hero is a large number, a headline or a plain
  symbol. Ask shows a symbol over an empty chat and a spinner while an answer is written.
  Its face is one picture, here and on the website: open eyes and a quiet smile. It never blinks, shuts its eyes or
  grins wider (owner, 2026-12-29), and the face never slides over the fur.
- Type: every text style is a `Type` token (13 body, 11 secondary, one larger title). `DesignSystemTests`
  fails on a size or weight of a screen's own. Hover and selected states are white at 5 to 8 percent
  (`Look.inkTrack`), never a fill of colour.

## First run

Three screens over the whole window, once, for someone who never used LightMac here (`WelcomeModel.isDue`): what it
does, Try Undo, Full Disk Access. Someone who updates never sees them. What they must keep:

- No nav and no mascot; one button a screen, and a quiet link past the two that ask for something.
- Nothing is scanned behind them, by the window, the menu bar or the helper: macOS would ask for folders before the
  person knows why. The last button starts the scan (or Pick Your Apps on a new Mac).
- Try Undo moves a file LightMac made (`~/Library/Caches/LightMac`) through the real remover, guard and journal.
  Skip puts it back first. It stays in that cache folder: the guard moves nothing out of our support folder.
- The screen is saved, as macOS reopens LightMac after Full Disk Access is turned on.
- Screenshots: `CLM_DEMO=welcome`, `welcome-undo`, `welcome-trash`, `welcome-back`, `welcome-access` (with `CLM_FDA=off`).

## Install

A store front for Homebrew's apps: our picks, the categories, one shelf per collection with See All, a page per app,
and a search over Homebrew's whole list. What it must keep:

- Get installs one app and shows its progress in place. A second Get waits for the first: one install at a time.
- Nothing is chosen or installed without a press. The Select word beside the list controls (and the first run on a new Mac) chooses several.
- An app's page holds only what we or Homebrew know: a line, installs in the last 30 days, the price, the version, the
  oldest macOS, the category, the website, and the most installed apps like it. No ratings, reviews or screenshots, and
  no art that looks like another store's. A fact nobody has is left out, never guessed.
- The cask's own facts fill the info card in plain words: Updates itself or LightMac keeps it up to date, Downloads
  from (the download's host), and Homebrew's note after installing as one sentence when we know what it means. A
  warning shows only when true on this Mac (Needs Rosetta, Intel only, Apple silicon only). Homebrew's raw note and
  what the cask installs sit under Details. No long descriptions: Homebrew has only its one line.
- The four facts under the header sit together at the start with even gaps, never spread over the width. A price note
  beside a Get button stands on the line of the button's title (text baseline). An app made for the other chip keeps a
  greyed Get with "Not for this Mac" in the note's place, and a batch install leaves it out.
- Categories cover Homebrew's whole list (`Catalog/categories.json`), the most installed first. Each has its outline symbol
  and hue in `CategoryLook` (`StoreParts.swift`), at one weight.
- Icons are the installed app's own, then ours in `Catalog/icons`, then the app's first letter. In the Store an app with no
  icon anywhere shows the system's app picture instead (`AppIcons.store`), so every row there looks like an app.

`CLM_BREW=missing` and `CLM_BREW=fails` show the demo without Homebrew, and with installs that fail.

## Updates

One list, read top to bottom with no box around its rows (`FlatStack`); the sort words and the search sit at
the top right of its header row.
- **Updates Available**, with Update All in its head. Each row is icon, name, then "old → new" with the new version in
  the accent, then who it comes from (Homebrew, App Store, Updates itself) and one button. Apps that update themselves or
  come from the App Store have Open, not Update. Numbers count casks, so two copies of one app are one update. With only
  those apps behind, the head says "No updates here", never "up to date".
- **Command-line tools** never flood the list: one line, "49 command-line tools, including atuin, bat, gh and more ›",
  that opens their own list, and its own Update All. They are outdated formulae and casks with no app; a formula updates
  only when it is in the Cellar, so Update never installs a tool.
- **Installed Apps**: every other app, as version · size · last used · source, sorted by Name, Size, Last used (most
  recent first, never opened last) or Installed. "Active now", in green, when it is open. Only what is known.
- Not Checked last.

An open app is a normal state, not an error: "Open now" and a Quit and Update button, which asks once, quits the
app politely (never forced, up to ten seconds), updates it and opens it again. Update All leaves open apps and names
them over the list. Rows follow apps opening and quitting live.
A row says Waiting while queued and Updated when done; while Homebrew works on it, the ring alone says so (the
owner, 2026-12-20: the status line repeating the ring read as showing the download twice). Homebrew's own lines show
only under Show Details after a failure. Update on another row during a run adds that
app to the end of the run, one app at a time; a waiting app has Cancel. A row that installs or updates shows
`ProgressRing`: it fills with the download share Homebrew draws on a terminal (`brew fetch` runs on a pseudo-terminal
for this), turns when there is no total, and stops that one download on a click. Once Homebrew installs, the ring has
no stop: it must finish.

`CLM_UPDATES=none` shows the demo without apps that update themselves.

## Charts

Reference: Apple's Battery screen (2026-12-13 chart session). The sentence does the reading; the bars back it up.

- One sentence that already states the comparison.
- One accent number on the bar it belongs to, a quiet caption under it, a thin line down to that bar.
- Everything else gray. Only the bar the sentence is about gets color; history stays gray.
- No grid. At most three axis labels, on the right.
- A special state is a mark on the bar, not another legend entry.
- Stats under the chart: secondary label, then a large number, side by side.
- A chart appears only for measured numbers: Activity cards, an Ask reply, disk parts on System Data. No battery history until those samples exist.

## Writing a screen

```swift
Form {
    Section("Menu Bar") {
        Toggle("Open at login", isOn: $atLogin)          // a switch
        LabeledContent("Version") { Text("1.0") }         // a label and a value
        OpenRow(title: "System Data", value: "40 GB") {}  // opens a page; `LeaveRow` leaves the app
        Fold(isOpen: $open) {                             // has more rows under it, each an `UnderRow`
            UnderFile(name: "npm cache", path: path) { Tick(...) }
        } label: { label } tick: { Tick(...) } icon: { picture }
    } footer: {
        Text("A line under the card.")
    }
}
.cards()
.page("General") { RefreshButton { await model.load() } }
```

- `.cards()` is macOS's grouped form. It builds every row at once (5,000 rows take 5 seconds), so whatever can grow long
  is a `List` with the same rows that ends in `.table()`.
- A second `Text` in a label is the small grey line under it.
- `PrimaryButton` is the one filled button of a screen, and Return presses it. `RemoveButton` looks the same and asks
  about or confirms a removal: Return never presses it, and neither `RunButton`, which starts installs. `QuietButton` is Undo or Stop. Others are plain `Button`s. A title ends in `…` when it asks
  something first.
- Words read at WCAG AA on the surfaces they sit on (the black page and surface): 4.5:1, 7:1 when the Mac asks
  for more contrast, 3:1 for a symbol that means something (`ContrastTests` checks light and dark). Words take
  `Look.ink`, `Look.muted`, `Look.link`, `Look.warn` or `Look.bad`; never `.opacity`, `.tertiary` or
  `.quaternary`. `muted` is our own grey, picked to read on black. Colour never says something alone: a word or
  a symbol says it too.
- A chart's part means something, so it reads at 3:1 on the page and on the chart's track, and parts never touch: a
  3 pt gap of the page parts them (`StorageBar`, `storageBarPartsStandOut`).
- Every button shows its words, not only a symbol: a short verb a person knows ("Scan Again", "Copy", "Go to
  Latest"), the symbol beside it, `.help` for more. Page actions go through `.page(title) { actions }`, which shows
  their words at the top right, under the nav. A symbol alone only where Apple uses one: the window's three buttons,
  a search field's Clear, a sheet's close, and the menu bar item.
  `everyButtonShowsItsWords` holds this.
- A `ListedQuestion` names every path that would move. Given `ticked:`, its rows get checkboxes, a running total and
  Deselect All, and only the rows left selected reach the action. A row without a checkbox stays, and its note says why.
- A question about a removal, also one that only adds to what will go, is a `ConfirmSheet`: Esc cancels, Return does
  nothing. Never an `.alert`: macOS gives its first button to Return.
- What folds open shares columns with the row above (`FoldColumns`): ticks and sizes each have one edge, pictures are one
  size, and the pictures and words under the row step in by `FoldColumns.indent`. Lines start at the row's words.
  Under a tile (System Data) they step in by the tile's inset only, so pictures, words and sizes keep the tile's columns.
  In This Mac, where rows have no pictures, nothing steps in: a category's name is medium weight, its rows regular.
  No lines between the rows of one block. What cannot be left out has a dimmed tick; what stays has a grey lock in the
  tick's place, and says why beside it or in an `UnderNote`, with what to do.
- A folding row whose thing was just put in the Trash is a `GoneRow`: the same columns, an empty tick that cannot be
  used, the picture dimmed, "In the Trash" as its second line, the size at the size edge with Undo before it, and the
  chevron's room left empty. `aRemovedRowKeepsTheGridOfTheOthers` measures it against a `Fold`.
- `FileRow` for a file or folder: it brings Finder's picture of it and the right-click menu (Show in Finder, Copy
  Path). Under a row that folds open it is an `UnderFile`, its picture in the icon column. `FileIcon` alone is the
  picture, from the path's text alone (`FileIcons`): nothing at the path is read, so no link, network volume, iCloud
  item or app container is touched for a picture. Only an app straight inside /Applications, /System/Applications or
  ~/Applications shows its own icon; everything else the plain one of its kind.
- `AppIcons.of(path:token:name:)` is the only way to an app's icon: its own, then ours, then its first letter. A list of files
  and folders (Analyze, leftovers) shows an app with `FileIcon` instead, from its path alone.
- `Trend` and `Meter` share one box. A trend grows in from the right, and what is not known yet stays empty.
- `Waiting`, `Caution` and a grey `Text` are the loading, warning and empty rows.
- One loader, `Spinner`, wherever the length is not known (buttons, rows, tiles, toasts, Ask, `ProgressRing`): a faint
  ring and a quarter arc in the words' colour, one turn a second, still with Reduce Motion. No macOS `ProgressView()`
  spinner and no other loader. A page with nothing on it yet waits in its middle, the large spinner over the words:
  `PageWaiting` in `Shelves`, `.pageWaits(text)` on a `List` page. `SkeletonBar` and bars with a value stay.
- A list page that acts says once, at the top, in one muted sentence, what to do.
- `.plainSheet()` gives a window without the `Shell`, such as Report a Problem, the same surface as the others.
- `.bottomBar(shown:) {}` holds what acts on the whole page.
- Colour means something: a hue names a kind, white is the button to press, blue a tick that is on, orange and red are
  warnings (see Colour). Text is white and grey on black.
- Title case for pages, headings, buttons and the rows that name a page; sentence case for the
  rest. "Select", not "tick"; "click", not "press".
- One value of a few is a `Choice` row (its name left, the dropdown right) or a `Dropdown` alone, in a toolbar or a
  header. A click opens a card over it, as in the owner's picture: a row per value with its symbol and name, a check
  on the chosen one, a grey row under the pointer or the keys. Arrows, Return, Space, Esc, typing a name and a click
  outside work in it; VoiceOver hears a pop-up button with its name and value. A `Picker` or a `Menu` that chooses a value is not written on a screen (`everyDropdownIsTheDesignOne`);
  `Menu` stays for actions, such as More, and each one is named on that test's list of action menus.
- A button looks like its place, never like a screen's choice. In a row of any list it is the App Store's capsule
  (`RowActionStyle`): one size, one font, accent words, red for `.destructive`. The list sets it; a row of a screen's own
  calls `.rowActions()`. The page's one button is `PrimaryButton`, `RemoveButton` or `RunButton`, at most one a page. Links
  in a line or a header are `.inlineLink()`. The sidebar panel and the bottom bar carry the glass; inside them
  the button is filled white. `everyButtonTakesItsLookFromItsPlace` fails on a
  screen's own button style, size, tint, shape or font.
- `Footnote` under a section, `.pageSearch` for a search of the page (Command F).
- Motion is in `Motion.swift`, one of a few tokens: `Motion.quick` for small parts, `Motion.standard` for content,
  `Motion.settle` only for the Clean result. `.moves(with:)` animates what a result changes and nothing when the Mac
  asks for less motion; `.fades()` and `.settles()` keep a short fade then, because a fade moves nothing.
  `.settles()` for the end of some work: it fades in where the spinner was. A press
  answers at once (`.answersAtOnce(to:)`), and nothing moves on a reading that ticks while work runs.
  `everyMotionIsAToken` fails on a curve or a duration written outside `Motion.swift`.

## How the parts are built

So that a new look is an edit of one folder, every part keeps to these:

- **Two looks are two parts.** `OpenRow` and `LeaveRow`, not a row with a switch. A `Bool` on a part says what is going
  on (`busy`), never how it looks.
- **Parts have openings.** `HeroRow`, `AppCell`, `Fold` and `GaugeRow` take any content, so a screen fills them and a
  redesign moves them around.
- **The container tells what is in it.** `AppButton` is a capsule in an `AppCell` and a large button in an `AppHeader`;
  a `GaugeRow` is one line inside `.panel()`; buttons are filled inside `.bottomBar`. Screens never pass this along.
- **Screens hold no look.** They use `.detail()` and `.fine()` for lesser words, `UnderRow` for rows under a row,
  `.column(_:)` for numbers in a table.

To try a new look: change `Design/`, open the gallery, then walk the screens with `CLM_DEMO`.

`DesignSystemTests` fails when a part gets a switch for its look, and when a screen brings its own color, font, size, gap,
corner, style or Return key. Add the missing part to
`Design/` instead, and a sample of it to `Gallery.swift`.

## Spacing

One 4 pt grid. A space is named by the relationship it shows (Gestalt proximity), never by its size, so a
redesign changes a tier and every pair of things that belong that closely moves together.

| Tier | pt | Between |
| --- | --- | --- |
| `Space.line` | 4 | lines of one thing: a name and its line under it, rows of one list |
| `Space.pair` | 8 | a thing and what names it: a symbol and its word, a control and its caption |
| `Space.item` | 12 | siblings in one group: a row's parts, buttons side by side, grid tiles |
| `Space.group` | 16 | inside an enclosure (card, row band, header gap); groups of one section |
| `Space.section` | 24 | sections of a page; inside a sheet; the window margin |
| `Space.region` | 32 | a page's regions: a hero and its rows |
| `Space.lead` | 40 | over a page's lead: nav to window top, hero to header |

Nesting: a container's inset is at least the largest space inside it and at most the space around it. A fill or
an edge groups on its own (common region), so filled cards may sit an `item` apart. Sizes (a pill's height, an
icon) are measured values and are not spaces. `SpacingTests` fails on a space off the grid or a number of
its own anywhere in `Sources/ClmApp`, Design included.
