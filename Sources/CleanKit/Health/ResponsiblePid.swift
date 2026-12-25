// Ported from exelban/stats Modules/RAM/readers.swift (MIT)
// Copyright (c) 2019 Serhiy Mytrovtsiy. https://github.com/exelban/stats, commit 50be437367a836dfab63221f896a4093d6feb76e,
// ProcessReader.getResponsiblePid. MIT License; the notice is in NOTICE.
// Changed: returns Int32, and the lookup is a lazy static without Stats' logger.
import Darwin

/// The process macOS holds responsible for another: the app that started an XPC service or a helper outside its bundle
/// (Safari for its WebKit processes). Read-only; no root.
public enum ResponsiblePid {
    private typealias Lookup = @convention(c) (CInt) -> CInt

    nonisolated(unsafe) private static let lookup: UnsafeMutableRawPointer? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -1), "responsibility_get_pid_responsible_for_pid")

    public static func of(_ pid: Int32) -> Int32 {
        guard let lookup else { return pid }
        let responsible = unsafeBitCast(lookup, to: Lookup.self)(CInt(pid))
        guard responsible != -1, responsible > 0 else { return pid }
        return Int32(responsible)
    }
}
