import Foundation

struct PhoneDevice: Equatable {
    var udid: String
    var name: String
    var model: String
    var osVersion: String
    var connected: Bool
    var wired: Bool
    var paired: Bool
    var developerMode: Bool
}

@MainActor
final class DeviceMonitor: ObservableObject {
    @Published var device: PhoneDevice?
    @Published var checkedOnce = false
    private var timer: Timer?
    private var polling = false
    private(set) var interval: TimeInterval = 3

    /// Short interval with the window open, long in the background (less CPU).
    func start(interval: TimeInterval) {
        self.interval = interval
        timer?.invalidate()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer?.tolerance = interval / 3
    }

    func refresh() {
        guard !polling else { return }
        polling = true
        Task {
            let found = await Self.fetch()
            if found != self.device { self.device = found }
            if !self.checkedOnce { self.checkedOnce = true }
            self.polling = false
        }
    }

    nonisolated static func fetch() async -> PhoneDevice? {
        guard XcodeLocator.isInstalled else { return nil }   // no Xcode: never call xcrun
        let out = Paths.work.appendingPathComponent("devices-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: out) }
        do {
            try await Shell.run("/usr/bin/xcrun", ["devicectl", "list", "devices", "--quiet", "--json-output", out.path])
            let data = try Data(contentsOf: out)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let result = json["result"] as? [String: Any],
                  let devices = result["devices"] as? [[String: Any]] else { return nil }
            var best: PhoneDevice?
            for d in devices {
                let hw = d["hardwareProperties"] as? [String: Any] ?? [:]
                guard hw["reality"] as? String == "physical",
                      (hw["platform"] as? String) == "iOS" else { continue }
                let dp = d["deviceProperties"] as? [String: Any] ?? [:]
                let cp = d["connectionProperties"] as? [String: Any] ?? [:]
                let tunnel = cp["tunnelState"] as? String ?? "unavailable"
                let dev = PhoneDevice(
                    udid: hw["udid"] as? String ?? (d["identifier"] as? String ?? ""),
                    name: (dp["name"] as? String ?? "iPhone").trimmingCharacters(in: .whitespaces),
                    model: hw["marketingName"] as? String ?? "iPhone",
                    osVersion: dp["osVersionNumber"] as? String ?? "?",
                    connected: tunnel != "unavailable",
                    wired: (cp["transportType"] as? String) == "wired",
                    paired: (cp["pairingState"] as? String) == "paired",
                    developerMode: (dp["developerModeStatus"] as? String) == "enabled")
                if dev.connected && dev.paired { return dev }
                if best == nil || (dev.paired && best?.paired != true) { best = dev }
            }
            return best
        } catch {
            return nil
        }
    }
}
