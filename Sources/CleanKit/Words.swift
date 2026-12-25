/// Counted words, the same in the app and `clm`.

public func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String { n == 1 ? "1 \(one)" : "\(n) \(many ?? one + "s")" }

public func andMore(_ shown: String, rest: Int) -> String { rest > 0 ? "\(shown) and \(rest) more" : shown }
