import AppKit
import SwiftUI

/// This Mac: how long you have used it, then one row per category (battery, storage, protection, the Mac itself) that
/// opens to its details. Part of the Status dashboard. Nothing here changes anything. Rows are System Settings rows:
/// label and detail leading, value trailing in one column, a hairline between categories.
struct ThisMacGroup: View {
    @Environment(AppModel.self) private var app
    @State private var copied = false
    /// The categories open now. All start closed: the closed rows already say what is wrong.
    @State private var open = ThisMacGroup.openAtStart

    var body: some View {
        let model = app.mac
        VStack(alignment: .leading, spacing: 0) {
            if let headline = model.headline {
                VStack(alignment: .leading, spacing: Space.line) {
                    Text(headline).font(Type.macHero).foregroundStyle(Look.ink)
                    if let since = model.since {
                        Text(since).detail()
                    }
                }
            } else if model.snapshot == nil {
                Waiting("Reading this Mac")
            }
            if model.snapshot != nil {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.groups.enumerated()), id: \.element.id) { index, group in
                        if index > 0 { MacHairline() }
                        MacFold(title: group.title, summary: summary(group), isOpen: isOpen(group.id)) {
                            groupRows(group, model)
                        }
                    }
                    cleanedRow
                }
                .padding(.top, Space.item)
            }
        }
        // A reading takes the place of its spinner in one fade, keyed on that alone: nothing moves while it arrives.
        .moves(with: model.snapshot == nil)
        .task {
            if model.snapshot == nil { await model.load() }
            if app.history.records.isEmpty { await app.history.refresh() }
            await app.battery.tick()
        }
    }

    /// `CLM_DETAILS=mac` opens every category, for a picture of them.
    private static var openAtStart: Set<MacGroup.Kind> {
        ProcessInfo.processInfo.environment["CLM_DETAILS"] == "mac" ? [.battery, .storage, .safety, .about] : []
    }

    private func isOpen(_ kind: MacGroup.Kind) -> Binding<Bool> {
        Binding(get: { open.contains(kind) }, set: { if $0 { open.insert(kind) } else { open.remove(kind) } })
    }

    private func summary(_ group: MacGroup) -> String {
        group.id == .battery ? group.summary(charger: app.battery.chargerTrouble) : group.summary
    }

    /// What a category opens to: one block with no lines in it, as under every row that folds.
    @ViewBuilder private func groupRows(_ group: MacGroup, _ model: MyMacModel) -> some View {
        if group.id == .about {
            if let identity = model.identity { identityRow(identity) }
            MacRow(label: "Serial number") { serialValue(model) }
        }
        ForEach(group.facts) { row in
            if let url = row.settings {
                MacRow(label: row.label, detail: row.note, detailLines: detailLines(group)) { offValue(row, url) }
            } else {
                MacRow(label: row.label, detail: row.note, help: row.help, detailLines: detailLines(group), value: row.value)
            }
        }
        if group.id == .battery { batteryRows(app.battery) }
        if group.id == .about, let url = model.coverageURL { coverageRow(url) }
    }

    /// A protection's sentence is read, not cut short: it may take a second line.
    private func detailLines(_ group: MacGroup) -> Int { group.id == .safety ? 2 : 1 }

    /// Off, and the way to the page that turns it on. The page is macOS's own; the person makes the change there.
    private func offValue(_ row: MacFact, _ url: URL) -> some View {
        HStack(spacing: Space.pair) {
            Text(row.value).font(Type.body).foregroundStyle(Look.ink)
            Button(L10n.t("Open Settings"), systemImage: "arrow.up.right") { app.openURL(url) }
                .rowActions()
                .accessibilityLabel(L10n.t("Open Settings for %@", row.label))
        }
    }

    private func identityRow(_ identity: String) -> some View {
        MacRow(label: identity) {
            Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                copy(identity)
            }
            .rowActions()
            .accessibilityLabel(copied ? "Copied" : "Copy this Mac’s details")
            .help(copied ? "Copied" : "Copies the model, chip, memory and macOS version")
        }
        .help(identity)
    }

    /// Never folded: it is one number, and the one worth sharing.
    @ViewBuilder private var cleanedRow: some View {
        let total = LifetimeTotal(app.history.records)
        if total.shown {
            MacHairline()
            MacRow(label: "Cleaned by LightMac", detail: total.note, font: Type.point) {
                HStack(spacing: Space.pair) {
                    Text(total.bytes.bytesText).font(Type.body.monospacedDigit()).foregroundStyle(Look.ink)
                    ShareLink(item: total.shareText) { Image(systemName: "square.and.arrow.up") }
                        .rowActions()
                        .accessibilityLabel("Share")
                        .help("Shares the total only, never a file or app name")
                }
            }
        }
    }

    /// Whether the charger and cable are enough, which apps used the battery since it was unplugged, what keeps the Mac
    /// awake, and Low Power Mode. Each shows only when it has something to say; the two buttons only turn off LightMac's
    /// own Keep Awake or open Battery settings.
    @ViewBuilder private func batteryRows(_ b: BatteryModel) -> some View {
        if let row = b.chargerRow {
            MacRow(label: row.label, detail: row.note, value: row.value)
        }
        if let row = b.useRow {
            MacRow(label: row.label, detail: row.note, value: row.value)
        }
        if let row = b.awakeRow {
            if b.awakeBlocker?.isSelf == true {
                MacRow(label: row.label, detail: row.note) {
                    Button("Turn Off", systemImage: "moon") {
                        KeepAwake.shared.toggle()
                        Task { await b.tick() }
                    }
                    .rowActions()
                    .help("Lets your Mac sleep again")
                }
            } else {
                MacRow(label: row.label, detail: row.note, value: row.value)
            }
        }
        if let row = b.lowPowerRow {
            if b.lowPowerMode {
                MacRow(label: row.label, detail: row.note, value: row.value)
            } else {
                MacRow(label: row.label, detail: row.note) {
                    Button("Battery Settings", systemImage: "arrow.up.right") { app.openURL(BatteryModel.settingsURL) }
                        .rowActions()
                        .help("Opens Battery in System Settings, where Low Power Mode is turned on")
                }
            }
        }
    }

    private func copy(_ identity: String) {
        Pasteboard.copy(identity)
        copied = true
    }

    /// The serial, masked until asked: the value trails, the eye beside it shows or hides it.
    @ViewBuilder private func serialValue(_ model: MyMacModel) -> some View {
        if let serial = model.serial {
            HStack(spacing: Space.pair) {
                Text(serial).font(Type.body).foregroundStyle(Look.ink).monospaced().lineLimit(1)
                Button("Hide", systemImage: "eye.slash") { model.hideSerial() }
                    .rowActions()
                    .accessibilityLabel("Hide serial number")
            }
        } else if model.serialMissing {
            Text("Not available").font(Type.body).foregroundStyle(Look.muted)
                .help("macOS did not give it")
        } else {
            HStack(spacing: Space.pair) {
                Text("\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}")
                    .font(Type.body).foregroundStyle(Look.muted).accessibilityHidden(true)
                Button("Show", systemImage: "eye") { model.showSerial() }
                    .rowActions()
                    .accessibilityLabel("Show serial number")
                    .help("Read only now, shown only here. Never saved or sent.")
            }
        }
    }

    /// Leaves for Apple's coverage page: the arrow trails in the value column.
    private func coverageRow(_ url: URL) -> some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: Space.item) {
                Text("Check coverage at Apple").font(Type.body).foregroundStyle(Look.ink).lineLimit(1)
                Spacer(minLength: Space.item)
                Image(systemName: "arrow.up.right").font(Type.mark).foregroundStyle(Look.muted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Look.macRowHeight)
            .contentShape(Rectangle())
        }
        .bare()
        .help("Opens Apple’s coverage page in your browser.")
    }
}

/// One This Mac row: label (and one detail line) leading, value trailing at the card's edge.
private struct MacRow<Value: View>: View {
    var label: String
    var detail: String?
    var help: String?
    var detailLines = 1
    /// A row beside the categories, not in one, has their weight.
    var font = Type.body
    @ViewBuilder var value: () -> Value

    var body: some View {
        HStack(alignment: .center, spacing: Space.item) {
            VStack(alignment: .leading, spacing: Space.line) {
                Text(label).font(font).foregroundStyle(Look.ink).lineLimit(1)
                if let detail {
                    Text(detail).detail()
                        .lineLimit(detailLines).truncationMode(.tail).fixedSize(horizontal: false, vertical: detailLines > 1)
                        .help(help ?? detail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            value()
        }
        .frame(minHeight: detail == nil ? Look.macRowHeight : Look.macRowDetailedHeight)
    }
}

extension MacRow where Value == Text {
    init(label: String, detail: String? = nil, help: String? = nil, detailLines: Int = 1, value: String) {
        self.init(label: label, detail: detail, help: help, detailLines: detailLines) {
            Text(value).font(Type.body.monospacedDigit()).foregroundStyle(Look.ink)
        }
    }
}

/// One category: its name, its short answer and a chevron; the whole row opens it. What it opens starts
/// at its name's edge, told apart by the name's weight, and its values end where the answer does, before the chevron.
private struct MacFold<Content: View>: View {
    var title: String
    var summary: String
    @Binding var isOpen: Bool
    @ViewBuilder var content: () -> Content
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: Space.pair) {
                    Text(title).font(Type.point).foregroundStyle(Look.ink).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: Space.item)
                    Text(summary).font(Type.body.monospacedDigit()).foregroundStyle(Look.muted).lineLimit(1).help(summary)
                    Mark("chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .frame(minHeight: Look.macFoldHeight)
            }
            .rowButton()
            // The band reaches past the words, so they keep the card's edge.
            .background {
                RoundedRectangle(cornerRadius: Look.rowRadius, style: .continuous)
                    .fill(hovering ? Look.warmHoverRow : .clear)
                    .padding(.horizontal, -Space.pair)
            }
            .onHover { hovering = $0 }
            .accessibilityValue("\(summary), \(isOpen ? "expanded" : "collapsed")")
            if isOpen {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.trailing, Look.mark + Space.pair)
                    .padding(.bottom, Space.pair)
                    .transition(.opacity)
            }
        }
        .moves(with: isOpen, Motion.quick)
    }
}

/// The hairline between two categories.
private struct MacHairline: View {
    var body: some View {
        Rectangle().fill(Look.inkHairline).frame(height: Look.macHairline).accessibilityHidden(true)
    }
}
