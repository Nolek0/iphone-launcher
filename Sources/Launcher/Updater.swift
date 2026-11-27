import Foundation
import AppKit

/// Checks the latest release published on GitHub (the repo's “Releases” tab),
/// then downloads it, replaces this app and relaunches it.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case available(version: String, page: URL, zip: URL?)
        case installing(String)
        case failed(String)
    }

    @Published var state: State = .idle
    @Published var lastCheck: Date?
    /// Repository as “user/name”, e.g. “Nolek0/iphone-launcher”
    static let defaultRepo = "Nolek0/iphone-launcher"
    @Published var repo: String = {
        let saved = UserDefaults.standard.string(forKey: "updateRepo") ?? ""
        return saved.isEmpty ? Updater.defaultRepo : saved
    }() {
        didSet { UserDefaults.standard.set(repo.trimmingCharacters(in: .whitespaces), forKey: "updateRepo") }
    }

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }

    var isBusy: Bool {
        if case .checking = state { return true }
        if case .installing = state { return true }
        return false
    }

    var summary: String {
        switch state {
        case .idle: return tr("Version %@", currentVersion)
        case .checking: return tr("Checking for updates…")
        case .upToDate(let v): return tr("Up to date (version %@)", v)
        case .available(let v, _, _): return tr("New version %@ available", v)
        case .installing(let step): return step
        case .failed(let m): return m
        }
    }

    // MARK: Check

    func check() async {
        if case .installing = state { return }
        let r = repo.trimmingCharacters(in: .whitespaces)
        guard r.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil else {
            state = .failed(tr("Add the GitHub repository in Settings → General"))
            return
        }
        state = .checking
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(r)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("iPhoneLauncher", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            lastCheck = Date()
            guard code == 200 else {
                state = .failed(code == 404 ? tr("No release published on %@", r) : tr("GitHub answered %@", "\(code)"))
                return
            }
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            let tag = (json["tag_name"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let page = URL(string: json["html_url"] as? String ?? "") ?? URL(string: "https://github.com/\(r)/releases")!
            // The app is attached to the release as a .zip
            let assets = json["assets"] as? [[String: Any]] ?? []
            let zip = assets.first { ($0["name"] as? String ?? "").lowercased().hasSuffix(".zip") }
                .flatMap { URL(string: $0["browser_download_url"] as? String ?? "") }
            guard !tag.isEmpty else { state = .failed(tr("Release has no version number")); return }
            if tag.compare(currentVersion, options: .numeric) == .orderedDescending {
                state = .available(version: tag, page: page, zip: zip)
            } else {
                state = .upToDate(currentVersion)
            }
        } catch {
            state = .failed(tr("Can't reach GitHub"))
        }
    }

    func openReleasePage() {
        if case .available(_, let page, _) = state { NSWorkspace.shared.open(page) }
    }

    // MARK: Install

    /// Downloads the new version, replaces this app with it and relaunches.
    func installAvailableUpdate() async {
        guard case .available(let version, _, let zip) = state else { return }
        guard let zip else {
            state = .failed(tr("This release has no app to download."))
            return
        }
        do {
            state = .installing(tr("Downloading version %@…", version))
            let (tmp, resp) = try await URLSession.shared.download(from: zip)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw ShellError(message: tr("Can't reach GitHub")) }
            try await install(zipAt: tmp)
        } catch {
            state = .failed(tr("The update couldn't be installed: %@", error.localizedDescription))
        }
    }

    /// Unzips `zipAt`, checks it's really this app, then swaps it in and relaunches.
    func install(zipAt zipURL: URL) async throws {
        let fm = FileManager.default
        let current = Bundle.main.bundleURL

        // Launched straight from Downloads, macOS runs the app from a read-only copy ("App Translocation")
        if current.path.contains("/AppTranslocation/") {
            throw ShellError(message: tr("Move iPhone Launcher to the Applications folder first, then try again."))
        }
        let parent = current.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path), fm.isWritableFile(atPath: current.path) else {
            throw ShellError(message: tr("Can't write to %@. Move the app to your Applications folder.", parent.path))
        }

        state = .installing(tr("Installing…"))
        let staging = Paths.dir("update")
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try await Shell.run("/usr/bin/ditto", ["-x", "-k", zipURL.path, staging.path])
        guard let newApp = try fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }),
              let newID = Bundle(url: newApp)?.bundleIdentifier, newID == Bundle.main.bundleIdentifier else {
            throw ShellError(message: tr("This release has no app to download."))
        }
        _ = try? await Shell.run("/usr/bin/xattr", ["-cr", newApp.path])   // no "downloaded from the Internet" warning

        // A tiny script waits for this app to quit, swaps the bundles and opens the new version
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.3; done
        rm -rf "$2.old"
        if mv "$2" "$2.old"; then
          if mv "$3" "$2"; then rm -rf "$2.old"; else mv "$2.old" "$2"; fi
        fi
        open "$2"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", "\(ProcessInfo.processInfo.processIdentifier)", current.path, newApp.path]
        try p.run()
        UserDefaults.standard.synchronize()
        NSApp.terminate(nil)
        // terminate() returns only if macOS refused to quit (e.g. a sheet like Settings is open): force it
        exit(0)
    }
}
