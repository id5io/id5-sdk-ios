internal protocol Logger: Sendable {
    func info(_ message: @autoclosure () -> String)
    func debug(_ message: @autoclosure () -> String)
    func warn(_ message: @autoclosure () -> String)
    func error(_ message: @autoclosure () -> String)
}

#if canImport(os)
import os

internal final class OSLogLogger: Logger {

    private static let subsystem = "ID5SDK"
    private let osLog: OSLog

    init(category: String) {
        self.osLog = OSLog(subsystem: OSLogLogger.subsystem, category: category)
    }

    func info(_ message: @autoclosure () -> String) {
        guard osLog.isEnabled(type: .info) else { return }
        os_log(.info, log: osLog, "%{public}@", message())
    }

    func debug(_ message: @autoclosure () -> String) {
        guard osLog.isEnabled(type: .debug) else { return }
        os_log(.debug, log: osLog, "%{public}@", message())
    }

    func warn(_ message: @autoclosure () -> String) {
        guard osLog.isEnabled(type: .default) else { return }
        os_log(.default, log: osLog, "%{public}@", message())
    }

    func error(_ message: @autoclosure () -> String) {
        guard osLog.isEnabled(type: .error) else { return }
        os_log(.error, log: osLog, "%{public}@", message())
    }
}

internal typealias DefaultLogger = OSLogLogger
#else
import Foundation

internal final class StdLogger: Logger {

    private static let subsystem = "ID5SDK"
    private static let writeLock = NSLock()
    private let category: String

    init(category: String) {
        self.category = category
    }

    func info(_ message: @autoclosure () -> String) { emit("INFO", message()) }
    func debug(_ message: @autoclosure () -> String) { emit("DEBUG", message()) }
    func warn(_ message: @autoclosure () -> String) { emit("WARN", message()) }
    func error(_ message: @autoclosure () -> String) { emit("ERROR", message()) }

    private func emit(_ severity: String, _ message: String) {
        let line = "[\(StdLogger.subsystem)][\(category)][\(severity)] \(message)\n"
        StdLogger.writeLock.lock()
        defer { StdLogger.writeLock.unlock() }
        FileHandle.standardError.write(Data(line.utf8))
    }
}

internal typealias DefaultLogger = StdLogger
#endif

internal enum LoggerFactory {
    static func getLogger(category: String) -> any Logger {
        DefaultLogger(category: category)
    }
}
