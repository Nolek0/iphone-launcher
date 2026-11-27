import SwiftUI
import AppKit
import Combine

// MARK: - Main window

struct ContentView: View {
    @EnvironmentObject var c: Controller
    @State private var showImporter = false
    @State private var showSettings = false
    @State private var dropping = false
    @State private var pendingRemoval: AppEntry?

    private var onPhone: [AppEntry] {
        c.library.apps.filter(\.isInstalled).sorted { ($0.expiresAt ?? .distantPast) < ($1.expiresAt ?? .distantPast) }
    }
    private var shelf: [AppEntry] {
        c.library.apps.filter { !$0.isInstalled }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            if c.library.apps.isEmpty { emptyState } else { sections }
            footer
        }
        .background(LinearGradient(colors: [Color(nsColor: .windowBackgroundColor), Color.accentColor.opacity(0.06)],
                                   startPoint: .top, endPoint: .bottom))
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 20).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10]))
                    .padding(8)
                    .overlay(Text(tr("Drop your .ipa here")).font(.title2.bold()).foregroundStyle(Color.accentColor))
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in c.importFiles([url]) } }
                }
            }
            return true
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.init(filenameExtension: "ipa") ?? .data],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { c.importFiles(urls) }
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(c) }
        .alert(c.errorTitle, isPresented: Binding(get: { c.errorText != nil }, set: { if !$0 { c.errorText = nil; c.errorTitle = tr("Oops") } })) {
            Button("OK") { c.errorText = nil; c.errorTitle = tr("Oops") }
        } message: { Text(c.errorText ?? "") }
        .confirmationDialog(pendingRemoval.map { tr("Delete “%@”?", $0.name) } ?? "",
                            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
                            titleVisibility: .visible) {
            if let app = pendingRemoval {
                Button(tr("Remove from launcher only")) { c.library.remove(app, trashSource: false); pendingRemoval = nil }
                if app.sourceExists {
                    Button(tr("Remove and move the .ipa to the Trash"), role: .destructive) { c.library.remove(app, trashSource: true); pendingRemoval = nil }
                }
                Button(tr("Cancel"), role: .cancel) { pendingRemoval = nil }
            }
        } message: {
            Text(tr("The scan won't add it back automatically (you can restore it in Settings). If it's on the iPhone, it stays there."))
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("iPhone Launcher").font(.system(size: 26, weight: .bold, design: .rounded))
                Text(tr("Your apps, signed with your account, renewed before the 7 days are up."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if c.setup.checked && !c.setup.allRequiredDone {
                Button { c.showSetup = true } label: {
                    Label(tr("Finish setup"), systemImage: "exclamationmark.circle.fill")
                }
                .buttonStyle(.borderedProminent).tint(.orange)
                .help(tr("Some one-time steps are missing before the launcher can see your iPhone."))
            }
            PhoneBadge(device: c.device, checked: c.monitor.checkedOnce)
        }
        .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 16)
        .sheet(isPresented: $c.showSetup) { SetupGuideView().environmentObject(c) }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            if c.scanning {
                ProgressView().controlSize(.large)
                Text(tr("Searching for .ipa files on your Mac…")).font(.title3.bold())
            } else {
                Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 54)).foregroundStyle(.secondary)
                Text(tr("No .ipa found")).font(.title3.bold())
                Text(tr("I look in Downloads, Desktop, Documents and your main folder.\nYou can also drop an .ipa here."))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                HStack {
                    Button { showSettings = true } label: { Label(tr("Choose folders"), systemImage: "folder.badge.gearshape") }
                    Button { showImporter = true } label: { Label(tr("Add an IPA"), systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                }.controlSize(.large)
            }
            Spacer()
        }.frame(maxWidth: .infinity)
    }

    // MARK: Sections

    private var sections: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if c.hotspotRunning {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(c.status).font(.callout)
                        Spacer()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.12)))
                }
                section(title: tr("On the iPhone"),
                        badge: "\(onPhone.filter(\.isActiveOnPhone).count)/3",
                        badgeColor: onPhone.filter(\.isActiveOnPhone).count >= 3 ? .orange : .green,
                        subtitle: tr("3 apps max at once with a free account."),
                        apps: onPhone,
                        empty: tr("No apps installed by the launcher yet."))
                section(title: tr("Library"),
                        badge: "\(shelf.count)",
                        badgeColor: .accentColor,
                        subtitle: tr("No limit here: found automatically in your folders."),
                        apps: shelf,
                        empty: tr("All your apps are on the iPhone."))
            }
            .padding(24)
        }
    }

    private func section(title: String, badge: String, badgeColor: Color, subtitle: String, apps: [AppEntry], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.title2.bold())
                Text(badge).font(.callout.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(badgeColor.opacity(0.15))).foregroundStyle(badgeColor)
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            if apps.isEmpty {
                Text(empty).foregroundStyle(.tertiary).padding(.vertical, 8)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 16) {
                    ForEach(apps) { app in
                        AppCard(app: app,
                                source: c.folderLabel(for: app.sourcePath),
                                busy: c.busyID == app.id,
                                locked: c.busyID != nil || c.hotspotRunning,
                                connected: c.connected,
                                onInstall: { Task { await c.install(app) } },
                                onUninstall: { Task { await c.uninstall(app) } },
                                onRemove: { pendingRemoval = app })
                    }
                }
            }
        }
    }

    // MARK: Bottom bar

    private var footer: some View {
        HStack(spacing: 12) {
            if c.busyID != nil || c.scanning || c.hotspotRunning { ProgressView().controlSize(.small) }
            Text(c.status).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            Toggle(tr("Auto-renew"), isOn: $c.autoRenew).toggleStyle(.switch).controlSize(.small)
                .help(tr("When the iPhone is detected, automatically reinstall apps that expire in less than 2 days."))
            Button { Task { await c.renewAll(all: true) } } label: { Label(tr("Renew all"), systemImage: "arrow.clockwise.circle") }
                .disabled(c.busyID != nil || !c.connected || !c.library.apps.contains(where: \.isActiveOnPhone))
            Button { Task { await c.rescan(manual: true) } } label: { Label(tr("Refresh"), systemImage: "arrow.triangle.2.circlepath") }
                .disabled(c.scanning)
                .help(c.lastScan.map { tr("Last scan: %@", $0.formatted(date: .omitted, time: .shortened)) } ?? tr("Search for .ipa files"))
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
                .help(tr("Settings"))
            Button { showImporter = true } label: { Label(tr("Add"), systemImage: "plus") }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }
}

// MARK: - Components

struct PhoneBadge: View {
    let device: PhoneDevice?
    let checked: Bool
    var body: some View {
        let ok = device?.connected == true
        HStack(spacing: 12) {
            ZStack {
                Image(systemName: "iphone").font(.system(size: 28, weight: .light))
                Circle().fill(ok ? Color.green : (checked ? Color.red : Color.gray))
                    .frame(width: 11, height: 11)
                    .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
                    .offset(x: 11, y: 13)
            }
            VStack(alignment: .leading, spacing: 1) {
                if !checked {
                    Text(tr("Searching…")).font(.headline)
                } else if let d = device, d.connected {
                    Text(tr("iPhone detected ✅")).font(.headline).foregroundStyle(.green)
                    Text("\(d.name) · \(d.model) · iOS \(d.osVersion) · \(d.wired ? "USB" : "Wi-Fi")").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(tr("No iPhone detected")).font(.headline).foregroundStyle(.red)
                    Text(tr("Plug it in over USB or join its Personal Hotspot"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(.background.opacity(0.8)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke((ok ? Color.green : Color.secondary).opacity(0.35)))
        .animation(.easeInOut, value: ok)
    }
}

/// App icon with a cache (avoids re-reading the PNG on every refresh).
struct AppIconView: View {
    let app: AppEntry
    let size: CGFloat
    private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let img = Self.load(app) {
                Image(nsImage: img).resizable().interpolation(.high)
            } else {
                ZStack {
                    LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(String(app.name.prefix(1))).font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
    }

    private static func load(_ app: AppEntry) -> NSImage? {
        guard let u = app.iconURL else { return nil }
        if let hit = cache.object(forKey: u.path as NSString) { return hit }
        guard let img = NSImage(contentsOf: u) else { return nil }
        cache.setObject(img, forKey: u.path as NSString)
        return img
    }
}

/// Short "6 d" label used in the menu bar menu.
struct ExpiryLabel: View {
    let app: AppEntry
    var body: some View {
        let (text, color) = Self.describe(app)
        Text(text).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(color)
    }
    static func describe(_ app: AppEntry) -> (String, Color) {
        guard app.isInstalled, let d = app.daysLeft else { return ("v\(app.version)", .secondary) }
        if d <= 0 { return (tr("Expired"), .red) }
        if d < 1 { return (tr("%@ h", "\(max(1, Int(d * 24)))"), .red) }
        return (tr("%@ d", "\(Int(d.rounded(.down)))"), d < 2 ? .orange : .green)
    }
}

struct AppCard: View {
    let app: AppEntry
    let source: String?
    let busy: Bool
    let locked: Bool
    let connected: Bool
    let onInstall: () -> Void
    let onUninstall: () -> Void
    let onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(spacing: 10) {
            AppIconView(app: app, size: 76)
                .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
            VStack(spacing: 2) {
                Text(app.name).font(.headline).lineLimit(1)
                HStack(spacing: 4) {
                    Text("v\(app.version)")
                    if let source { Text("·"); Image(systemName: "folder"); Text(source).lineLimit(1) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            statusPill
            Button(action: onInstall) {
                if busy { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                else { Text(app.isActiveOnPhone ? tr("Renew") : (app.isInstalled ? tr("Reinstall") : tr("Install"))).frame(maxWidth: .infinity) }
            }
            .buttonStyle(.borderedProminent)
            .tint(app.isActiveOnPhone ? .orange : .accentColor)
            .disabled(locked || !connected)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(.background))
        .overlay(alignment: .topTrailing) {
            if hover && !busy {
                Button(action: onRemove) {
                    Image(systemName: "trash").font(.caption)
                        .padding(7).background(Circle().fill(.regularMaterial))
                }
                .buttonStyle(.plain).padding(8).help(tr("Delete"))
            }
        }
        .shadow(color: .black.opacity(hover ? 0.18 : 0.08), radius: hover ? 12 : 6, y: 3)
        .scaleEffect(hover ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: hover)
        .onHover { hover = $0 }
        .contextMenu {
            Button(tr("Show IPA in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([app.sourceExists ? app.sourceURL! : app.ipaURL])
            }
            if app.isInstalled { Button(tr("Uninstall from iPhone"), action: onUninstall).disabled(!connected || locked) }
            Divider()
            Button(tr("Delete…"), role: .destructive, action: onRemove).disabled(busy)
        }
    }

    private var statusPill: some View {
        let (text, color): (String, Color) = {
            guard app.isInstalled, let d = app.daysLeft else { return (tr("Not installed"), .gray) }
            if d <= 0 { return (tr("Expired"), .red) }
            if d < 1 { return (tr("Expires in %@ h", "\(Int(d * 24))"), .red) }
            return (tr("Expires in %@ d", "\(Int(d.rounded(.down)))"), d < 2 ? .orange : .green)
        }()
        return Text(text).font(.caption.weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var c: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var networks: [String] = []
    @State private var password = ""
    @State private var savedPassword = false
    @State private var axTrusted = InstantHotspot.isTrusted()
    private let axTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(tr("General")) {
                    Picker(tr("Language"), selection: $c.language) {
                        ForEach(AppLanguage.allCases) { Text($0.nativeName).tag($0) }
                    }
                    HStack {
                        Text(tr("Setup guide"))
                        Spacer()
                        Button(tr("Show setup guide")) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { c.showSetup = true }
                        }
                    }
                    Toggle(tr("Renew automatically when the iPhone is plugged in"), isOn: $c.autoRenew)
                    Toggle(tr("Open at login"), isOn: Binding(get: { c.launchAtLogin }, set: { c.setLaunchAtLogin($0) }))
                    HStack {
                        TextField(tr("GitHub repository for updates"), text: Binding(get: { c.updater.repo }, set: { c.updater.repo = $0 }),
                                  prompt: Text("user/repository"))
                        Button(tr("Check")) { Task { await c.updater.check() } }
                            .disabled(c.updater.isBusy)
                    }
                    HStack {
                        Text(c.updater.summary).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if case .available(let v, _, _) = c.updater.state {
                            Button(tr("Install version %@", v)) { Task { await c.updater.installAvailableUpdate() } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }

                Section(tr("Watched folders")) {
                    ForEach(c.standardFolders) { f in
                        Toggle(isOn: Binding(get: { c.isEnabled(f) }, set: { c.enabledFolders[f.id] = $0 })) {
                            Text(f.label)
                            Text(f.url.path).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        VStack(alignment: .leading) {
                            Text(tr("Main folder"))
                            Text(c.mainFolder ?? tr("None")).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if c.mainFolder != nil { Button(tr("Remove")) { c.mainFolder = nil } }
                        Button(tr("Choose…")) { pickFolder() }
                    }
                }

                Section {
                    Toggle(isOn: $c.autoHotspot) {
                        Text(tr("Renew via Personal Hotspot"))
                        Text(tr("1 day before expiry, if the iPhone can't be reached, the Mac joins its Personal Hotspot, renews, then goes back to your usual network."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Picker(tr("iPhone network"), selection: $c.hotspotSSID) {
                        Text(tr("Choose…")).tag("")
                        ForEach(networks, id: \.self) { Text($0).tag($0) }
                    }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Automatic click in the Wi-Fi menu"))
                            Text(axTrusted
                                 ? tr("Allowed: the launcher clicks “iPhone” in Wi-Fi → Personal Hotspot, which wakes up the hotspot on the iPhone.")
                                 : tr("Needed to wake up the iPhone's hotspot. Click Allow, then turn on “iPhone Launcher” in the list."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if axTrusted {
                            Label(tr("Allowed"), systemImage: "checkmark.seal.fill").foregroundStyle(.green).font(.callout)
                        } else {
                            Button(tr("Allow…")) {
                                _ = InstantHotspot.isTrusted(prompt: true)
                                InstantHotspot.openAccessibilitySettings()
                            }
                        }
                    }
                    HStack {
                        SecureField(tr("Hotspot password (backup, optional)"), text: $password)
                        Button(savedPassword ? tr("Replace") : tr("Save")) {
                            Hotspot.savePassword(password, ssid: c.hotspotSSID)
                            password = ""
                            savedPassword = true
                        }
                        .disabled(password.isEmpty || c.hotspotSSID.isEmpty)
                    }
                    if savedPassword {
                        Label(tr("Password saved in the Keychain"), systemImage: "checkmark.seal.fill")
                            .font(.caption).foregroundStyle(.green)
                    }
                    HStack {
                        Text(tr("Keep Bluetooth on on the Mac and the iPhone, and the iPhone close to the Mac."))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(tr("Test now")) { dismiss(); Task { await c.runHotspotCycle(renewEverything: true) } }
                            .disabled(!(savedPassword || axTrusted) || c.hotspotRunning)
                    }
                } header: { Text(tr("Personal Hotspot")) }

                if !c.library.ignoredBundleIDs.isEmpty {
                    Section(tr("Removed apps (ignored by the scan)")) {
                        ForEach(c.library.ignoredBundleIDs.sorted(by: { $0.value < $1.value }), id: \.key) { id, name in
                            HStack {
                                Text(name)
                                Text(id).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button(tr("Restore")) { c.library.unignore(id); Task { await c.rescan(manual: true) } }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button(tr("Done")) { dismiss(); Task { await c.rescan(manual: true) } }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: 540)
        .task {
            networks = await Hotspot.preferredNetworks()
            if c.hotspotSSID.isEmpty, let guess = networks.first(where: { $0.localizedCaseInsensitiveContains("iphone") }) {
                c.hotspotSSID = guess
            }
            savedPassword = !c.hotspotSSID.isEmpty && Hotspot.password(ssid: c.hotspotSSID) != nil
        }
        .onChange(of: c.hotspotSSID) { _, ssid in savedPassword = !ssid.isEmpty && Hotspot.password(ssid: ssid) != nil }
        .onReceive(axTimer) { _ in let t = InstantHotspot.isTrusted(); if t != axTrusted { axTrusted = t } }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = tr("Watch this folder")
        if panel.runModal() == .OK, let url = panel.url { c.mainFolder = url.path }
    }
}
