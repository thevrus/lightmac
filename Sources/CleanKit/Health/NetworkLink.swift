// The connection behind the Network card's chip: this Mac's own address, whether traffic goes through a proxy, and
// for Wi-Fi the signal and link. All read from this Mac; nothing here asks the internet (so no public address).
import CoreWLAN
import Foundation
import SystemConfiguration

public struct NetworkLink: Sendable, Equatable {
    /// The primary interface's IPv4 address on the local network ("192.168.1.20").
    public var ipv4: String?
    /// "Direct", "Automatic", "HTTP", "SOCKS": how traffic leaves, from the system proxy settings.
    public var proxy: String?
    /// Wi-Fi only: received signal in dBm (−30 strong, −80 weak).
    public var rssi: Int?
    /// Wi-Fi only: "Wi-Fi 6", the band ("5 GHz") and the link rate in Mbps.
    public var standard: String?
    public var band: String?
    public var rateMbps: Double?

    public init() {}

    /// "Strong", "Good", "Fair", "Weak" for a signal in dBm.
    public static func signalWord(_ dBm: Int) -> String {
        dBm >= -55 ? "Strong" : dBm >= -67 ? "Good" : dBm >= -75 ? "Fair" : "Weak"
    }

    static func read(store: SCDynamicStore?) -> NetworkLink {
        var link = NetworkLink()
        if let store,
            let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
            let bsd = global["PrimaryInterface"] as? String,
            let v4 = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(bsd)/IPv4" as CFString) as? [String: Any]
        {
            link.ipv4 = (v4["Addresses"] as? [String])?.first
        }
        link.proxy = proxy(SCDynamicStoreCopyProxies(store) as? [String: Any])
        if let wifi = CWWiFiClient.shared().interface(), wifi.powerOn(), wifi.wlanChannel() != nil {
            let rssi = wifi.rssiValue()
            link.rssi = rssi == 0 ? nil : rssi
            link.standard = standard(wifi.activePHYMode())
            link.band = band(wifi.wlanChannel()?.channelBand)
            let rate = wifi.transmitRate()
            link.rateMbps = rate > 0 ? rate : nil
        }
        return link
    }

    static func proxy(_ settings: [String: Any]?) -> String? {
        guard let s = settings else { return nil }
        func on(_ key: String) -> Bool { (s[key] as? NSNumber)?.boolValue == true }
        var ways: [String] = []
        if on("ProxyAutoConfigEnable") || on("ProxyAutoDiscoveryEnable") { ways.append("Automatic") }
        if on("HTTPEnable") || on("HTTPSEnable") { ways.append("HTTP") }
        if on("SOCKSEnable") { ways.append("SOCKS") }
        return ways.isEmpty ? "Direct" : ways.joined(separator: ", ")
    }

    private static func standard(_ mode: CWPHYMode) -> String? {
        switch mode {
        case .mode11ax: "Wi-Fi 6"
        case .mode11ac: "Wi-Fi 5"
        case .mode11n: "Wi-Fi 4"
        case .mode11a, .mode11b, .mode11g: "Wi-Fi"
        case .modeNone: nil
        @unknown default: mode.rawValue >= 7 ? "Wi-Fi 7" : "Wi-Fi"
        }
    }

    private static func band(_ band: CWChannelBand?) -> String? {
        switch band {
        case .band2GHz: "2.4 GHz"
        case .band5GHz: "5 GHz"
        case .band6GHz: "6 GHz"
        default: nil
        }
    }
}
