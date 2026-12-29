import CleanKit
import Foundation

enum FakeMetrics {
    static func sample(now: Date = Date()) -> LiveMetrics {
        var m = LiveMetrics(takenAt: now)
        // Moves a little with the clock so the small charts have a shape.
        let t = now.timeIntervalSince1970
        m.cpu = 0.30 + 0.08 * sin(t / 3) + 0.05 * sin(t / 1.3)
        m.perCore = (0..<14).map { i in max(0.02, min(0.9, m.cpu! + 0.25 * sin(t / 2 + Double(i) * 1.7) + (i < 4 ? -0.05 : 0.08))) }
        m.efficiencyCores = 4
        m.diskReadPerSecond = 2_100_000 + 900_000 * abs(sin(t / 4))
        m.diskWritePerSecond = 640 + 400 * abs(sin(t / 3))
        m.adapterWatts = 24 + 6 * sin(t / 5)
        m.load1 = 4.6
        m.load5 = 4.1
        m.load15 = 3.8
        m.cores = 14
        m.cpuCelsius = 47
        m.gpu = max(0.02, min(0.9, 0.30 + 0.16 * sin(t / 3) + 0.08 * sin(t / 1.1)))
        m.gpuCores = 20
        m.gpuCelsius = 44
        m.memoryTotal = 32 << 30
        m.memoryUsed = UInt64(Double(23 << 30) + 3_000_000_000 * sin(t / 7))
        m.swapUsed = 4_300_000
        m.memoryWired = 3_760_000_000
        m.memoryCompressed = 2_200_000_000
        m.memoryApp = m.memoryUsed.map { $0 - 5_960_000_000 }
        m.memoryPressure = 0.28
        m.pressure = .normal
        m.diskFree = 76_000_000_000
        m.diskTotal = 994_700_000_000
        m.downPerSecond = 780_000 + 80_000 * sin(t / 5)
        m.upPerSecond = 990_000 + 10_000 * sin(t / 6)
        m.network = "Wi-Fi"
        var link = NetworkLink()
        link.ipv4 = "192.168.1.24"
        link.proxy = "Direct"
        link.rssi = -48
        link.standard = "Wi-Fi 6"
        link.band = "5 GHz"
        link.rateMbps = 864
        m.link = link
        m.fans = [LiveMetrics.Fan(rpm: 0, max: 6_550)]
        m.heat = .nominal
        var battery = FakeMacHealth.sample(now: now).battery
        battery?.chargePercent = 92 + Int(8 * (0.5 + 0.5 * sin(t / 9)))
        m.battery = battery
        m.uptime = 3 * 86_400 + 4 * 3600
        return m
    }
}

enum FakeFolders {
    static var biggest: BiggestFilesReport {
        func file(_ path: String, _ gb: Double, _ opened: BigFile.Opened, movable: Bool = true) -> BigFile {
            BigFile(
                path: Paths.home + "/" + path, bytes: UInt64(gb * 1e9), modified: Date(timeIntervalSinceNow: -90 * 86_400), opened: opened,
                movable: movable)
        }
        func ago(_ days: Double) -> BigFile.Opened { .at(Date(timeIntervalSinceNow: -days * 86_400)) }
        return BiggestFilesReport(files: [
            file("Movies/Holiday 2024/raw.mov", 18.2, ago(420), movable: false),
            file("Downloads/ubuntu-24.04-desktop-arm64.iso", 5.9, .never(arrived: nil)),
            file("Downloads/Screen Recording.mov", 3.4, ago(35)),
            file("old-backup.zip", 1.9, .unknown),
            file("Documents/thesis/interviews.wav", 0.7, ago(210), movable: false),
        ])
    }

    static let map: @Sendable (String, @escaping @Sendable ([FolderEntry]) -> Void) async -> Bool = { folder, batch in
        let sizes: [(String, Double)] = [
            ("Library", 130.9), ("Virtual Machines", 68.7), ("Developer", 57.5), (".ollama", 46.2), ("Downloads", 39.2), ("Movies", 26.3),
            (".gradle", 12.8), ("Documents", 10.4), ("Pictures", 8.8), ("Desktop", 6.3), (".rustup", 4.8), (".npm", 4.4), ("Music", 4.0),
            (".cache", 2.1), ("old-backup.zip", 1.9), (".config", 0.2),
        ]
        batch(
            sizes.map {
                FolderEntry(path: folder + "/" + $0.0, name: $0.0, isFolder: !$0.0.hasSuffix(".zip"), bytes: UInt64($0.1 * 1e9))
            })
        return true
    }
}
