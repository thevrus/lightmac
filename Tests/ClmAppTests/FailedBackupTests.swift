// Failed Time Machine backups on a temp folder standing in for a backup disk. Report only: nothing is removed.
import Foundation
import Testing

@testable import ClmApp

private func folder(_ path: String, daysOld: Double) {
    try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    let t = Date().addingTimeInterval(-daysOld * 86_400)
    try! FileManager.default.setAttributes([.modificationDate: t], ofItemAtPath: path)
}

@Test func aFailedBackupTwoDaysOldIsReportedAndAFreshOneIsNot() throws {
    let disk = NSTemporaryDirectory() + "clm-tm-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: disk) }
    folder(disk + "/2026-12-01-101010.inprogress", daysOld: 9)  // APFS: right on the disk
    folder(disk + "/Backups.backupdb/Mac/2026-11-20-090000.inProgress", daysOld: 20)  // HFS: inside backupdb
    folder(disk + "/2026-12-11-080000.inprogress", daysOld: 0.1)  // may still be running
    folder(disk + "/2026-12-02-101010", daysOld: 9)  // a finished backup
    let found = FailedBackup.find(disks: [("Backup Disk", disk)], now: Date()) { _ in 12_000_000_000 }
    #expect(
        found.map { ($0.path as NSString).lastPathComponent }.sorted() == ["2026-11-20-090000.inProgress", "2026-12-01-101010.inprogress"])
    #expect(found.first?.line == "A failed backup holds \(UInt64(12_000_000_000).bytesText) on Backup Disk")
    #expect(FileManager.default.fileExists(atPath: disk + "/2026-12-01-101010.inprogress"), "never removed")
}

@Test func timeMachineDisksComeFromTmutilAndSkipNetworkOnes() {
    let plist = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Destinations</key><array>
        <dict><key>Name</key><string>Backup Disk</string><key>Kind</key><string>Local</string><key>MountPoint</key><string>/Volumes/Backup Disk</string></dict>
        <dict><key>Name</key><string>NAS</string><key>Kind</key><string>Network</string><key>MountPoint</key><string>/Volumes/NAS</string></dict>
        <dict><key>Name</key><string>Unplugged</string><key>Kind</key><string>Local</string></dict>
        </array></dict></plist>
        """
    #expect(FailedBackup.disks(plist: plist).map(\.mount) == ["/Volumes/Backup Disk"])
    #expect(FailedBackup.disks(plist: "<plist><dict/></plist>").isEmpty)
}

@MainActor @Test func optimizeListsFailedBackupsWithoutAButton() async {
    var services = Services.fakes
    services.maintenance.failedBackups = { [FailedBackup(path: "/Volumes/B/x.inprogress", disk: "B", bytes: nil)] }
    let app = AppModel(services: services)
    await app.optimize.readFailedBackups()
    #expect(app.optimize.failedBackups.map(\.line) == ["A failed backup is on B"])
}
