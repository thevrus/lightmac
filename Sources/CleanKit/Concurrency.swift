// Small boxes for handing values between threads.
import Darwin

final class Lock: @unchecked Sendable {
    private var m = os_unfair_lock()
    func with<T>(_ f: () -> T) -> T { os_unfair_lock_lock(&m); defer { os_unfair_lock_unlock(&m) }; return f() }
}

public final class Locked<Value>: @unchecked Sendable {
    private let lock = Lock()
    private var value: Value
    public init(_ value: Value) { self.value = value }
    public var get: Value { lock.with { value } }
    public func set(_ v: Value) { lock.with { value = v } }
    @discardableResult
    public func update<R>(_ change: (inout Value) -> R) -> R { lock.with { change(&value) } }
}

/// Lets `concurrentPerform` write to distinct slots of one buffer.
struct SendableBuffer<T>: @unchecked Sendable {
    let value: T
    init(_ v: T) { value = v }
}
