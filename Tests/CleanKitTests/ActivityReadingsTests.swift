import Foundation
import Testing

@testable import CleanKit

@Test func nettopLinesGiveBytesPerProcessEvenWithDotsInTheName() {
    let text = """
        ,bytes_in,bytes_out,
        kernel_task.0,35404386,0,
        com.apple.WebKit.Networking.812,1000,200,
        broken line
        Google Chrome H.4410,5000,700,
        """
    let bytes = NettopParser.parse(text)
    #expect(bytes[0] == Traffic(down: 35_404_386, up: 0))
    #expect(bytes[812] == Traffic(down: 1000, up: 200))
    #expect(bytes[4410] == Traffic(down: 5000, up: 700))
    #expect(bytes.count == 3)
}

@Test func networkRatesNeedTwoReadingsAndSkipCountersThatWentBack() {
    let a: [Int32: Traffic] = [1: Traffic(down: 100, up: 10), 2: Traffic(down: 900, up: 0)]
    let b: [Int32: Traffic] = [1: Traffic(down: 600, up: 60), 2: Traffic(down: 50, up: 0), 3: Traffic(down: 10, up: 10)]
    let r = NettopParser.rates(from: a, to: b, seconds: 5)
    #expect(r[1]?.down == 100)
    #expect(r[1]?.up == 10)
    #expect(r[2] == nil, "a reused process number starts over")
    #expect(r[3] == nil, "new since the last reading")
    #expect(NettopParser.rates(from: a, to: b, seconds: 0).isEmpty)
}

@Test func topThreadsColumnIsRead() {
    let text = """
        PID    %CPU MEM   POWER #TH    COMMAND
        99911  12.5 13M   3.1   24/2   Google Chrome He
        99416  0.0  10M   0.0   2      automationmode-w
        """
    let rows = TopParser.parse(text).rows
    #expect(rows.map(\.threads) == [24, 2])
    #expect(rows[0].command == "Google Chrome He")
}

@Test func helpersCountUnderTheirAppAndOrphanXPCUnderTheResponsibleApp() {
    let chrome = "/Applications/Google Chrome.app"
    let paths: [Int32: String] = [
        10: chrome + "/Contents/MacOS/Google Chrome",
        11: chrome + "/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/x",
        20: "/Applications/Safari.app/Contents/MacOS/Safari",
        21: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/wc",
        30: "/System/Library/CoreServices/WindowServer",
    ]
    func row(_ pid: Int32, _ cpu: Double, _ mem: UInt64, _ command: String = "x") -> TopRow {
        TopRow(pid: pid, cpu: cpu, memoryBytes: mem, power: cpu / 10, command: command, threads: 4)
    }
    let rows = [row(10, 20, 100), row(11, 30, 300), row(20, 5, 50), row(21, 15, 150), row(30, 8, 80), row(40, 50, 1, "top")]
    let grouped = ActivityGroups.group(
        rows, network: [11: (down: 1000, up: 10)], gpu: [30: 0.4, 10: 0.7, 11: 0.6], path: { paths[$0] },
        responsible: { $0 == 21 ? 20 : $0 })
    let apps = Dictionary(uniqueKeysWithValues: grouped.apps.map { ($0.name, $0) })
    #expect(grouped.apps.map(\.name) == ["Google Chrome", "Safari", "WindowServer"], "top itself is left out")
    #expect(apps["Google Chrome"]?.pids == [10, 11])
    #expect(apps["Google Chrome"]?.cpu == 50)
    #expect(apps["Google Chrome"]?.memoryBytes == 400)
    #expect(apps["Google Chrome"]?.threads == 8)
    #expect(apps["Google Chrome"]?.downPerSecond == 1000)
    #expect(apps["Google Chrome"]?.gpu == 1, "a share of the GPU never passes all of it")
    #expect(apps["Safari"]?.pids == [20, 21], "WebKit's process counts under the app responsible for it")
    #expect(apps["Safari"]?.bundle == "/Applications/Safari.app")
    #expect(apps["Safari"]?.network == 0, "measured, and nothing sent")
    #expect(apps["WindowServer"]?.isMacOS == true)
    #expect(apps["Google Chrome"]?.isMacOS == false)
    #expect(grouped.processes.first { $0.pid == 21 }?.app == "Safari")
}

@Test func withoutASecondReadingNetworkAndGPUAreUnknownNotZero() {
    let grouped = ActivityGroups.group(
        [TopRow(pid: 1, cpu: 1, memoryBytes: 1, power: nil, command: "a")], network: nil, gpu: nil, path: { _ in nil },
        responsible: { $0 })
    #expect(grouped.apps[0].network == nil)
    #expect(grouped.apps[0].gpu == nil)
    #expect(grouped.apps[0].energy == nil)
}

@Test func gpuClientsAreReadFromTheRegistryProperties() {
    let client = GPUClients.parseClient([
        "IOUserClientCreator": "pid 423, WindowServer",
        "AppUsage": [["accumulatedGPUTime": NSNumber(value: 100)], ["accumulatedGPUTime": NSNumber(value: 50)], ["API": "Metal"]],
    ])
    #expect(client == GPUClients.Client(pid: 423, name: "WindowServer", gpuTime: 150, queues: 2))
    #expect(GPUClients.parseClient(["IOUserClientCreator": "kernel", "AppUsage": []]) == nil)
    #expect(GPUClients.parseClient(["IOUserClientCreator": "pid 9, x"]) == nil)
}

@Test func gpuShareIsTheTimeUsedOverTheTimePassed() {
    var usage = GPUClients.Usage()
    let second: UInt64 = 1_000_000_000
    let a = [UInt64(1): GPUClients.Client(pid: 7, name: "a", gpuTime: 0, queues: 1)]
    #expect(usage.sample(a, at: 10 * second, interval: 5) == nil, "the first reading has nothing to compare with")
    let b = [UInt64(1): GPUClients.Client(pid: 7, name: "a", gpuTime: 2 * second, queues: 1)]
    #expect(usage.sample(b, at: 14 * second, interval: 5) == [7: 0.5])
    let late = [UInt64(1): GPUClients.Client(pid: 7, name: "a", gpuTime: 3 * second, queues: 1)]
    #expect(usage.sample(late, at: 100 * second, interval: 5) == nil, "too long ago to be a share of now")
}

@Test func gpuTotalReadsEitherKey() {
    #expect(GPUTotal.busy(["Device Utilization %": NSNumber(value: 40)]) == 0.4)
    #expect(GPUTotal.busy(["GPU Activity(%)": NSNumber(value: 12)]) == 0.12)
    #expect(GPUTotal.busy([:]) == nil)
}

@Test func accessoryBatteriesNeedANameAndACharge() {
    #expect(
        AccessoryBatteries.parse(["Product": "Magic Keyboard", "BatteryPercent": NSNumber(value: 80)])
            == AccessoryBattery(name: "Magic Keyboard", percent: 80))
    #expect(AccessoryBatteries.parse(["Product": "Magic Mouse"]) == nil)
    #expect(AccessoryBatteries.parse(["BatteryPercent": NSNumber(value: 50)]) == nil)
    #expect(AccessoryBatteries.parse(["Product": "x", "BatteryPercent": NSNumber(value: 140)]) == nil)
}

@Test func aReadingThatARestartOverlapsIsDroppedAndKeepsNoCounters() {
    let top = """
        PID    %CPU MEM   POWER #TH    COMMAND
        99911  12.5 13M   3.1   24/2   Google Chrome He
        """
    let sampler = Locked<ActivitySampler?>(nil)
    let resetDuringRun = Locked(true)
    let made = ActivitySampler(
        runner: CommandRunner { argv, _ in
            if argv.first == "/usr/bin/nettop" { return CommandResult(status: 0, output: ",bytes_in,bytes_out,\nx.99911,100,10,\n") }
            // The screen closes and opens again while this reading still runs.
            if resetDuringRun.get { sampler.get?.reset() }
            return CommandResult(status: 0, output: top)
        })
    sampler.set(made)
    #expect(made.sample() == nil, "a reading from before the restart is dropped")
    resetDuringRun.set(false)
    let next = made.sample()
    #expect(next != nil)
    #expect(next?.networkMeasured == false, "no counters were kept from the dropped reading")
}

/// Several `node`s the person runs share one row, and none of them is called part of macOS.
@Test func sameNameProcessesTheUserRunsShareOneRow() {
    let rows = [10, 11, 12].map { TopRow(pid: $0, cpu: 1, memoryBytes: 100, power: 1, command: "node", threads: 2) }
    let grouped = ActivityGroups.group(
        rows, network: nil, gpu: nil, path: { _ in "/opt/homebrew/bin/node" }, responsible: { $0 })
    #expect(grouped.apps.map(\.name) == ["node"])
    #expect(grouped.apps.first?.pids == [10, 11, 12])
    #expect(grouped.apps.first?.memoryBytes == 300)
    #expect(grouped.apps.first?.isMacOS == false)
}
