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
                // Point xcrun at Xcode even if `xcode-select` still points at the Command Line Tools
                if let dev = XcodeLocator.developerDir() {
                    var env = ProcessInfo.processInfo.environment
                    env["DEVELOPER_DIR"] = dev
                    p.environment = env
                }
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

/// Finds Xcode without ever calling `xcrun` (which would pop up the "install developer tools" dialog when Xcode is missing).
enum XcodeLocator {
    static func developerDir() -> String? {
        let fm = FileManager.default
        func valid(_ dir: String) -> Bool { fm.fileExists(atPath: dir + "/usr/bin/xcodebuild") && dir.contains(".app/Contents/Developer") }
        if let dest = try? fm.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"), valid(dest) { return dest }
        for base in ["/Applications", NSHomeDirectory() + "/Applications"] {
            let apps = (try? fm.contentsOfDirectory(atPath: base)) ?? []
            for app in apps.sorted() where app.hasPrefix("Xcode") && app.hasSuffix(".app") {
                let dir = base + "/" + app + "/Contents/Developer"
                if valid(dir) { return dir }
            }
        }
        return nil
    }
    static var isInstalled: Bool { developerDir() != nil }
}
