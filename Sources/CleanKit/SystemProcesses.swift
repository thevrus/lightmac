// Plain words for macOS's own processes. Ported from Spare (github.com/coreyhaines31/spare,
// Sources/SpareCore/SystemProcessCatalog.swift at 241d755), MIT License, Copyright (c) 2026 Corey Haines. See NOTICE.
import Foundation

/// What a process macOS ships does, in one line. A name is trusted only when the executable sits where only macOS
/// installs, so a look-alike elsewhere ("/tmp/WindowServer") stays unnamed.
public enum SystemProcesses {
    public struct Entry: Sendable, Equatable {
        public let category: String
        public let summary: String
    }

    /// The entry for a process, or nil when the name is unknown or the executable is not one macOS ships.
    /// `pid` 0 is the kernel, which has no executable path.
    public static func entry(name: String, path: String?, pid: Int32? = nil) -> Entry? {
        guard pid == 0 || path.map(isShipped) == true else { return nil }
        return entries[name]
    }

    /// Whether a name is one of macOS's own background processes, for a reading with no path to check it by.
    public static func isSystem(name: String) -> Bool { entries[name] != nil }

    /// Locations only macOS installs to. `/Library/Apple/System` holds XProtect, which updates separately.
    public static func isShipped(_ path: String) -> Bool {
        ["/System/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/", "/sbin/", "/bin/", "/Library/Apple/System/"].contains(
            where: path.hasPrefix)
    }

    static let entries: [String: Entry] = [
        "accountsd": Entry(category: "iCloud and sync", summary: "Stores the internet accounts that Mail, Calendar, and Contacts use."),
        "airportd": Entry(category: "Networking and devices", summary: "Manages your Mac’s Wi-Fi connection."),
        "AMPDevicesAgent": Entry(
            category: "Networking and devices", summary: "Manages iPhones and iPads connected to your Mac for syncing and backups."),
        "apsd": Entry(category: "Networking and devices", summary: "Keeps your Mac connected to Apple’s push notification service."),
        "callservicesd": Entry(category: "Messages and calls", summary: "Keeps track of FaceTime and phone calls on your Mac."),
        "cfprefsd": Entry(category: "System core", summary: "Reads and saves every app’s settings."),
        "cloudd": Entry(category: "iCloud and sync", summary: "Moves app data between your Mac and iCloud through CloudKit."),
        "contactsd": Entry(category: "iCloud and sync", summary: "Manages your contacts database and keeps it in sync."),
        "coreaudiod": Entry(category: "Audio", summary: "Runs all sound in and out of your Mac."),
        "coreduetd": Entry(
            category: "Siri and suggestions", summary: "Tracks device activity that macOS uses to schedule work and suggestions."),
        "corespotlightd": Entry(
            category: "Spotlight and search", summary: "Indexes content inside apps, like notes and contacts, for search."),
        "distnoted": Entry(category: "System core", summary: "Passes system-wide notifications between apps and services."),
        "duetexpertd": Entry(category: "Siri and suggestions", summary: "Learns how you use your Mac to power Siri Suggestions."),
        "fileproviderd": Entry(category: "iCloud and sync", summary: "Connects iCloud Drive and cloud storage apps to Finder."),
        "fseventsd": Entry(category: "System core", summary: "Records every file change so Spotlight, Time Machine, and apps can react."),
        "hidd": Entry(category: "System core", summary: "Processes input from your keyboard, mouse, and trackpad."),
        "identityservicesd": Entry(category: "Messages and calls", summary: "Registers your Mac with iMessage, FaceTime, and Continuity."),
        "imagent": Entry(category: "Messages and calls", summary: "Keeps Messages connected so texts arrive even when the app is closed."),
        "kernel_task": Entry(category: "System core", summary: "The macOS kernel, which also keeps your CPU from overheating."),
        "launchd": Entry(category: "System core", summary: "The first process macOS starts, which launches everything else."),
        "logd": Entry(category: "System core", summary: "Collects and stores the messages that macOS and apps log."),
        "loginwindow": Entry(category: "System core", summary: "Runs your login session, the lock screen, and the Force Quit window."),
        "mDNSResponder": Entry(
            category: "Networking and devices", summary: "Looks up every website address and finds devices on your network."),
        "mds_stores": Entry(category: "Spotlight and search", summary: "Stores and updates Spotlight’s search index on each disk."),
        "mdworker": Entry(category: "Spotlight and search", summary: "Reads your files so Spotlight can search them."),
        "mdworker_shared": Entry(category: "Spotlight and search", summary: "Reads your files so Spotlight can search them."),
        "mediaanalysisd": Entry(category: "Photos and media", summary: "Analyzes photos and videos for search, Live Text, and Look Up."),
        "mobileassetd": Entry(category: "System core", summary: "Downloads the extra pieces of macOS that arrive on demand."),
        "nsurlsessiond": Entry(category: "Networking and devices", summary: "Finishes downloads and uploads that apps hand off to macOS."),
        "photoanalysisd": Entry(category: "Photos and media", summary: "Scans your Photos library for people, places, and Memories."),
        "photolibraryd": Entry(category: "Photos and media", summary: "Handles every request to your Photos library."),
        "powerd": Entry(category: "System core", summary: "Manages sleep, wake, and what’s keeping your Mac awake."),
        "rapportd": Entry(category: "Networking and devices", summary: "Lets your Apple devices find and talk to each other nearby."),
        "remoted": Entry(category: "Networking and devices", summary: "Finds connected Apple devices and the services they offer."),
        "replayd": Entry(category: "Display and graphics", summary: "Records and broadcasts app screens through ReplayKit."),
        "searchpartyd": Entry(
            category: "Networking and devices", summary: "Runs the Find My network that locates your devices and AirTags."),
        "sharingd": Entry(category: "Networking and devices", summary: "Powers AirDrop, Handoff, and Instant Hotspot."),
        "spindump": Entry(category: "System core", summary: "Records what a frozen app was doing when it stopped responding."),
        "suggestd": Entry(
            category: "Siri and suggestions", summary: "Finds events, contacts, and other details in your apps to suggest them."),
        "sysmond": Entry(category: "System core", summary: "Collects the process statistics Activity Monitor shows you."),
        "syspolicyd": Entry(category: "Security and privacy", summary: "Checks that apps are allowed to run before macOS opens them."),
        "trustd": Entry(category: "Security and privacy", summary: "Checks that certificates and secure connections can be trusted."),
        "VTDecoderXPCService": Entry(
            category: "Photos and media", summary: "Decodes video for apps, using your Mac’s media hardware when it can."),
        "WindowServer": Entry(category: "Display and graphics", summary: "Draws every window, menu, and pixel on your displays."),
        "XProtect": Entry(category: "Security and privacy", summary: "Apple’s built-in malware scanner, updated separately from macOS."),
        "xprotectd": Entry(category: "Security and privacy", summary: "Apple’s built-in malware scanner, updated separately from macOS."),
    ]
}
