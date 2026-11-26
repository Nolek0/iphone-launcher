import Foundation
import AppKit

struct AppEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var originalBundleID: String
    var version: String
    var ipaFile: String
    var iconFile: String?
    var signedBundleID: String?
    var installedAt: Date?
    var expiresAt: Date?
    /// Original .ipa file found on the Mac (scan or manual add)
    var sourcePath: String?
    var sourceModDate: Date?

    var ipaURL: URL { Paths.ipas.appendingPathComponent(ipaFile) }
    var iconURL: URL? { iconFile.map { Paths.icons.appendingPathComponent($0) } }
    var isInstalled: Bool { installedAt != nil }
    var daysLeft: Double? { expiresAt.map { $0.timeIntervalSinceNow / 86400 } }
    var isActiveOnPhone: Bool { (daysLeft ?? -1) > 0 }
    var sourceURL: URL? { sourcePath.map { URL(fileURLWithPath: $0) } }
    var sourceExists: Bool { sourcePath.map { FileManager.default.fileExists(atPath: $0) } ?? false }
}

private struct IPAInfo {
    let name: String
    let bundleID: String
    let version: String
    let infoPath: String
    let appDir: String
    let names: [String]
}

@MainActor
final class Library: ObservableObject {
    @Published var apps: [AppEntry] = []
    /// Apps removed by hand: the scan doesn't add them back (by bundle ID).
    @Published var ignoredBundleIDs: [String: String] = [:]   // bundleID -> nom
    /// Files already checked during this launch (path -> modification date) so each scan doesn't re-read everything.
    private var seen: [String: Date] = [:]

    init() {
        if let data = try? Data(contentsOf: Paths.library) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            apps = (try? dec.decode([AppEntry].self, from: data)) ?? []
        }
        ignoredBundleIDs = UserDefaults.standard.dictionary(forKey: "ignoredBundleIDs") as? [String: String] ?? [:]
    }

    func save() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = .prettyPrinted
        try? enc.encode(apps).write(to: Paths.library, options: .atomic)
        UserDefaults.standard.set(ignoredBundleIDs, forKey: "ignoredBundleIDs")
    }

    func update(_ entry: AppEntry) {
        if let i = apps.firstIndex(where: { $0.id == entry.id }) { apps[i] = entry; save() }
    }

    /// Removes the app from the launcher. The scan won't add it back (unless restored or dropped in again).
    /// `trashSource`: also moves the original .ipa file to the Trash (recoverable).
    func remove(_ entry: AppEntry, trashSource: Bool) {
        let fm = FileManager.default
        try? fm.removeItem(at: entry.ipaURL)
        if let icon = entry.iconURL { try? fm.removeItem(at: icon) }
        if trashSource, let src = entry.sourceURL, fm.fileExists(atPath: src.path) {
            try? fm.trashItem(at: src, resultingItemURL: nil)
        }
        ignoredBundleIDs[entry.originalBundleID] = entry.name
        apps.removeAll { $0.id == entry.id }
        save()
    }

    func unignore(_ bundleID: String) {
        ignoredBundleIDs.removeValue(forKey: bundleID)
        seen.removeAll()   // so the next scan finds it again
        save()
    }

    // MARK: Reading an IPA

    private func readInfo(_ url: URL, into tmp: URL) async throws -> IPAInfo {
        let listing = try await Shell.run("/usr/bin/zipinfo", ["-1", url.path])
        let names = listing.split(separator: "\n").map(String.init)
        guard let infoPath = names.first(where: { $0.range(of: #"^Payload/[^/]+\.app/Info\.plist$"#, options: .regularExpression) != nil }) else {
            throw ShellError(message: tr("“%@” isn't a valid IPA (no Payload/*.app/Info.plist).", url.lastPathComponent))
        }
        try await Shell.run("/usr/bin/unzip", ["-o", "-q", url.path, infoPath, "-d", tmp.path])
        let infoData = try Data(contentsOf: tmp.appendingPathComponent(infoPath))
        let info = (try PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any]) ?? [:]
        return IPAInfo(
            name: (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? url.deletingPathExtension().lastPathComponent,
            bundleID: info["CFBundleIdentifier"] as? String ?? "inconnu",
            version: (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String) ?? "?",
            infoPath: infoPath,
            appDir: String(infoPath.dropLast("Info.plist".count)),
            names: names)
    }

    private func extractIcon(_ url: URL, info: IPAInfo, tmp: URL, id: UUID) async -> String? {
        // Largest PNG at the root of the .app whose name contains "Icon"
        let pngs = info.names.filter {
            $0.hasPrefix(info.appDir) && $0.hasSuffix(".png") && !$0.dropFirst(info.appDir.count).contains("/")
                && $0.localizedCaseInsensitiveContains("icon")
        }
        func score(_ n: String) -> Int {
            var s = 0
            if n.contains("@3x") { s += 30 } else if n.contains("@2x") { s += 20 }
            if n.contains("60x60") { s += 5 } else if n.contains("76x76") { s += 4 }
            if n.contains("~ipad") { s -= 3 }
            return s
        }
        guard let best = pngs.max(by: { score($0) < score($1) }) else { return nil }
        _ = try? await Shell.run("/usr/bin/unzip", ["-o", "-q", url.path, best, "-d", tmp.path])
        let dest = Paths.icons.appendingPathComponent("\(id.uuidString).png")
        try? FileManager.default.removeItem(at: dest)
        // sips can read "iOS-optimized" (CgBI) PNGs and converts them back to regular PNGs
        guard (try? await Shell.run("/usr/bin/sips", ["-s", "format", "png", tmp.appendingPathComponent(best).path, "--out", dest.path])) != nil else { return nil }
        return dest.lastPathComponent
    }

    // MARK: Import

    enum ImportResult { case added(AppEntry), updated(AppEntry), skipped }

    /// Imports an IPA. One card per app (bundle ID): the newest version wins.
    /// `manual` = dropped / picked by hand: always replaces, and restores the app if it was ignored.
    @discardableResult
    func importIPA(_ url: URL, manual: Bool) async throws -> ImportResult {
        let fm = FileManager.default
        let tmp = Paths.work.appendingPathComponent("import-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)

        let info = try await readInfo(url, into: tmp)
        let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

        if manual { ignoredBundleIDs.removeValue(forKey: info.bundleID) }
        else if ignoredBundleIDs[info.bundleID] != nil { return .skipped }

        let existingIndex = apps.firstIndex(where: { $0.originalBundleID == info.bundleID })
        if let i = existingIndex, !manual {
            let old = apps[i]
            let cmp = info.version.compare(old.version, options: .numeric)
            let sameFileNewer = old.sourcePath == url.path && (modDate ?? .distantPast).timeIntervalSince(old.sourceModDate ?? .distantPast) > 1
            let oldSourceGone = !old.sourceExists
            // Replace if: newer version, same file modified, or same version but the old file is gone
            guard cmp == .orderedDescending || (cmp == .orderedSame && (sameFileNewer || oldSourceGone)) else { return .skipped }
        }

        let id = existingIndex.map { apps[$0].id } ?? UUID()
        let iconFile = await extractIcon(url, info: info, tmp: tmp, id: id)
        let ipaName = "\(id.uuidString).ipa"
        let dest = Paths.ipas.appendingPathComponent(ipaName)
        try? fm.removeItem(at: dest)
        try fm.copyItem(at: url, to: dest)

        if let i = existingIndex {
            // Same app: replace the IPA but keep the install state (and so the saves on the iPhone)
            var e = apps[i]
            e.name = info.name; e.version = info.version; e.ipaFile = ipaName; e.iconFile = iconFile
            e.sourcePath = url.path; e.sourceModDate = modDate
            apps[i] = e
            save()
            return .updated(e)
        }
        let entry = AppEntry(id: id, name: info.name, originalBundleID: info.bundleID, version: info.version,
                             ipaFile: ipaName, iconFile: iconFile, sourcePath: url.path, sourceModDate: modDate)
        apps.append(entry)
        save()
        return .added(entry)
    }

    // MARK: Folder scan

    /// Finds .ipa files in the folders (subfolders included, 6 levels max).
    nonisolated static func findIPAs(in folders: [URL]) -> [(URL, Date)] {
        let skip: Set<String> = ["node_modules", "DerivedData", "Pods", ".build", "Library", "Photos Library.photoslibrary"]
        var found: [(URL, Date)] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        for folder in folders {
            guard let en = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in en {
                let v = try? url.resourceValues(forKeys: Set(keys))
                if v?.isDirectory == true {
                    if skip.contains(url.lastPathComponent) || en.level > 6 { en.skipDescendants() }
                    continue
                }
                if url.pathExtension.lowercased() == "ipa" {
                    found.append((url.resolvingSymlinksInPath(), v?.contentModificationDate ?? .distantPast))
                }
            }
        }
        return found
    }

    /// Returns (added, updated).
    func scan(folders: [URL]) async -> (added: [String], updated: [String]) {
        let files = await Task.detached { Library.findIPAs(in: folders) }.value
        var added: [String] = [], updated: [String] = []
        // Newest first: older versions get skipped without being copied
        for (url, mod) in files.sorted(by: { $0.1 > $1.1 }) {
            if seen[url.path] == mod { continue }
            seen[url.path] = mod
            if apps.contains(where: { $0.sourcePath == url.path && abs(($0.sourceModDate ?? .distantPast).timeIntervalSince(mod)) < 1 }) { continue }
            switch try? await importIPA(url, manual: false) {
            case .added(let e): added.append(e.name)
            case .updated(let e): updated.append(e.name)
            default: break
            }
        }
        return (added, updated)
    }
}
