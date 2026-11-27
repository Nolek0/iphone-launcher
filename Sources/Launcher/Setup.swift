import SwiftUI
import AppKit

/// The one-time steps a Mac + iPhone need before the launcher can install anything.
enum SetupStep: String, CaseIterable, Identifiable {
    case xcode, account, trust, devMode, network, trustProfile
    var id: String { rawValue }

    enum Kind { case required, optional, afterInstall }
    var kind: Kind {
        switch self {
        case .network: return .optional
        case .trustProfile: return .afterInstall
        default: return .required
        }
    }

    var icon: String {
        switch self {
        case .xcode: return "hammer.fill"
        case .account: return "person.crop.circle.badge.checkmark"
        case .trust: return "cable.connector"
        case .devMode: return "wrench.and.screwdriver.fill"
        case .network: return "wifi"
        case .trustProfile: return "checkmark.shield.fill"
        }
    }

    var title: String {
        switch self {
        case .xcode: return tr("Install Xcode")
        case .account: return tr("Sign in to Xcode with your Apple ID")
        case .trust: return tr("Plug in the iPhone and trust this Mac")
        case .devMode: return tr("Turn on Developer Mode")
        case .network: return tr("Allow the connection over the network")
        case .trustProfile: return tr("Trust your Apple ID on the iPhone")
        }
    }

    var why: String {
        switch self {
        case .xcode: return tr("Free app from Apple. The launcher uses it to sign your apps and talk to the iPhone.")
        case .account: return tr("A free Apple ID is enough. Your apps get signed with it (7 days, then the launcher renews them).")
        case .trust: return tr("Needed once, with a cable. Without it, no Mac can send apps to the iPhone, not even over Wi-Fi.")
        case .devMode: return tr("Since iOS 16, apps signed with a free account don't open without it.")
        case .network: return tr("Only for the Personal Hotspot mode. Over USB you don't need it.")
        case .trustProfile: return tr("After the first install, the app shows “Untrusted Developer” until you do this.")
        }
    }

    var instructions: [String] {
        switch self {
        case .xcode: return [
            tr("Open the App Store and search for “Xcode”."),
            tr("Click Get, then Install (it's big: plan 15–40 min)."),
            tr("Open Xcode once, accept the license and let it install the iOS components."),
        ]
        case .account: return [
            tr("In Xcode, open the Xcode menu → Settings…"),
            tr("Go to the Accounts tab."),
            tr("Click + at the bottom left, choose Apple ID, then sign in."),
            tr("Your “Personal Team” shows up: that's it."),
        ]
        case .trust: return [
            tr("Plug the iPhone into the Mac with a cable."),
            tr("Unlock the iPhone: a “Trust This Computer?” alert shows up."),
            tr("Tap Trust and enter your iPhone passcode."),
        ]
        case .devMode: return [
            tr("On the iPhone: Settings → Privacy & Security."),
            tr("Scroll to the bottom and tap Developer Mode."),
            tr("Turn it on and tap Restart."),
            tr("After the restart, unlock the iPhone and tap Turn On."),
        ]
        case .network: return [
            tr("With the iPhone plugged in, in Xcode: Window → Devices and Simulators."),
            tr("Select your iPhone in the list."),
            tr("Tick “Connect via network”."),
        ]
        case .trustProfile: return [
            tr("On the iPhone: Settings → General → VPN & Device Management."),
            tr("Tap your Apple ID under “Developer App”."),
            tr("Tap Trust, then Trust again."),
        ]
        }
    }
}

/// Checks which steps are done. Refreshed every few seconds while the guide is open.
@MainActor
final class SetupChecker: ObservableObject {
    @Published private(set) var done: [SetupStep: Bool] = [:]
    @Published private(set) var checked = false

    func isDone(_ s: SetupStep) -> Bool { done[s] == true }

    var missingRequired: [SetupStep] { SetupStep.allCases.filter { $0.kind == .required && !isDone($0) } }
    var allRequiredDone: Bool { checked && missingRequired.isEmpty }

    func refresh(device: PhoneDevice?) async {
        var d: [SetupStep: Bool] = [:]
        let xcode = XcodeLocator.isInstalled
        d[.xcode] = xcode
        d[.account] = xcode ? (await Signer.xcodeTeamID() != nil) : false
        d[.trust] = device?.paired == true
        d[.devMode] = device?.paired == true && device?.developerMode == true
        if d != done { done = d }
        if !checked { checked = true }
    }

    /// Helper button for a step (opens the right app), if there is one.
    static func helper(for step: SetupStep) -> (title: String, action: () -> Void)? {
        switch step {
        case .xcode:
            return (tr("Open the App Store"), {
                NSWorkspace.shared.open(URL(string: "macappstore://apps.apple.com/app/xcode/id497799835")!)
            })
        case .account, .network:
            return (tr("Open Xcode"), {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
                    NSWorkspace.shared.openApplication(at: url, configuration: .init())
                }
            })
        default:
            return nil
        }
    }
}
