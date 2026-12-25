// Ported from exelban/stats Modules/GPU/reader.swift (MIT)
// Copyright (c) 2019 Serhiy Mytrovtsiy. https://github.com/exelban/stats, commit 50be437367a836dfab63221f896a4093d6feb76e,
// ProcessReader.readClients, parseClient and Usage.sample. MIT License; the notice is in NOTICE.
// Changed: plain values instead of Stats' TopProcess and reader classes, Int32 process numbers, and usage as a share
// (0...1) of the GPU's time instead of a percent. Read-only registry calls; no root, no IOReport.
import Foundation
import IOKit

/// Which processes use the GPU, from the GPU's user clients in the IOKit registry.
public enum GPUClients {
    public struct Client: Sendable, Equatable {
        public var pid: Int32
        public var name: String
        public var gpuTime: UInt64
        public var queues: Int

        public init(pid: Int32, name: String, gpuTime: UInt64, queues: Int) {
            self.pid = pid
            self.name = name
            self.gpuTime = gpuTime
            self.queues = queues
        }
    }

    /// Every client of every GPU, by registry entry id. Nil when the registry cannot be read.
    public static func readClients() -> [UInt64: Client]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOAcceleratorClassName), &iterator) == kIOReturnSuccess
        else { return nil }
        defer { IOObjectRelease(iterator) }

        var clients: [UInt64: Client] = [:]
        var accelerator = IOIteratorNext(iterator)
        while accelerator != 0 {
            let service = accelerator
            defer { IOObjectRelease(service) }
            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &children) == kIOReturnSuccess else { return nil }
            defer { IOObjectRelease(children) }

            var child = IOIteratorNext(children)
            while child != 0 {
                var properties: Unmanaged<CFMutableDictionary>?
                var id: UInt64 = 0
                if IORegistryEntryGetRegistryEntryID(child, &id) == kIOReturnSuccess,
                    IORegistryEntryCreateCFProperties(child, &properties, kCFAllocatorDefault, 0) == kIOReturnSuccess,
                    let dict = properties?.takeRetainedValue() as? [String: Any], let client = parseClient(dict)
                {
                    clients[id] = client
                }
                IOObjectRelease(child)
                child = IOIteratorNext(children)
            }
            guard IOIteratorIsValid(children) != 0 else { return nil }
            accelerator = IOIteratorNext(iterator)
        }
        guard IOIteratorIsValid(iterator) != 0 else { return nil }
        return clients
    }

    /// `IOUserClientCreator` = "pid 423, WindowServer", `AppUsage` = [{accumulatedGPUTime = …}, …].
    public static func parseClient(_ properties: [String: Any]) -> Client? {
        guard let creator = properties["IOUserClientCreator"] as? String, creator.hasPrefix("pid "),
            let queues = properties["AppUsage"] as? [[String: Any]]
        else { return nil }
        let parts = creator.dropFirst(4).split(separator: ",", maxSplits: 1)
        guard let first = parts.first, let pid = Int32(first.trimmingCharacters(in: .whitespaces)), pid > 0 else { return nil }
        let times = queues.compactMap { ($0["accumulatedGPUTime"] as? NSNumber)?.uint64Value }
        guard !times.isEmpty else { return nil }
        let name = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : "\(pid)"
        return Client(pid: pid, name: name, gpuTime: times.reduce(0, +), queues: times.count)
    }

    /// GPU time is a running total: a share needs two readings.
    public struct Usage: Sendable {
        private var clients: [UInt64: Client] = [:]
        public private(set) var timestamp: UInt64?

        public init() {}

        /// Each process's share of the GPU's time (0...1) since the last reading, or nil when there is no usable last
        /// reading yet: the first one, one too long ago (`interval` seconds, three times over), or one too recent.
        /// `timestamp` is in nanoseconds.
        public mutating func sample(_ clients: [UInt64: Client], at timestamp: UInt64, interval: Double) -> [Int32: Double]? {
            guard let previousTimestamp = self.timestamp, timestamp > previousTimestamp,
                Double(timestamp - previousTimestamp) / 1e9 <= max(interval, 1) * 3
            else {
                self.clients = clients
                self.timestamp = timestamp
                return nil
            }
            let elapsed = timestamp - previousTimestamp
            guard elapsed >= 250_000_000 else { return nil }
            defer {
                self.clients = clients
                self.timestamp = timestamp
            }
            var shares: [Int32: Double] = [:]
            for (id, client) in clients {
                // Client and queue count changes or reset counters need a fresh baseline.
                guard let previous = self.clients[id], previous.pid == client.pid, previous.queues == client.queues,
                    client.gpuTime >= previous.gpuTime
                else { continue }
                shares[client.pid, default: 0] += Double(client.gpuTime - previous.gpuTime) / Double(elapsed)
            }
            return shares
        }
    }
}
