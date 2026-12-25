# Light theme

Status (2026-12-18): built the way macOS draws light and switchable in Settings > General (System, Light, Dark;
default Dark). `Appearance.apply()` (`Sources/ClmApp/SettingsView.swift`) applies the choice; demo runs can still force it: `CLM_DEMO=<step>
CLM_APPEARANCE=light`, or `CLM_LOOK=<steps>`, which shoots every step in light and dark.

## The look

macOS's own light, not an inverted dark theme. All of it is tokens in `Sources/ClmApp/Design/Tokens.swift`; dark
values are unchanged.

| Role | Light | Dark (unchanged) |
| --- | --- | --- |
| Page (`black`, `pageTint` over the glass at 0.88) | #F5F5F7 | near-black, tint 0.40 |
| Ink (`white`, `warmPrimary`, `accent`) | #1D1D1F | white |
| Secondary words (`grey`) | #6E6E73 | #A9A9AE |
| Cards, small surfaces (`cardFill`, `inkSurface`: `lift()`) | white at 0.72: lighter than the page | white at 0.05 |
| Tracks, hover, hairline (`fg(_:light:)`) | ink at 4-12 % | white at 5-16 % |
| Chosen pill (`navChosen`, `onNavChosen`) | white segment, ink words, `chosenShadow` 1.5 pt from above | white pill, black words, no shadow |
| Primary button (`primaryFill`, `onPrimary`) | ink capsule, white words | white capsule, black words |

Depth in light comes from tone (white surfaces over a pale page) and one tight shadow under a chosen segment; no
other shadows, no borders added. The window's blur and Liquid Glass (`Glass.swift`) follow the app's appearance.
The mascot stays white with dark eyes in both; it reads on the light page.

The disabled primary is Apple's grey fill with grey words (3:1), the Space map's tiles are pale hues (`Hue.map`) with ink words, and `ContrastTests.themeWordsRead` measures every theme pair in light
and dark.

Checked by window capture in light: Home, Clean > Optional, Status, the More menu, Apps (Uninstall, Updates, Install),
Space. Reviewed (Fable, read-only): dark identical, no white-on-white pairs.

## Left, in order

1. Window glass on a real desktop: `screencapture -l` leaves the desktop out. Look at it on screen over a bright and
   a dark wallpaper; over a dark one, check `grey` text still clears 4.5:1 and raise `pageTint`'s light alpha if not.
2. Status chart tones and `statusLabelTone` already have light stops; confirm them over a real desktop.
3. Not yet seen in light: Settings, the question sheets, Ask with a chat, the menu bar panel, History.
4. Done: it is switchable in Settings > General (System, Light, Dark), default Dark so existing installs look unchanged. Make Light the default only after items 1-3.
