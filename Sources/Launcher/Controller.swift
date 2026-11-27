import SwiftUI
import AppKit
import Combine
import ServiceManagement

struct WatchedFolder: Identifiable {
    let id: String
    let label: String
    let url: URL
}

/// The app's brain. Lives as long as the app runs (even with the window closed, in the menu bar).
@MainActor
final class Controller: ObservableObject {
    static let shared = Controller()

    let library = Library()
    let monitor = DeviceMonitor()
    let updater = Updater()
    let setup = SetupChecker()
    @Published var showSetup = false
    @Published var busyID: UUID?
    @Published var status: String = tr("Ready.")
    @Published var errorText: String?
    @Published var errorTitle = tr("Oops")
    @Published var scanning = false
    @Published var lastScan: Date?
    @Published var hotspotRunning = false
    @Published var windowVisible = true { didSet { if oldValue != windowVisible { applyPace() } } }

    @Published var language: AppLanguage = L10n.current {
        didSet {
            L10n.current = language
            UserDefaults.standard.set(language.rawValue, forKey: "appLanguage")
            if errorText == nil { errorTitle = tr("Oops") }
            status = tr("Ready.")
        }
    }
    @Published var autoRenew = UserDefaults.standard.object(forKey: "autoRenew") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoRenew, forKey: "autoRenew") }
    }
    @Published var enabledFolders: [String: Bool] = UserDefaults.standard.dictionary(forKey: "enabledFolders") as? [String: Bool] ?? [:] {
        didSet { UserDefaults.standard.set(enabledFolders, forKey: "enabledFolders") }
    }
    @Published var mainFolder: String? = UserDefaults.standard.string(forKey: "mainFolder") {
        didSet { UserDefaults.standard.set(mainFolder, forKey: "mainFolder") }
    }
    @Published var autoHotspot = UserDefaults.standard.bool(forKey: "autoHotspot") {
        didSet { UserDefaults.standard.set(autoHotspot, forKey: "autoHotspot") }
    }
    @Published var hotspotSSID: String = UserDefaults.standard.string(forKey: "hotspotSSID") ?? "" {
        didSet { UserDefaults.standard.set(hotspotSSID, forKey: "hotspotSSID") }
    }
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var bag = Set<AnyCancellable>()
    private var tickTimer: Timer?
    private var ticks = 0
    private var lastHotspotAttempt: Date?
    private var started = false

    var device: PhoneDevice? { monitor.device }
    var connected: Bool { monitor.device?.connected == true }

    // MARK: Startup / pacing

    func start() {
        guard !started else { return }
        started = true
        library.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        monitor.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        updater.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        setup.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        if !updater.repo.isEmpty { Task { await updater.check() } }
        // Keep the setup checks in sync with the iPhone (paired, Developer Mode…)
        monitor.$device
            .removeDuplicates()
            .sink { [weak self] dev in
                guard let self else { return }
                Task { await self.setup.refresh(device: dev) }
            }
            .store(in: &bag)
        // First launch on a Mac that isn't ready: open the setup guide (unless the user skipped it)
        Task {
            for _ in 0..<10 where !monitor.checkedOnce { try? await Task.sleep(for: .milliseconds(500)) }
            await setup.refresh(device: device)
            if !setup.allRequiredDone && !UserDefaults.standard.bool(forKey: "setupSkipped") { showSetup = true }
        }
        // iPhone just detected → renew whatever expires soon
        monitor.$device
            .map { $0?.connected == true }
            .removeDuplicates()
            .sink { [weak self] isOn in
                guard let self, isOn, self.autoRenew, !self.hotspotRunning else { return }
                Task { await self.renewAll(all: false) }
            }
            .store(in: &bag)
        applyPace()
        Task { await rescan(manual: false) }
    }

    /// Window open: responsive. Window closed: slow everything down to save CPU and RAM.
    private func applyPace() {
        monitor.start(interval: windowVisible ? 3 : 20)
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tickTimer?.tolerance = 20
    }

    private func tick() {
        ticks += 1
        // Folder scan: every minute with the window open, every 10 minutes otherwise
        if windowVisible || ticks % 10 == 0 { Task { await rescan(manual: false) } }
        if ticks % 1440 == 0, !updater.repo.isEmpty { Task { await updater.check() } }   // once a day
        if ticks % 10 == 0 {
            if autoRenew, connected { Task { await renewAll(all: false) } }
            Task { await hotspotRenewIfNeeded() }
        }
        objectWillChange.send()   // refreshes the "expires in…" labels
    }

    // MARK: Folders

    var standardFolders: [WatchedFolder] {
        let fm = FileManager.default
        return [
            WatchedFolder(id: "downloads", label: tr("Downloads"), url: fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]),
            WatchedFolder(id: "desktop", label: tr("Desktop"), url: fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]),
            WatchedFolder(id: "documents", label: tr("Documents"), url: fm.urls(for: .documentDirectory, in: .userDomainMask)[0]),
        ]
    }

    func isEnabled(_ f: WatchedFolder) -> Bool { enabledFolders[f.id] ?? true }

    var foldersToScan: [URL] {
        var list = standardFolders.filter(isEnabled).map(\.url)
        if let m = mainFolder { list.append(URL(fileURLWithPath: m)) }
        return list.filter { u in !list.contains { $0 != u && u.path.hasPrefix($0.path + "/") } }
    }

    func folderLabel(for path: String?) -> String? {
        guard let path else { return nil }
        if let m = mainFolder, path.hasPrefix(m + "/") { return URL(fileURLWithPath: m).lastPathComponent }
        return standardFolders.first { path.hasPrefix($0.url.path + "/") }?.label
    }

    func rescan(manual: Bool) async {
        guard !scanning else { return }
        scanning = true
        if manual { status = tr("Searching for .ipa files…") }
        let r = await library.scan(folders: foldersToScan)
        scanning = false
        lastScan = Date()
        if !r.added.isEmpty || !r.updated.isEmpty {
            var parts: [String] = []
            if !r.added.isEmpty { parts.append(tr("new: %@", r.added.joined(separator: ", "))) }
            if !r.updated.isEmpty { parts.append(tr("updated: %@", r.updated.joined(separator: ", "))) }
            status = parts.joined(separator: " · ")
        } else if manual {
            status = tr("Nothing new · %@ app(s)", "\(library.apps.count)")
        }
    }

    func importFiles(_ urls: [URL]) {
        Task {
            for u in urls where u.pathExtension.lowercased() == "ipa" {
                status = tr("Importing %@…", u.lastPathComponent)
                do {
                    switch try await library.importIPA(u, manual: true) {
                    case .added(let e): status = tr("%@ added", e.name)
                    case .updated(let e): status = tr("%@ updated (v%@)", e.name, e.version)
                    case .skipped: break
                    }
                } catch { errorText = error.localizedDescription }
            }
        }
    }

    // MARK: Install

    func install(_ entry: AppEntry) async {
        guard busyID == nil else { return }
        guard let dev = device, dev.connected else {
            errorText = tr("The iPhone can't be reached. Plug it in over USB, or connect the Mac to its Personal Hotspot.")
            return
        }
        let others = library.apps.filter { $0.id != entry.id && $0.isActiveOnPhone }
        if !entry.isActiveOnPhone && others.count >= 3 {
            showLimitError(for: entry, active: others.map(\.name), fromDevice: false)
            return
        }

        busyID = entry.id
        defer { busyID = nil }
        do {
            let (sid, exp) = try await Signer.signAndInstall(entry, udid: dev.udid, forceNewProfile: true) { msg in
                Task { @MainActor in self.status = msg }
            }
            var e = library.apps.first { $0.id == entry.id } ?? entry
            e.signedBundleID = sid; e.installedAt = Date(); e.expiresAt = exp
            library.update(e)
            status = tr("%@ installed · valid until %@", entry.name, exp.formatted(date: .abbreviated, time: .shortened))
        } catch {
            status = tr("Failed for %@", entry.name)
            let msg = error.localizedDescription.lowercased()
            if msg.contains("maximum number of apps") || msg.contains("0xe8008021") || msg.contains("free development") {
                showLimitError(for: entry, active: library.apps.filter { $0.id != entry.id && $0.isActiveOnPhone }.map(\.name), fromDevice: true)
            } else {
                errorText = error.localizedDescription
            }
        }
    }

    func showLimitError(for entry: AppEntry, active: [String], fromDevice: Bool) {
        let list = active.isEmpty ? "" : "\n\n" + tr("Currently active: %@.", active.map { tr("“%@”", $0) }.joined(separator: ", "))
        let extra = fromDevice ? "\n\n" + tr("Note: apps run directly from Xcode count too, even if they don't show up here.") : ""
        errorTitle = tr("3-app limit reached")
        status = tr("%@ not installed: 3-app limit", entry.name)
        errorText = tr("With a free Apple account, your iPhone only accepts 3 apps signed by you at the same time.%@%@\n\nYour library, though, can hold as many apps as you want.\n\nTo install “%@”:\n• uninstall an app from the iPhone (right-click its card → “Uninstall from iPhone”), or wait for one to expire;\n• or join the Apple Developer Program ($99/year): no limit, and 1 year of validity instead of 7 days.",
                       list, extra, entry.name)
    }

    func uninstall(_ entry: AppEntry) async {
        guard let dev = device, dev.connected, let sid = entry.signedBundleID else { return }
        do {
            try await Signer.uninstall(bundleID: sid, udid: dev.udid)
            var e = library.apps.first { $0.id == entry.id } ?? entry
            e.installedAt = nil; e.expiresAt = nil
            library.update(e)
            status = tr("%@ uninstalled from the iPhone", entry.name)
        } catch { errorText = error.localizedDescription }
    }

    /// Renews whatever expires in less than 2 days (or everything, if `all`).
    func renewAll(all: Bool) async {
        for e in library.apps where e.isActiveOnPhone {
            if all || (e.daysLeft ?? 0) < 2 { await install(e) }
        }
    }

    var appsDueSoon: [AppEntry] { library.apps.filter { $0.isActiveOnPhone && ($0.daysLeft ?? 9) < 1 } }

    // MARK: Automatic Personal Hotspot

    /// 1 day before expiry, if the iPhone can't be reached: switch to its Personal Hotspot,
    /// renew, then go back to the usual network.
    func hotspotRenewIfNeeded() async {
        guard autoHotspot, !connected, !appsDueSoon.isEmpty else { return }
        if let last = lastHotspotAttempt, Date().timeIntervalSince(last) < 30 * 60 { return }
        await runHotspotCycle(renewEverything: false)
    }

    func runHotspotCycle(renewEverything: Bool) async {
        guard !hotspotRunning else { return }
        let pw = hotspotSSID.isEmpty ? nil : Hotspot.password(ssid: hotspotSSID)
        guard !hotspotSSID.isEmpty, InstantHotspot.isTrusted() || pw != nil else {
            errorText = tr("Pick your iPhone's network, then allow Accessibility (or save the password) in Settings → Personal Hotspot.")
            return
        }
        hotspotRunning = true
        lastHotspotAttempt = Date()
        defer { hotspotRunning = false }

        let wasOnHotspot = await Hotspot.isOnHotspot()
        do {
            if !wasOnHotspot {
                status = tr("Connecting to Personal Hotspot “%@”…", hotspotSSID.trimmingCharacters(in: .whitespaces))
                try await Hotspot.connect(ssid: hotspotSSID, password: pw)
            }
            status = tr("Looking for the iPhone…")
            for _ in 0..<45 where !connected {
                monitor.refresh()
                try await Task.sleep(for: .seconds(2))
            }
            if connected {
                await renewAll(all: renewEverything)
            } else {
                status = tr("iPhone not found on the Personal Hotspot")
            }
        } catch {
            status = tr("Personal Hotspot failed")
            errorText = error.localizedDescription
        }
        if !wasOnHotspot {
            status = tr("Going back to your usual network…")
            await Hotspot.leave()
            status = tr("Renewal done · back on your usual network")
        }
    }

    // MARK: Launch at login

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorText = tr("Couldn't change launch at login: %@\nTip: move the app to the Applications folder first.", error.localizedDescription)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
