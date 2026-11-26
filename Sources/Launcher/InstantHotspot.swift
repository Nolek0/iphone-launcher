import AppKit
import ApplicationServices

/// Clicks “iPhone” in the “Personal Hotspot” section of the macOS Wi-Fi menu,
/// exactly like by hand: it wakes up the hotspot on the iPhone (Bluetooth) and connects the Mac, no password.
/// Requires the Accessibility permission (System Settings → Privacy & Security → Accessibility).
@MainActor
enum InstantHotspot {
    static func isTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Accessibility helpers

    private static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    private static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attr(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    private static func str(_ e: AXUIElement, _ name: String) -> String { attr(e, name) as? String ?? "" }
    private static func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    private static func press(_ e: AXUIElement) -> Bool { AXUIElementPerformAction(e, kAXPressAction as CFString) == .success }
    private static func actionNames(_ e: AXUIElement) -> [String] {
        var names: CFArray?
        AXUIElementCopyActionNames(e, &names)
        return names as? [String] ?? []
    }

    private static func describe(_ e: AXUIElement) -> String {
        [str(e, kAXRoleAttribute), "title=\(str(e, kAXTitleAttribute))", "desc=\(str(e, kAXDescriptionAttribute))",
         "id=\(str(e, kAXIdentifierAttribute))", "value=\(attr(e, kAXValueAttribute).map { "\($0)" } ?? "")"].joined(separator: " | ")
    }

    private static func walk(_ root: AXUIElement, depth: Int = 0, maxDepth: Int = 14, visit: (AXUIElement, Int) -> Void) {
        visit(root, depth)
        guard depth < maxDepth else { return }
        for c in children(root) { walk(c, depth: depth + 1, maxDepth: maxDepth, visit: visit) }
    }

    /// Processes hosting the system menu bar icons (macOS 27: MenuBarAgent; before: ControlCenter).
    private static func hosts() -> [AXUIElement] {
        ["com.apple.MenuBarAgent", "com.apple.controlcenter", "com.apple.systemuiserver"].compactMap { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).first.map { AXUIElementCreateApplication($0.processIdentifier) }
        }
    }

    private static func wifiMenuItem() -> AXUIElement? {
        var byDesc: AXUIElement?
        for host in hosts() {
            guard let bar = element(host, "AXExtrasMenuBar") else { continue }
            var found: AXUIElement?
            walk(bar, maxDepth: 4) { e, _ in
                guard found == nil else { return }
                let ident = str(e, kAXIdentifierAttribute).lowercased()
                if ident.contains("menuextra.wifi") { found = e; return }
                let d = str(e, kAXDescriptionAttribute).lowercased()
                if byDesc == nil, str(e, kAXRoleAttribute) == "AXMenuBarItem", d.hasPrefix("wi-fi") || d.hasPrefix("wi‑fi") { byDesc = e }
            }
            if let found { return found }
        }
        return byDesc
    }

    /// Windows opened by the hosts (the open Wi-Fi menu is one of them).
    private static func openWindows() -> [AXUIElement] {
        hosts().flatMap { attr($0, kAXWindowsAttribute) as? [AXUIElement] ?? [] }
    }

    // MARK: Diagnostics

    /// Writes to wifi-diag.txt what the app sees once the Wi-Fi menu is open.
    static func diagnose() async {
        var out = "trusted=\(isTrusted())\n"
        if let wifi = wifiMenuItem() {
            out += "wifi item: \(describe(wifi)) actions=\(actionNames(wifi))\n"
            out += "press=\(AXUIElementPerformAction(wifi, kAXPressAction as CFString).rawValue)\n"
            try? await Task.sleep(for: .seconds(3))
            for w in openWindows() {
                out += "== window ==\n"
                walk(w) { e, d in out += String(repeating: "  ", count: d) + describe(e) + " actions=\(actionNames(e))\n" }
            }
            if !openWindows().isEmpty { _ = press(wifi) }
        } else {
            out += "icône Wi-Fi introuvable\n"
        }
        try? out.write(to: Paths.root.appendingPathComponent("wifi-diag.txt"), atomically: true, encoding: .utf8)
    }

    // MARK: Activation

    enum Failure: LocalizedError {
        case notTrusted, noWifiItem, noHotspotItem(String)
        var errorDescription: String? {
            switch self {
            case .notTrusted: return tr("The launcher doesn't have Accessibility permission (Settings → Personal Hotspot → Allow).")
            case .noWifiItem: return tr("The Wi-Fi icon isn't in the menu bar. Add it: System Settings → Control Center → Wi-Fi → Show in Menu Bar.")
            case .noHotspotItem(let n): return tr("“%@” doesn't show up in the Wi-Fi menu (Personal Hotspot section). Is the iPhone nearby, with Bluetooth on?", n)
            }
        }
    }

    /// Opens the Wi-Fi menu and clicks the iPhone under “Personal Hotspot”. Writes the menu tree to wifi-menu.txt.
    static func activate(hotspotName: String) async throws {
        guard isTrusted() else { throw Failure.notTrusted }
        guard let wifi = wifiMenuItem() else { throw Failure.noWifiItem }

        _ = press(wifi)
        let name = hotspotName.trimmingCharacters(in: .whitespaces)
        let target = name.lowercased()
        var found: AXUIElement?
        var dump = ""

        // The iPhone can take a few seconds to show up in the menu (Bluetooth)
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(500))
            dump = ""
            var candidates: [(AXUIElement, Int)] = []
            for window in openWindows() {
                walk(window) { e, depth in
                    dump += String(repeating: "  ", count: depth) + describe(e) + "\n"
                    let title = str(e, kAXTitleAttribute).lowercased()
                    let desc = str(e, kAXDescriptionAttribute).lowercased()
                    let ident = str(e, kAXIdentifierAttribute).lowercased()
                    let value = (attr(e, kAXValueAttribute) as? String ?? "").lowercased()
                    var score = 0
                    // macOS 27 : AXCheckBox id=wifi-network-'iPhone ' desc="'iPhone ', Partage de connexion, …"
                    if ident.hasPrefix("wifi-network") && ident.contains(target) { score += 20 }
                    if (desc.contains("partage de connexion") || desc.contains("hotspot")) && desc.contains(target) { score += 15 }
                    if title == target || desc == target || value == target { score += 5 }
                    if desc.hasPrefix(target) || title.hasPrefix(target) { score += 3 }
                    if ident.contains("hotspot") || ident.contains("tethering") || ident.contains("instant") { score += 5 }
                    if !ident.isEmpty && ident.contains(target.replacingOccurrences(of: " ", with: "")) { score += 4 }
                    if score >= 8 { candidates.append((e, score)) }
                }
            }
            if let best = candidates.max(by: { $0.1 < $1.1 }) { found = best.0; break }
        }
        try? dump.write(to: Paths.root.appendingPathComponent("wifi-menu.txt"), atomically: true, encoding: .utf8)

        guard let item = found else {
            if !openWindows().isEmpty { _ = press(wifi) }   // close the menu
            throw Failure.noHotspotItem(name)
        }
        // Some elements (text) aren't clickable: walk up to a clickable parent
        var el: AXUIElement? = item
        var pressed = false
        for _ in 0..<4 {
            guard let cur = el else { break }
            if press(cur) { pressed = true; break }
            el = element(cur, kAXParentAttribute)
        }
        try? await Task.sleep(for: .milliseconds(800))
        if !openWindows().isEmpty { _ = press(wifi) }   // close the menu if it stayed open
        if !pressed { throw Failure.noHotspotItem(name) }
    }
}
