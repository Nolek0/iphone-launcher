import Foundation
import Security

/// Switches the Mac to the iPhone's Personal Hotspot, then back to the usual network.
/// Needed when the usual Wi-Fi (eduroam, dorms…) isolates devices from each other.
enum Hotspot {
    static let keychainService = "local.iphonelauncher.hotspot.v2"

    // MARK: Password (macOS Keychain)

    static func savePassword(_ pw: String, ssid: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: keychainService,
                                   kSecAttrAccount as String: ssid]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(pw.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func password(ssid: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: keychainService,
                                kSecAttrAccount as String: ssid,
                                kSecReturnData as String: true,
                                // Never show a blocking Keychain dialog: if access is denied, return nil
                                kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    // MARK: Network

    static func wifiDevice() async -> String {
        let out = (try? await Shell.run("/usr/sbin/networksetup", ["-listallhardwareports"])) ?? ""
        let lines = out.components(separatedBy: "\n")
        if let i = lines.firstIndex(where: { $0.contains("Wi-Fi") || $0.contains("AirPort") }), i + 1 < lines.count,
           let dev = lines[i + 1].components(separatedBy: ": ").last, !dev.isEmpty {
            return dev.trimmingCharacters(in: .whitespaces)
        }
        return "en0"
    }

    /// Wi-Fi networks remembered by the Mac (to pick the iPhone's one).
    static func preferredNetworks() async -> [String] {
        let dev = await wifiDevice()
        let out = (try? await Shell.run("/usr/sbin/networksetup", ["-listpreferredwirelessnetworks", dev])) ?? ""
        return out.components(separatedBy: "\n").dropFirst()
            .filter { $0.hasPrefix("\t") }
            .map { String($0.dropFirst()) }
    }

    static func gateway() async -> String? {
        let out = (try? await Shell.run("/sbin/route", ["-n", "get", "default"])) ?? ""
        return out.components(separatedBy: "\n").first { $0.contains("gateway:") }?
            .components(separatedBy: "gateway:").last?.trimmingCharacters(in: .whitespaces)
    }

    /// The iPhone Personal Hotspot always uses the 172.20.10.x subnet
    static func isOnHotspot() async -> Bool { (await gateway())?.hasPrefix("172.20.10.") == true }

    static func join(ssid: String, password: String) async throws {
        let dev = await wifiDevice()
        var lastOut = ""
        for attempt in 1...3 {
            let out: String
            do { out = try await Shell.run("/usr/sbin/networksetup", ["-setairportnetwork", dev, ssid, password], timeout: 25) }
            catch { out = error.localizedDescription }
            lastOut = out.replacingOccurrences(of: password, with: "••••").trimmingCharacters(in: .whitespacesAndNewlines)
            if !out.localizedCaseInsensitiveContains("fail") && !out.localizedCaseInsensitiveContains("error") {
                for _ in 0..<15 {
                    if await isOnHotspot() { return }
                    try await Task.sleep(for: .seconds(1))
                }
            }
            if attempt < 3 { try await Task.sleep(for: .seconds(5)) }
        }
        throw ShellError(message: tr("Couldn't join “%@”. On the iPhone, check Settings → Personal Hotspot → “Allow Others to Join”, and that the saved password is right.\n\nmacOS said: %@", ssid.trimmingCharacters(in: .whitespaces), lastOut.isEmpty ? tr("nothing") : lastOut))
    }

    /// 1) Click the iPhone in the Wi-Fi menu (wakes up the hotspot, no password needed).
    /// 2) Otherwise, regular join with the saved password.
    @MainActor
    static func connect(ssid: String, password: String?) async throws {
        var firstError: String?
        if InstantHotspot.isTrusted() {
            do {
                try await InstantHotspot.activate(hotspotName: ssid)
                for _ in 0..<40 {
                    if await isOnHotspot() { return }
                    try await Task.sleep(for: .seconds(1))
                }
                firstError = tr("Clicked “%@” in the Wi-Fi menu, but the Mac didn't connect.", ssid.trimmingCharacters(in: .whitespaces))
            } catch {
                firstError = error.localizedDescription
            }
        }
        if let password {
            do { try await join(ssid: ssid, password: password); return }
            catch {
                throw ShellError(message: [firstError, error.localizedDescription].compactMap { $0 }.joined(separator: "\n\n"))
            }
        }
        throw ShellError(message: firstError ?? InstantHotspot.Failure.notTrusted.localizedDescription)
    }

    /// Turns Wi-Fi off and on: macOS rejoins the usual network by itself.
    static func leave() async {
        let dev = await wifiDevice()
        _ = try? await Shell.run("/usr/sbin/networksetup", ["-setairportpower", dev, "off"])
        try? await Task.sleep(for: .seconds(2))
        _ = try? await Shell.run("/usr/sbin/networksetup", ["-setairportpower", dev, "on"])
    }
}
