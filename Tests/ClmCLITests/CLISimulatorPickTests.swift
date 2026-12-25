import Darwin
import Foundation
import Testing

@testable import CleanKit

/// A picked simulator goes whole. When it has to stay, the system data in it was never asked for and stays too.
@Test func aPickedSimulatorGoesWithItsSystemDataOrNotAtAll() throws {
    let f = try CLIFixture()
    defer { f.remove() }
    let id = "0F0F0F0F-1111-2222-3333-444444444444"
    let device = f.home.appendingPathComponent("Library/Developer/CoreSimulator/Devices/\(id)")
    let own = device.appendingPathComponent("data/Containers/app"), caches = device.appendingPathComponent("data/Library/Caches")
    for dir in [own, caches] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(count: 2 << 20).write(to: dir.appendingPathComponent("x"))
    }
    let plist: [String: Any] = ["UDID": id, "name": "Phone", "runtime": "com.apple.CoreSimulator.SimRuntime.iOS-27-0", "state": 1]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: device.appendingPathComponent("device.plist"))
    let pick = ["clean", "--dry-run", "--json", "--pick", device.path]
    let whole = try f.run(pick).paths("items")
    #expect(whole.contains(device.path) && !whole.contains(caches.path), "the device goes, its data counted once")

    // The remover refuses a device it cannot read all of.
    chmod(own.path, 0)
    let unread = try f.run(pick)
    chmod(own.path, 0o755)
    #expect(unread.paths("refused").contains(device.path))
    #expect(!unread.paths("items").contains { $0.hasPrefix(device.path) }, "\(unread.out)")

    try IgnoreList(paths: [own.path]).save(home: f.home.path)
    let held = try f.run(pick).paths("items")
    #expect(!held.contains { $0.hasPrefix(device.path) }, "\(held)")
}
