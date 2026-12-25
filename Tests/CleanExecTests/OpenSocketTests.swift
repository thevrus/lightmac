import Darwin
import Foundation
import Testing

@testable import CleanExec

// The remover's last look counts a socket a running program uses as a hold on its folder (`OpenFiles.read`), as the
// scan does (`KeepSafe.socketHold`). Fixture folder only.

@Test func aFolderWithALiveSocketIsHeldAtRemoval() throws {
    var template = Array("/tmp/clmos.XXXXXX".utf8CString)
    let root = try #require(
        realpath(mkdtemp(&template), nil).map { p in
            defer { free(p) }; return String(cString: p)
        })
    defer { try? FileManager.default.removeItem(atPath: root) }
    try FileManager.default.createDirectory(atPath: root + "/engine", withIntermediateDirectories: true)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { b in
        _ = (root + "/engine/engine.sock").withCString { strncpy(b.baseAddress!.assumingMemoryBound(to: CChar.self), $0, b.count - 1) }
    }
    let bound = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    #expect(bound == 0)
    listen(fd, 1)
    let open = try #require(OpenFiles.read())
    #expect(open.holder(of: root + "/engine") != nil)
    close(fd)
    #expect(try #require(OpenFiles.read()).holder(of: root + "/engine") == nil)
}
