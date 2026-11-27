import SwiftUI
import AppKit

@main
struct LauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var c = Controller.shared

    var body: some Scene {
        Window("iPhone Launcher", id: "main") {
            ContentView()
                .environmentObject(c)
                .frame(minWidth: 760, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 820, height: 600)

        MenuBarExtra {
            MenuBarView().environmentObject(c)
        } label: {
            Image(systemName: c.hotspotRunning || c.busyID != nil ? "arrow.triangle.2.circlepath"
                  : (c.appsDueSoon.isEmpty ? "iphone" : "exclamationmark.triangle"))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Closing the window (red button) doesn't quit: the app leaves the Dock and stays in the menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--diag-wifi") {
            Task { @MainActor in await InstantHotspot.diagnose(); exit(0) }
            return
        }
        Task { @MainActor in Controller.shared.start() }
        // Test hook: install an update from a local zip (`--install-update /path/to/app.zip`)
        if let i = CommandLine.arguments.firstIndex(of: "--install-update"), i + 1 < CommandLine.arguments.count {
            let zip = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            Task { @MainActor in try? await Controller.shared.updater.install(zipAt: zip) }
        }
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let w = note.object as? NSWindow, Self.isMainWindow(w) else { return }
            Task { @MainActor in
                NSApp.setActivationPolicy(.accessory)
                Controller.shared.windowVisible = false
            }
        }
        nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let w = note.object as? NSWindow, Self.isMainWindow(w) else { return }
            MainActor.assumeIsolated {
                NSApp.setActivationPolicy(.regular)
                Controller.shared.windowVisible = true
            }
        }
    }

    static func isMainWindow(_ w: NSWindow) -> Bool {
        w.styleMask.contains(.titled) && w.sheetParent == nil && !(w is NSPanel)
    }
}

// MARK: - Menu bar menu

struct MenuBarView: View {
    @EnvironmentObject var c: Controller
    @Environment(\.openWindow) private var openWindow

    private var installed: [AppEntry] {
        c.library.apps.filter(\.isInstalled).sorted { ($0.expiresAt ?? .distantPast) < ($1.expiresAt ?? .distantPast) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(c.connected ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
                Text(c.connected ? tr("%@ connected · %@", c.device?.name ?? "iPhone", c.device?.wired == true ? "USB" : "Wi-Fi")
                                 : tr("iPhone not reachable"))
                    .font(.headline)
                Spacer()
            }

            if c.hotspotRunning || c.busyID != nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(c.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }

            if installed.isEmpty {
                Text(tr("No apps installed")).font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(installed) { app in
                        HStack(spacing: 10) {
                            AppIconView(app: app, size: 26)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            ExpiryLabel(app: app)
                        }
                    }
                }
            }

            Divider()

            MenuRow(title: tr("Open launcher"), icon: "square.grid.2x2") {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            if c.connected {
                MenuRow(title: tr("Renew all now"), icon: "arrow.clockwise") { Task { await c.renewAll(all: true) } }
                    .disabled(c.busyID != nil || installed.isEmpty)
            } else if !c.hotspotSSID.isEmpty {
                MenuRow(title: tr("Renew via Personal Hotspot"), icon: "personalhotspot") { Task { await c.runHotspotCycle(renewEverything: true) } }
                    .disabled(c.hotspotRunning || installed.isEmpty)
            }
            Divider()
            if case .available(let v, _, _) = c.updater.state {
                MenuRow(title: tr("Install version %@", v), icon: "arrow.down.circle.fill") { Task { await c.updater.installAvailableUpdate() } }
            } else {
                MenuRow(title: tr("Check for updates"), icon: "arrow.down.circle") { Task { await c.updater.check() } }
                    .disabled(c.updater.isBusy)
            }
            Text(c.updater.summary).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
            MenuRow(title: tr("Quit"), icon: "power") { NSApp.terminate(nil) }
        }
        .padding(14)
        .frame(width: 290)
    }
}

struct MenuRow: View {
    let title: String
    let icon: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 18)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(hover && enabled ? Color.accentColor.opacity(0.85) : .clear))
            .foregroundStyle(hover && enabled ? Color.white : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .opacity(enabled ? 1 : 0.4)
    }
}
