import Foundation
import AppKit

/// Checks the latest release published on GitHub (the repo's “Releases” tab).
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case available(version: String, url: URL)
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

    var summary: String {
        switch state {
        case .idle: return tr("Version %@", currentVersion)
        case .checking: return tr("Checking for updates…")
        case .upToDate(let v): return tr("Up to date (version %@)", v)
        case .available(let v, _): return tr("New version %@ available", v)
        case .failed(let m): return m
        }
    }

    func check() async {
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
            let url = URL(string: json["html_url"] as? String ?? "") ?? URL(string: "https://github.com/\(r)/releases")!
            guard !tag.isEmpty else { state = .failed(tr("Release has no version number")); return }
            if tag.compare(currentVersion, options: .numeric) == .orderedDescending {
                state = .available(version: tag, url: url)
            } else {
                state = .upToDate(currentVersion)
            }
        } catch {
            state = .failed(tr("Can't reach GitHub"))
        }
    }

    func openDownload() {
        if case .available(_, let url) = state { NSWorkspace.shared.open(url) }
    }
}
