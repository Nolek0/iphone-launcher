import Foundation

struct ShellError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Shell {
    /// Runs a command and returns its output (stdout + stderr). Throws if the exit code isn't 0.
    @discardableResult
    static func run(_ exe: String, _ args: [String], cwd: URL? = nil, timeout: TimeInterval? = nil) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                if let cwd { p.currentDirectoryURL = cwd }
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do { try p.run() } catch { cont.resume(throwing: error); return }
                if let timeout {
                    // Stuck command (e.g. networksetup): stop it after the timeout
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let out = String(decoding: data, as: UTF8.self)
                if p.terminationStatus == 0 {
                    cont.resume(returning: out)
                } else {
                    let name = URL(fileURLWithPath: exe).lastPathComponent
                    cont.resume(throwing: ShellError(message: tr("%@ failed:", "\(name) \(args.prefix(3).joined(separator: " "))") + "\n" + String(out.suffix(1200))))
                }
            }
        }
    }

    static func xcrun(_ args: String...) async throws -> String {
        try await run("/usr/bin/xcrun", args)
    }
}

enum Paths {
    static let fm = FileManager.default
    static let root: URL = {
        let u = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("iPhoneLauncher")
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static func dir(_ name: String) -> URL {
        let u = root.appendingPathComponent(name)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var ipas: URL { dir("ipas") }
    static var icons: URL { dir("icons") }
    static var work: URL { dir("work") }
    static var library: URL { root.appendingPathComponent("library.json") }
}
