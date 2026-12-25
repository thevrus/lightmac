import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

/// A booted simulator had no file open in its assets folder (iOS 27, 2026-12-22): anything it uses holds the whole device.
@Test func aRunningSimulatorHoldsAllOfItsDeviceAndNoOther() {
    let devices = "/users/x/library/developer/coresimulator/devices"
    let open = OpenFiles(held: [(devices + "/aa/data/library/caches/db", "accountsd")])
    #expect(open.holder(of: devices + "/aa/data/private/var/mobileasset/assetsv2") == "accountsd")
    #expect(open.holder(of: devices + "/aa") == "accountsd")
    #expect(open.holder(of: devices + "/aab/data/var/db/uuidtext") == nil)
    #expect(open.holder(of: devices) == "accountsd")
    #expect(open.holder(of: "/users/x/library/caches/y") == nil)
}

/// Its system data is `hot` or `warm` on its own; a picked simulator takes it along, and a device not picked stays.
@Test func aSimulatorPickedByHandGoesWholeWithItsSystemData() throws {
    let home = try #require(Paths.real(NSTemporaryDirectory())) + "/clm-sim-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: home) }
    let device = home + "/Library/Developer/CoreSimulator/Devices/AA", leaf = device + "/data/Library/Caches"
    try FileManager.default.createDirectory(atPath: leaf, withIntermediateDirectories: true)
    try Data(count: 5000).write(to: URL(fileURLWithPath: leaf + "/x"))
    func item(_ path: String, _ rule: String, _ tier: Tier) -> Item {
        Item(
            path: path, rule: rule, name: "n", group: "", bucket: "xcode", cost: .redownload, tier: tier, reasons: [], rebuild: nil,
            measure: Walker.measure(path))
    }
    for tier in [Tier.hot, .warm] {
        let whole = item(device, "simulator.devices", .review), inner = item(leaf, "clmfm.simulator.system-data", tier)
        let remover = TrashRemover(
            guardian: RemovalGuard(home: home, allowed: [], openFiles: { _ in OpenFiles(held: []) }, git: .none),
            mover: FolderTrash(folder: home + "/.Trash"))
        #expect(remover.plan([whole, inner], maxTier: .idle, picked: [device]).items.isEmpty)
        let along = Item.partsGoing(with: [whole], in: [whole, inner])
        #expect(remover.plan([whole, inner], maxTier: .idle, picked: along.union([device])).items.map(\.path) == [device])
    }
}
