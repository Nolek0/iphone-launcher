import SwiftUI
import AppKit
import Combine

// MARK: - Setup guide window

struct SetupGuideView: View {
    @EnvironmentObject var c: Controller
    @Environment(\.dismiss) private var dismiss
    @State private var selected: SetupStep = .xcode
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private var steps: [SetupStep] { SetupStep.allCases }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                Divider()
                detail
            }
            Divider()
            footer
        }
        .frame(width: 750, height: 540)   // fits inside the main window (min 760×560)
        .onAppear {
            selected = c.setup.missingRequired.first ?? .xcode
            Task { await c.setup.refresh(device: c.device) }
        }
        .onReceive(timer) { _ in
            c.monitor.refresh()
            Task { await c.setup.refresh(device: c.device) }
        }
        .onChange(of: c.setup.isDone(selected)) { _, nowDone in
            // Step just completed: move on to the next missing one
            if nowDone, selected.kind == .required, let next = c.setup.missingRequired.first {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { withAnimation { selected = next } }
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Setup guide")).font(.title2.bold())
            Text(tr("One time only: about 10 minutes, plus the Xcode download."))
                .font(.caption).foregroundStyle(.secondary)
                .padding(.bottom, 10)
            ForEach(Array(steps.enumerated()), id: \.element) { i, step in
                Button { withAnimation(.easeInOut(duration: 0.2)) { selected = step } } label: {
                    HStack(spacing: 10) {
                        statusIcon(step, number: i + 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.title).font(.callout.weight(selected == step ? .semibold : .regular))
                                .multilineTextAlignment(.leading)
                            if step.kind != .required {
                                Text(step.kind == .optional ? tr("Optional") : tr("After the first install"))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(selected == step ? Color.accentColor.opacity(0.15) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(16)
        .frame(width: 230)
        .background(.bar.opacity(0.5))
    }

    @ViewBuilder
    private func statusIcon(_ step: SetupStep, number: Int) -> some View {
        if c.setup.isDone(step) {
            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
        } else {
            ZStack {
                Circle().strokeBorder(step.kind == .required ? Color.orange : Color.secondary, lineWidth: 1.5)
                Text("\(number)").font(.caption.weight(.bold)).foregroundStyle(step.kind == .required ? Color.orange : Color.secondary)
            }
            .frame(width: 22, height: 22)
        }
    }

    // MARK: Detail

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: selected.icon).font(.title).foregroundStyle(Color.accentColor).frame(width: 36)
                    Text(selected.title).font(.title2.bold())
                    Spacer()
                    stepBadge
                }
                Text(selected.why).foregroundStyle(.secondary)

                DemoPlayer(step: selected)
                    .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(selected.instructions.enumerated()), id: \.offset) { i, line in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(Color.accentColor))
                            Text(line).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let helper = SetupChecker.helper(for: selected) {
                    Button(helper.title, action: helper.action).buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .id(selected)
        }
    }

    @ViewBuilder
    private var stepBadge: some View {
        let done = c.setup.isDone(selected)
        let (text, color): (String, Color) = {
            if done { return (tr("Done"), .green) }
            switch selected.kind {
            case .required: return (tr("To do"), .orange)
            case .optional: return (tr("Optional"), .secondary)
            case .afterInstall: return (tr("After the first install"), .secondary)
            }
        }()
        Text(text).font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.15))).foregroundStyle(color)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if c.setup.allRequiredDone {
                Label(tr("All set! You can install your apps."), systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green).font(.callout.weight(.medium))
            } else {
                Button(tr("Skip for now")) {
                    UserDefaults.standard.set(true, forKey: "setupSkipped")
                    dismiss()
                }
                Text(tr("You can open this guide again in Settings.")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(tr("Previous")) { move(-1) }.disabled(selected == steps.first)
            if selected == steps.last || c.setup.allRequiredDone {
                Button(tr("Close")) { dismiss() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Button(tr("Next")) { move(1) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func move(_ delta: Int) {
        guard let i = steps.firstIndex(of: selected) else { return }
        let j = min(max(i + delta, 0), steps.count - 1)
        withAnimation(.easeInOut(duration: 0.2)) { selected = steps[j] }
    }
}

// MARK: - Animated demo engine

/// One frame of a demo: what the mock screen shows (flags), where the pointer goes, and the caption.
struct DemoFrame {
    let caption: String
    let target: String?
    let flags: Set<String>
}

private struct DemoTargetKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks a mock element the pointer can move to.
    func demoTarget(_ id: String) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: DemoTargetKey.self, value: [id: g.frame(in: .named("demo"))])
        })
    }
}

/// Plays a looping mini "video": a mock screen, a pointer moving to where to click, a click ripple and a caption.
struct DemoPlayer: View {
    let step: SetupStep
    @State private var index = 0
    @State private var rects: [String: CGRect] = [:]
    @State private var pointer = CGPoint(x: 300, y: 190)
    @State private var ripple = false

    private var frames: [DemoFrame] { DemoScenes.frames(for: step) }
    private var frame: DemoFrame { frames[min(index, frames.count - 1)] }

    var body: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                DemoScenes.scene(for: step, flags: frame.flags)
                    .frame(width: 440, height: 250)
                    .animation(.easeInOut(duration: 0.25), value: frame.flags)
                if frame.target != nil {
                    Circle().stroke(Color.accentColor, lineWidth: 3)
                        .frame(width: ripple ? 46 : 8, height: ripple ? 46 : 8)
                        .opacity(ripple ? 0 : 0.9)
                        .position(pointer)
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.black)
                        .shadow(color: .white, radius: 0.5)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .position(x: pointer.x + 7, y: pointer.y + 10)
                }
            }
            .frame(width: 440, height: 250)
            .coordinateSpace(name: "demo")
            .onPreferenceChange(DemoTargetKey.self) { rects = $0 }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04)))

            HStack(spacing: 8) {
                Text("\(index + 1)/\(frames.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(frame.caption).font(.callout.weight(.medium))
            }
            .frame(height: 20)
            HStack(spacing: 5) {
                ForEach(0..<frames.count, id: \.self) { i in
                    Capsule().fill(i == index ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: i == index ? 16 : 6, height: 6)
                }
            }
        }
        .task(id: step) { await play() }
    }

    private func play() async {
        index = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))   // let the mock lay out
            if let t = frame.target, let r = rects[t] {
                withAnimation(.easeInOut(duration: 0.7)) { pointer = CGPoint(x: r.midX, y: r.midY) }
                try? await Task.sleep(for: .milliseconds(800))
                ripple = false
                withAnimation(.easeOut(duration: 0.5)) { ripple = true }
            }
            try? await Task.sleep(for: .milliseconds(1700))
            if Task.isCancelled { return }
            ripple = false
            index = (index + 1) % frames.count
            if index == 0 { try? await Task.sleep(for: .milliseconds(600)) }
        }
    }
}

// MARK: - Mock building blocks

private struct MacWindow<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.8)).frame(width: 7, height: 7) }
                Spacer()
                Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Color.clear.frame(width: 31, height: 1)
            }
            .padding(.horizontal, 8).frame(height: 20)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.9))
            Divider()
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
    }
}

private struct MacMenuBar: View {
    let menuTitle: String
    let open: Bool
    let items: [(id: String?, text: String)]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "apple.logo").font(.system(size: 10))
                Text(menuTitle).font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3).fill(open ? Color.accentColor.opacity(0.3) : .clear))
                    .demoTarget("menu")
                Text("File").font(.system(size: 10))
                Text("Edit").font(.system(size: 10))
                Spacer()
            }
            .padding(.horizontal, 10).frame(height: 18)
            .background(.ultraThinMaterial)
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        if let id = item.id {
                            Text(item.text).font(.system(size: 10)).padding(.horizontal, 10).padding(.vertical, 3)
                                .frame(maxWidth: .infinity, alignment: .leading).demoTarget(id)
                        } else {
                            Text(item.text).font(.system(size: 10)).foregroundStyle(.secondary)
                                .padding(.horizontal, 10).padding(.vertical, 3)
                        }
                    }
                }
                .frame(width: 170)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .windowBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
                .shadow(radius: 4)
                .padding(.leading, 26)
            }
        }
    }
}

private struct Phone<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black)
            VStack(spacing: 0) {
                Capsule().fill(Color.black).frame(width: 34, height: 9).padding(.top, 6)
                content().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(4)
        }
        .frame(width: 122, height: 236)
    }
}

private struct PhoneList: View {
    let header: String
    let rows: [(id: String?, text: String)]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(header).font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 6)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    HStack {
                        Text(row.text).font(.system(size: 8))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 6)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 7).padding(.vertical, 5)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .modifier(OptionalTarget(id: row.id))
                    if i < rows.count - 1 { Divider().padding(.leading, 7) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(.horizontal, 5)
            Spacer()
        }
    }
}

private struct OptionalTarget: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.demoTarget(id) } else { content }
    }
}

private struct PhoneAlert: View {
    let title: String
    let message: String
    let buttons: [(id: String?, text: String, bold: Bool)]
    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
            VStack(spacing: 0) {
                VStack(spacing: 3) {
                    Text(title).font(.system(size: 8, weight: .bold)).multilineTextAlignment(.center)
                    if !message.isEmpty { Text(message).font(.system(size: 6.5)).multilineTextAlignment(.center) }
                }
                .padding(7)
                ForEach(Array(buttons.enumerated()), id: \.offset) { _, b in
                    Divider()
                    Text(b.text).font(.system(size: 8, weight: b.bold ? .bold : .regular)).foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                        .modifier(OptionalTarget(id: b.id))
                }
            }
            .frame(width: 96)
            .background(RoundedRectangle(cornerRadius: 9).fill(.regularMaterial))
        }
    }
}

// MARK: - Scenes

enum DemoScenes {
    static func frames(for step: SetupStep) -> [DemoFrame] {
        switch step {
        case .xcode: return [
            DemoFrame(caption: tr("Search for “Xcode” in the App Store"), target: "search", flags: []),
            DemoFrame(caption: tr("Click Get"), target: "get", flags: ["typed"]),
            DemoFrame(caption: tr("When it's downloaded, click Open"), target: "get", flags: ["typed", "installed"]),
            DemoFrame(caption: tr("Tick iOS and click Install"), target: "install", flags: ["typed", "installed", "components"]),
        ]
        case .account: return [
            DemoFrame(caption: tr("Click the Xcode menu"), target: "menu", flags: []),
            DemoFrame(caption: tr("Choose Settings…"), target: "settingsItem", flags: ["menuOpen"]),
            DemoFrame(caption: tr("Open the Accounts tab"), target: "tab", flags: ["settings"]),
            DemoFrame(caption: tr("Click +"), target: "plus", flags: ["settings", "accounts"]),
            DemoFrame(caption: tr("Choose Apple ID → Continue, then sign in"), target: "continue", flags: ["settings", "accounts", "sheet"]),
            DemoFrame(caption: tr("Done: your Personal Team shows up"), target: "row", flags: ["settings", "accounts", "signedIn"]),
        ]
        case .trust: return [
            DemoFrame(caption: tr("Plug the iPhone in with a cable"), target: "port", flags: []),
            DemoFrame(caption: tr("Unlock it and tap Trust"), target: "trust", flags: ["plugged", "alert"]),
            DemoFrame(caption: tr("Enter your passcode"), target: "passcode", flags: ["plugged", "passcode"]),
            DemoFrame(caption: tr("Done: the launcher sees the iPhone"), target: nil, flags: ["plugged", "ok"]),
        ]
        case .devMode: return [
            DemoFrame(caption: tr("Settings → Privacy & Security"), target: "privacy", flags: []),
            DemoFrame(caption: tr("Tap Developer Mode (at the bottom)"), target: "devmode", flags: ["privacy"]),
            DemoFrame(caption: tr("Turn it on"), target: "toggle", flags: ["devmode"]),
            DemoFrame(caption: tr("Tap Restart"), target: "restart", flags: ["devmode", "on", "restart"]),
            DemoFrame(caption: tr("After the restart, tap Turn On"), target: "turnon", flags: ["after"]),
        ]
        case .network: return [
            DemoFrame(caption: tr("Click the Window menu"), target: "menu", flags: []),
            DemoFrame(caption: tr("Choose Devices and Simulators"), target: "devicesItem", flags: ["menuOpen"]),
            DemoFrame(caption: tr("Select your iPhone"), target: "device", flags: ["window"]),
            DemoFrame(caption: tr("Tick Connect via network"), target: "check", flags: ["window", "selected"]),
            DemoFrame(caption: tr("Done"), target: nil, flags: ["window", "selected", "checked"]),
        ]
        case .trustProfile: return [
            DemoFrame(caption: tr("Settings → General"), target: "general", flags: []),
            DemoFrame(caption: tr("Tap VPN & Device Management"), target: "vpn", flags: ["general"]),
            DemoFrame(caption: tr("Tap your Apple ID"), target: "dev", flags: ["vpn"]),
            DemoFrame(caption: tr("Tap Trust"), target: "trustBtn", flags: ["profile"]),
            DemoFrame(caption: tr("Confirm with Trust"), target: "trust2", flags: ["profile", "alert"]),
        ]
        }
    }

    @ViewBuilder
    static func scene(for step: SetupStep, flags: Set<String>) -> some View {
        switch step {
        case .xcode: AppStoreScene(flags: flags)
        case .account: XcodeAccountScene(flags: flags)
        case .trust: TrustScene(flags: flags)
        case .devMode: DevModeScene(flags: flags)
        case .network: NetworkScene(flags: flags)
        case .trustProfile: TrustProfileScene(flags: flags)
        }
    }
}

private struct AppStoreScene: View {
    let flags: Set<String>
    var body: some View {
        MacWindow(title: "App Store") {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<5, id: \.self) { _ in Capsule().fill(Color.secondary.opacity(0.2)).frame(width: 50, height: 5) }
                    Spacer()
                }
                .padding(10).frame(width: 80).background(Color.primary.opacity(0.04))
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").font(.system(size: 9))
                        Text(flags.contains("typed") ? "Xcode" : tr("Search")).font(.system(size: 10))
                            .foregroundStyle(flags.contains("typed") ? .primary : .secondary)
                        Spacer()
                    }
                    .padding(5).frame(width: 150)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
                    .demoTarget("search")
                    if flags.contains("typed") {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [.blue, .cyan], startPoint: .top, endPoint: .bottom))
                                .frame(width: 34, height: 34)
                                .overlay(Image(systemName: "hammer.fill").foregroundStyle(.white).font(.system(size: 15)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Xcode").font(.system(size: 11, weight: .semibold))
                                Text(tr("Developer Tools")).font(.system(size: 8)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(flags.contains("installed") ? tr("Open") : tr("Get"))
                                .font(.system(size: 9, weight: .bold)).foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 10).padding(.vertical, 3)
                                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                                .demoTarget("get")
                        }
                    }
                    Spacer()
                }
                .padding(12)
            }
        }
        .overlay {
            if flags.contains("components") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Choose the platforms to develop for")).font(.system(size: 10, weight: .semibold))
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.square.fill").foregroundStyle(Color.accentColor).font(.system(size: 10))
                        Text("iOS").font(.system(size: 10))
                    }
                    HStack { Spacer(); Text(tr("Install")).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(Color.accentColor)).demoTarget("install") }
                }
                .padding(12).frame(width: 210)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
                .shadow(radius: 8)
            }
        }
        .padding(16)
    }
}

private struct XcodeAccountScene: View {
    let flags: Set<String>
    var body: some View {
        ZStack(alignment: .top) {
            if flags.contains("settings") {
                MacWindow(title: tr("Accounts")) {
                    VStack(spacing: 0) {
                        HStack(spacing: 14) {
                            ForEach([("General", false), ("Accounts", true), ("Behaviors", false)], id: \.0) { name, isAccounts in
                                VStack(spacing: 2) {
                                    Image(systemName: isAccounts ? "at" : "gearshape").font(.system(size: 11))
                                    Text(tr(name)).font(.system(size: 7))
                                }
                                .foregroundStyle(isAccounts && flags.contains("accounts") ? Color.accentColor : .secondary)
                                .modifier(OptionalTarget(id: isAccounts ? "tab" : nil))
                            }
                        }
                        .padding(.vertical, 5)
                        Divider()
                        HStack(spacing: 0) {
                            VStack(spacing: 0) {
                                if flags.contains("signedIn") {
                                    HStack(spacing: 5) {
                                        Image(systemName: "person.crop.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text("Apple ID").font(.system(size: 8, weight: .semibold))
                                            Text(tr("Personal Team")).font(.system(size: 7)).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .padding(5).background(Color.accentColor.opacity(0.15)).demoTarget("row")
                                }
                                Spacer()
                                HStack {
                                    Text("+").font(.system(size: 12, weight: .bold)).frame(width: 16).demoTarget("plus")
                                    Text("−").font(.system(size: 12)).foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(4)
                            }
                            .frame(width: 130)
                            .background(Color.primary.opacity(0.04))
                            Spacer()
                        }
                        .opacity(flags.contains("accounts") ? 1 : 0.3)
                    }
                }
                .padding(.top, 28).padding(.horizontal, 30).padding(.bottom, 14)
            }
            MacMenuBar(menuTitle: "Xcode", open: flags.contains("menuOpen"),
                       items: [(nil, tr("About Xcode")), ("settingsItem", tr("Settings…")), (nil, tr("Hide Xcode")), (nil, tr("Quit Xcode"))])
        }
        .overlay {
            if flags.contains("sheet") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Select the type of account you'd like to add:")).font(.system(size: 9, weight: .semibold))
                    HStack(spacing: 5) {
                        Image(systemName: "apple.logo").font(.system(size: 10))
                        Text("Apple ID").font(.system(size: 9))
                        Spacer()
                    }
                    .padding(4).background(RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.2)))
                    HStack(spacing: 5) {
                        Image(systemName: "server.rack").font(.system(size: 10)).foregroundStyle(.secondary)
                        Text("GitHub").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                    HStack { Spacer(); Text(tr("Continue")).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(Color.accentColor)).demoTarget("continue") }
                }
                .padding(12).frame(width: 220)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
                .shadow(radius: 8)
            }
        }
    }
}

private struct TrustScene: View {
    let flags: Set<String>
    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "laptopcomputer").font(.system(size: 90, weight: .thin)).foregroundStyle(.secondary)
                .padding(.leading, 30)
            Rectangle().fill(flags.contains("plugged") ? Color.primary.opacity(0.6) : Color.primary.opacity(0.12))
                .frame(height: 3).frame(maxWidth: .infinity)
                .offset(y: 60)
            Phone {
                ZStack {
                    VStack(spacing: 4) {
                        Text("9:41").font(.system(size: 26, weight: .thin))
                        if flags.contains("ok") {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 28)).foregroundStyle(.green).padding(.top, 20)
                        }
                        Spacer()
                    }
                    .padding(.top, 20)
                    if flags.contains("alert") {
                        PhoneAlert(title: tr("Trust This Computer?"),
                                   message: tr("Your settings and data will be accessible from this computer."),
                                   buttons: [("trust", tr("Trust"), true), (nil, tr("Don't Trust"), false)])
                    }
                    if flags.contains("passcode") {
                        VStack(spacing: 8) {
                            Text(tr("Enter Passcode")).font(.system(size: 9, weight: .semibold))
                            HStack(spacing: 5) { ForEach(0..<6, id: \.self) { _ in Circle().strokeBorder(Color.primary).frame(width: 7, height: 7) } }
                                .demoTarget("passcode")
                            Spacer()
                        }
                        .padding(.top, 30)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .windowBackgroundColor))
                    }
                    VStack { Spacer(); Capsule().fill(Color.secondary).frame(width: 14, height: 3).demoTarget("port") }
                }
            }
            .padding(.trailing, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DevModeScene: View {
    let flags: Set<String>
    var body: some View {
        Phone {
            ZStack {
                if flags.contains("devmode") || flags.contains("after") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("Developer Mode")).font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.top, 6)
                        HStack {
                            Text(tr("Developer Mode")).font(.system(size: 8))
                            Spacer()
                            Capsule().fill(flags.contains("on") || flags.contains("after") ? Color.green : Color.secondary.opacity(0.3))
                                .frame(width: 22, height: 13)
                                .overlay(Circle().fill(.white).frame(width: 11)
                                    .offset(x: flags.contains("on") || flags.contains("after") ? 4.5 : -4.5))
                                .demoTarget("toggle")
                        }
                        .padding(7).background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
                        .padding(.horizontal, 5)
                        Spacer()
                    }
                } else if flags.contains("privacy") {
                    PhoneList(header: tr("Privacy & Security"),
                              rows: [(nil, tr("Location Services")), (nil, tr("Tracking")), (nil, tr("Contacts")),
                                     (nil, tr("Photos")), (nil, tr("Lockdown Mode")), ("devmode", tr("Developer Mode"))])
                } else {
                    PhoneList(header: tr("Settings"),
                              rows: [(nil, "Wi-Fi"), (nil, "Bluetooth"), (nil, tr("General")),
                                     (nil, tr("Battery")), ("privacy", tr("Privacy & Security"))])
                }
                if flags.contains("restart") {
                    PhoneAlert(title: tr("Turn On Developer Mode?"), message: tr("Your iPhone needs to restart."),
                               buttons: [("restart", tr("Restart"), true), (nil, tr("Cancel"), false)])
                }
                if flags.contains("after") {
                    PhoneAlert(title: tr("Turn On Developer Mode?"), message: "",
                               buttons: [("turnon", tr("Turn On"), true), (nil, tr("Cancel"), false)])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct NetworkScene: View {
    let flags: Set<String>
    var body: some View {
        ZStack(alignment: .top) {
            if flags.contains("window") {
                MacWindow(title: tr("Devices and Simulators")) {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Devices").uppercased()).font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                            HStack(spacing: 4) {
                                Image(systemName: "iphone").font(.system(size: 10))
                                Text("iPhone").font(.system(size: 9))
                                Spacer()
                            }
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: 4).fill(flags.contains("selected") ? Color.accentColor.opacity(0.25) : .clear))
                            .demoTarget("device")
                            Spacer()
                        }
                        .padding(8).frame(width: 110).background(Color.primary.opacity(0.04))
                        VStack(alignment: .leading, spacing: 8) {
                            if flags.contains("selected") {
                                Text("iPhone").font(.system(size: 12, weight: .bold))
                                Text("iOS · iPhone").font(.system(size: 8)).foregroundStyle(.secondary)
                                HStack(spacing: 5) {
                                    Image(systemName: flags.contains("checked") ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(flags.contains("checked") ? Color.accentColor : .secondary)
                                        .font(.system(size: 11)).demoTarget("check")
                                    Text(tr("Connect via network")).font(.system(size: 9))
                                }
                            }
                            Spacer()
                        }
                        .padding(10)
                        Spacer()
                    }
                }
                .padding(.top, 28).padding(.horizontal, 30).padding(.bottom, 14)
            }
            MacMenuBar(menuTitle: tr("Window"), open: flags.contains("menuOpen"),
                       items: [(nil, tr("Minimize")), (nil, tr("Zoom")), ("devicesItem", tr("Devices and Simulators")), (nil, tr("Organizer"))])
        }
    }
}

private struct TrustProfileScene: View {
    let flags: Set<String>
    var body: some View {
        Phone {
            ZStack {
                if flags.contains("profile") {
                    VStack(spacing: 8) {
                        Text(tr("Apple Development: your Apple ID")).font(.system(size: 8, weight: .semibold))
                            .multilineTextAlignment(.center).padding(.top, 10).padding(.horizontal, 6)
                        Text(tr("Trust “Apple Development”")).font(.system(size: 8)).foregroundStyle(Color.accentColor)
                            .padding(6).frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
                            .padding(.horizontal, 5).demoTarget("trustBtn")
                        Spacer()
                    }
                } else if flags.contains("vpn") {
                    PhoneList(header: tr("VPN & Device Management"),
                              rows: [(nil, "VPN"), ("dev", tr("Apple Development: your Apple ID"))])
                } else if flags.contains("general") {
                    PhoneList(header: tr("General"),
                              rows: [(nil, tr("About")), (nil, tr("Software Update")), (nil, "AirDrop"),
                                     (nil, tr("iPhone Storage")), ("vpn", tr("VPN & Device Management"))])
                } else {
                    PhoneList(header: tr("Settings"),
                              rows: [(nil, "Wi-Fi"), (nil, "Bluetooth"), ("general", tr("General")), (nil, tr("Battery"))])
                }
                if flags.contains("alert") {
                    PhoneAlert(title: tr("Trust “Apple Development”?"), message: "",
                               buttons: [("trust2", tr("Trust"), true), (nil, tr("Cancel"), false)])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
