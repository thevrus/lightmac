// Touch ID for `sudo` in Terminal, through `/etc/pam.d/sudo_local`: the file macOS 14 and later include from
// `/etc/pam.d/sudo` and keep across updates (Apple's `sudo_local.template`). `/etc/pam.d/sudo` itself is never written.
// The idea and the line follow another project (NOTICE); the scripts are written again here.
//
// Both scripts are fixed text with nothing from the user or the disk in them. They build the new file in
// `/etc/pam.d`, which only root may write, so nothing running as the user can swap it before it goes in place.
import Foundation
import LocalAuthentication

enum TouchIDSudo {
    enum State: Sendable, Equatable {
        /// No Touch ID sensor, or this macOS does not include `sudo_local`.
        case unavailable
        case off
        /// On through `sudo_local`: the switch can turn it off.
        case on
        /// On through a line in `/etc/pam.d/sudo` that some other tool added: shown, never changed here.
        case onElsewhere
    }

    private static let sudo = "/etc/pam.d/sudo"
    private static let sudoLocal = "/etc/pam.d/sudo_local"

    /// What the files say. `sudoText` nil (unreadable) is `unavailable`. Without a sensor (a Touch ID keyboard
    /// unplugged) a line that is on still shows, so it can be turned off; one that is off is hidden.
    /// A `sudo_local` the scripts refuse (a link, as nix-darwin makes it, or a line going on to the next) is not
    /// offered: the switch would only ask for the password and fail.
    /// The sensor is asked only when the answer turns on it: it is a call to the biometrics service.
    static func state(sudoText: String?, localText: String?, localIsLink: Bool, hasSensor: @autoclosure () -> Bool) -> State {
        guard let sudoText else { return .unavailable }
        if enables(sudoText) { return .onElsewhere }
        guard words(sudoText).contains(where: { $0.starts(with: ["auth", "include", "sudo_local"]) }) else { return .unavailable }
        let local = localText ?? ""
        let continued = local.split(whereSeparator: \.isNewline).contains { $0.hasSuffix("\\") }
        if localIsLink || continued { return enables(local) ? .onElsewhere : .unavailable }
        if enables(local) { return .on }
        return hasSensor() ? .off : .unavailable
    }

    /// An `auth` line, not commented out, that uses `pam_tid.so`.
    static func enables(_ text: String) -> Bool {
        words(text).contains { $0.first == "auth" && $0.dropFirst().contains { $0 == "pam_tid.so" || $0.hasSuffix("/pam_tid.so") } }
    }

    /// The words of each line, before any `#`.
    private static func words(_ text: String) -> [[Substring]] {
        text.split(whereSeparator: \.isNewline).map { raw in
            (raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").split(whereSeparator: \.isWhitespace)
        }
    }

    static let line = "auth       sufficient     pam_tid.so"

    /// What grep drops: every `auth` line with a word `pam_tid.so` (or a path ending in it) before any `#`, the
    /// lines `enables` reads as on and no others.
    private static let pattern = "^[[:space:]]*auth[[:space:]]+([^#]*[[:space:]/])?pam_tid[.]so([[:space:]#]|$)"

    /// Both scripts stop before writing on a link or a folder in the file's place, and on a line that goes on to
    /// the next (a `\\` at its end): taking out one half would leave the other.
    private static let refuse = "[ ! -L $f ] && [ ! -d $f ] || exit 1; if [ -f $f ]; then /usr/bin/grep -q '\\\\$' $f && exit 4; fi; "

    /// The tail both scripts share: owner, mode, then one rename over the old file. The temp file goes if any step
    /// fails, and the old file stays as it was.
    private static let install =
        " > $t && /usr/sbin/chown root:wheel $t && /bin/chmod 444 $t && /bin/mv -f $t $f || { /bin/rm -f $t; exit 1; }"

    /// Run as root. Stops when `/etc/pam.d/sudo` does not include `sudo_local`. Puts the line first and keeps every
    /// other line of the file; a grep that fails to read writes nothing.
    static let enableScript =
        "/usr/bin/grep -Eq '^[[:space:]]*auth[[:space:]]+include[[:space:]]+sudo_local' \(sudo) || exit 3; "
        + "f=\(sudoLocal); " + refuse + "t=$(/usr/bin/mktemp /etc/pam.d/.lightmac.XXXXXX) || exit 1; "
        + "( echo '\(line)'; if [ -f $f ]; then /usr/bin/grep -Ev '\(pattern)' $f; [ $? -le 1 ]; fi )" + install

    /// Run as root. Takes out only the Touch ID lines and keeps the file and everything else in it.
    static let disableScript =
        "f=\(sudoLocal); " + refuse + "[ -f $f ] || exit 0; t=$(/usr/bin/mktemp /etc/pam.d/.lightmac.XXXXXX) || exit 1; "
        + "( /usr/bin/grep -Ev '\(pattern)' $f; [ $? -le 1 ] )" + install

    /// Whether this Mac has a Touch ID sensor (a Magic Keyboard with Touch ID counts), fingers enrolled or not.
    static func hasSensor() -> Bool {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType == .touchID
    }

    static func read() -> State {
        state(
            sudoText: try? String(contentsOfFile: sudo, encoding: .utf8),
            localText: try? String(contentsOfFile: sudoLocal, encoding: .utf8),
            localIsLink: (try? FileManager.default.destinationOfSymbolicLink(atPath: sudoLocal)) != nil, hasSensor: hasSensor())
    }
}
