// Touch ID for sudo: what the PAM files say, and what the two root scripts do. The scripts run here as the user on a
// temp copy of `/etc/pam.d` (paths swapped, `chown` dropped); nothing runs as admin and the real files are only read.
import CleanKit
import Foundation
import Testing

@testable import ClmApp

private let modern = """
    # sudo: auth account password session
    auth       include        sudo_local
    auth       sufficient     pam_smartcard.so
    auth       required       pam_opendirectory.so
    account    required       pam_permit.so
    """
private let template = """
    # sudo_local: local config file which survives system update and is included for sudo
    # uncomment following line to enable Touch ID for sudo
    #auth       sufficient     pam_tid.so
    """

/// `TouchIDSudo.state` with a sensor and a plain file unless told otherwise.
private func state(_ sudo: String?, _ local: String?, sensor: Bool = true, link: Bool = false) -> TouchIDSudo.State {
    TouchIDSudo.state(sudoText: sudo, localText: local, localIsLink: link, hasSensor: sensor)
}

@Test func theStateComesFromBothFiles() {
    typealias T = TouchIDSudo
    #expect(state(modern, nil) == .off)
    #expect(state(modern, template) == .off, "commented out")
    #expect(state(modern, template + "\n" + T.line + "\n") == .on)
    #expect(state(modern, "auth sufficient /usr/lib/pam/pam_tid.so.2 # x\n") == .off)
    #expect(state(modern, "auth sufficient /usr/lib/pam/pam_tid.so\n") == .on)
    #expect(state(modern, "auth sufficient pam_opendirectory.so # pam_tid.so\n") == .off)
    #expect(state(T.line + "\n" + modern, nil) == .onElsewhere)
    let noInclude = modern.replacingOccurrences(of: "auth       include", with: "#auth include")
    #expect(state(noInclude, nil) == .unavailable)
    #expect(state(modern, nil, sensor: false) == .unavailable)
    #expect(state(modern, T.line, sensor: false) == .on, "can still be turned off")
    #expect(state(modern, T.line, link: true) == .onElsewhere)
    #expect(state(modern, nil, link: true) == .unavailable)
    #expect(state(modern, T.line + " \\\n  opt\n") == .onElsewhere)
    #expect(state(nil, nil) == .unavailable)
}

@Test func theScriptsReachTheShellAsWritten() throws {
    for script in [TouchIDSudo.enableScript, TouchIDSudo.disableScript] {
        #expect(script.contains("/usr/bin/mktemp /etc/pam.d/"))
        // AppleScript reads the string back to exactly the script: asked to return it, not run it, and not as admin.
        let source = Maintenance.admin(script)[2]
        #expect(source.hasPrefix("do shell script ") && source.hasSuffix(" with administrator privileges"))
        let echo = "return " + source.dropFirst("do shell script ".count).dropLast(" with administrator privileges".count)
        let p = Process()
        let out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", echo]
        p.standardOutput = out
        try p.run()
        p.waitUntilExit()
        let back = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(back.trimmingCharacters(in: .newlines) == script)
    }
}

/// The grep in the scripts and `enables` agree, line by line.
@Test func theScriptsTakeOutExactlyTheLinesReadAsOn() {
    let lines = [
        TouchIDSudo.line, "auth sufficient /usr/lib/pam/pam_tid.so", "  auth\tsufficient pam_tid.so # note", "auth pam_tid.so#x",
        "#auth       sufficient     pam_tid.so", "auth sufficient pam_tid.so.2", "auth sufficient pam_opendirectory.so # pam_tid.so",
        "auth sufficient pam_mytid.so", "account required pam_tid.so", "auth optional pam_other.so",
    ]
    for line in lines {
        let p = PAM(local: line + "\n")
        #expect(p.run(TouchIDSudo.disableScript) == 0)
        let removed = !(p.local ?? "").contains(line)
        #expect(removed == TouchIDSudo.enables(line), "\(line)")
    }
}

/// A copy of `/etc/pam.d` in temp, and the scripts pointed at it.
private final class PAM {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path + "/clm-pam-" + UUID().uuidString
    init(sudo: String = modern, local: String? = nil) {
        try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try! sudo.write(toFile: dir + "/sudo", atomically: true, encoding: .utf8)
        if let local { try! local.write(toFile: dir + "/sudo_local", atomically: true, encoding: .utf8) }
    }
    deinit { try? FileManager.default.removeItem(atPath: dir) }

    var local: String? { try? String(contentsOfFile: dir + "/sudo_local", encoding: .utf8) }
    var sudo: String? { try? String(contentsOfFile: dir + "/sudo", encoding: .utf8) }
    var leftovers: [String] { (try? FileManager.default.contentsOfDirectory(atPath: dir))?.filter { $0.hasPrefix(".lightmac") } ?? [] }

    /// Runs `script` and checks `/etc/pam.d/sudo`'s copy is never changed.
    @discardableResult func run(_ script: String) -> Int32 {
        let before = sudo
        defer { #expect(sudo == before, "sudo is only read") }
        let s = script.replacingOccurrences(of: "/etc/pam.d", with: dir)
            .replacingOccurrences(of: "/usr/sbin/chown root:wheel $t && ", with: "")
        #expect(s != script)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", s]
        try! p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }
}

@Test func turningOnAddsOneLineAndKeepsTheRest() {
    let fresh = PAM()
    #expect(fresh.run(TouchIDSudo.enableScript) == 0)
    #expect(fresh.local == TouchIDSudo.line + "\n")

    let p = PAM(local: template + "\nauth       optional       pam_other.so\n")
    #expect(p.run(TouchIDSudo.enableScript) == 0)
    #expect(p.run(TouchIDSudo.enableScript) == 0)
    let text = p.local ?? ""
    #expect(state(modern, text) == .on)
    #expect(text.components(separatedBy: "\n").filter { $0 == TouchIDSudo.line }.count == 1, "once, however often")
    #expect(text.contains("#auth       sufficient     pam_tid.so") && text.contains("pam_other.so"))
    #expect(p.leftovers.isEmpty)
    let mode = (try? FileManager.default.attributesOfItem(atPath: p.dir + "/sudo_local"))?[.posixPermissions] as? Int
    #expect(mode == 0o444)
}

@Test func turningOffTakesOnlyTheTouchIDLines() {
    let p = PAM(local: TouchIDSudo.line + "\n" + template + "\nauth       optional       pam_other.so\n")
    #expect(p.run(TouchIDSudo.disableScript) == 0)
    let text = p.local ?? ""
    #expect(state(modern, text) == .off)
    #expect(text.contains("#auth       sufficient     pam_tid.so") && text.contains("pam_other.so"))
    #expect(p.leftovers.isEmpty)
    // Nothing to take: no file is made.
    let none = PAM()
    #expect(none.run(TouchIDSudo.disableScript) == 0)
    #expect(none.local == nil)
}

@Test func aMacWhoseSudoDoesNotIncludeSudoLocalIsNotChanged() {
    let p = PAM(sudo: "auth       required       pam_opendirectory.so\n")
    #expect(p.run(TouchIDSudo.enableScript) == 3)
    #expect(p.local == nil && p.leftovers.isEmpty)
}

@Test @MainActor func theSwitchNeverTouchesALineAnotherToolAdded() async {
    final class Calls: @unchecked Sendable { var set: [Bool] = [] }
    let calls = Calls()
    var tool = Maintenance.fake
    tool.touchID = { .onElsewhere }
    tool.setTouchID = { on in
        calls.set.append(on)
        return .done
    }
    var services = Services.fakes(remover: FakeRemover())
    services.maintenance = tool
    let model = OptimizeModel(services: services, removals: Removals())
    await model.readTouchID()
    await model.setTouchID(on: false)
    await model.setTouchID(on: true)
    #expect(calls.set.isEmpty)
}

@Test func whatCannotBeChangedForSureIsLeftAsItIs() throws {
    // A line that goes on to the next: taking out one half would leave the other.
    let joined = TouchIDSudo.line + " \\\n    some_option\n"
    let p = PAM(local: joined)
    #expect(p.run(TouchIDSudo.disableScript) == 4)
    #expect(p.run(TouchIDSudo.enableScript) == 4)
    #expect(p.local == joined && p.leftovers.isEmpty)
    // A folder or a link in the file's place.
    let folder = PAM()
    try FileManager.default.createDirectory(atPath: folder.dir + "/sudo_local", withIntermediateDirectories: false)
    #expect(folder.run(TouchIDSudo.enableScript) == 1)
    #expect(folder.run(TouchIDSudo.disableScript) == 1)
    #expect((try? FileManager.default.contentsOfDirectory(atPath: folder.dir + "/sudo_local")) == [])
    let link = PAM()
    try (TouchIDSudo.line + "\n").write(toFile: link.dir + "/elsewhere", atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(atPath: link.dir + "/sudo_local", withDestinationPath: link.dir + "/elsewhere")
    #expect(link.run(TouchIDSudo.disableScript) == 1)
    #expect(link.run(TouchIDSudo.enableScript) == 1)
    #expect(link.local == TouchIDSudo.line + "\n" && link.leftovers.isEmpty)
    // A file that cannot be read: nothing is written.
    let locked = PAM(local: "auth optional pam_other.so\n")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.dir + "/sudo_local")
    #expect(locked.run(TouchIDSudo.enableScript) != 0)
    #expect(locked.leftovers.isEmpty)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.dir + "/sudo_local")
    #expect(locked.local == "auth optional pam_other.so\n")
}

@Test func edgesOfTheFileItself() {
    // Only the Touch ID line: turning off leaves an empty file, which PAM reads as nothing.
    let only = PAM(local: TouchIDSudo.line + "\n")
    #expect(only.run(TouchIDSudo.disableScript) == 0)
    #expect(only.local == "")
    // No newline at the end.
    let bare = PAM(local: "auth optional pam_other.so")
    #expect(bare.run(TouchIDSudo.enableScript) == 0)
    #expect(bare.local == TouchIDSudo.line + "\nauth optional pam_other.so\n")
}
