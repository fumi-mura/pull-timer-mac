import os

/// `log stream --predicate 'subsystem == "com.fumi.pulltimer.mac"' --level debug` で見られる。
enum Log {
    static let drag = Logger(subsystem: "com.fumi.pulltimer.mac", category: "drag")
}
