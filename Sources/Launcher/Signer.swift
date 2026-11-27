import Foundation

/// Re-signs an IPA with your Apple account (the one signed in to Xcode), then installs it on the iPhone.
enum Signer {
    struct Identity { let sha1: String; let team: String }

    /// Team ID of the Apple ID signed in to Xcode (Xcode › Settings › Accounts), even before any certificate exists.
    static func xcodeTeamID() async -> String? {
        let out = (try? await Shell.run("/usr/bin/defaults", ["read", "com.apple.dt.Xcode", "IDEProvisioningTeamByIdentifier"])) ?? ""
        guard let r = out.range(of: #"teamID = "?([A-Z0-9]{10})"#, options: .regularExpression) else { return nil }
        return String(out[r].filter { $0.isLetter || $0.isNumber }.suffix(10))
    }

    /// The "Apple Development" certificate in the keychain, if there is one.
    static func identity() async throws -> Identity {
        let out = try await Shell.run("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"])
        guard let line = out.split(separator: "\n").first(where: { $0.contains("Apple Development") }),
              let sha = line.split(separator: " ").first(where: { $0.count == 40 }) else {
            throw ShellError(message: tr("No “Apple Development” certificate found. Open Xcode › Settings › Accounts, sign in with your Apple ID and run an app on your iPhone once."))
        }
        let pem = try await Shell.run("/usr/bin/security", ["find-certificate", "-Z", "-a", "-c", "Apple Development", "-p"])
        // Read the OU (Team ID) of the matching certificate
        let tmp = Paths.work.appendingPathComponent("cert-\(UUID().uuidString).pem")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try pem.write(to: tmp, atomically: true, encoding: .utf8)
        let subj = try await Shell.run("/usr/bin/openssl", ["x509", "-noout", "-subject", "-in", tmp.path])
        guard let r = subj.range(of: #"OU\s*=\s*([A-Z0-9]{10})"#, options: .regularExpression) else {
            throw ShellError(message: tr("Couldn't read the certificate's Team ID."))
        }
        let team = String(subj[r].suffix(10))
        return Identity(sha1: String(sha), team: team)
    }

    static func profileDirs() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent("Library/Developer/Xcode/UserData/Provisioning Profiles"),
                home.appendingPathComponent("Library/MobileDevice/Provisioning Profiles")]
    }

    static func decodeProfile(_ url: URL) async throws -> [String: Any] {
        let xml = try await Shell.run("/usr/bin/security", ["cms", "-D", "-i", url.path])
        guard let d = try PropertyListSerialization.propertyList(from: Data(xml.utf8), format: nil) as? [String: Any] else {
            throw ShellError(message: tr("Unreadable profile: %@", url.lastPathComponent))
        }
        return d
    }

    /// Deletes local profiles for this App ID so Xcode generates a fresh one (7 more days).
    static func deleteLocalProfiles(appID: String) async {
        for dir in profileDirs() {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.pathExtension == "mobileprovision" {
                if let p = try? await decodeProfile(f),
                   let ent = p["Entitlements"] as? [String: Any],
                   ent["application-identifier"] as? String == appID {
                    try? FileManager.default.removeItem(at: f)
                }
            }
        }
    }

    /// Builds a tiny Xcode project with this bundle ID: Xcode creates/downloads the provisioning profile.
    static func fetchProfile(bundleID: String, team: String, log: @escaping (String) -> Void) async throws -> URL {
        let stub = Paths.dir("Stub")
        if !FileManager.default.fileExists(atPath: stub.appendingPathComponent("Stub.xcodeproj").path) {
            guard let src = Bundle.main.resourceURL?.appendingPathComponent("Stub") else {
                throw ShellError(message: tr("Template project missing from the app."))
            }
            try? FileManager.default.removeItem(at: stub)
            try FileManager.default.copyItem(at: src, to: stub)
        }
        let dd = Paths.dir("stub-build")
        log(tr("Requesting a signing profile from Apple…"))
        try await Shell.run("/usr/bin/xcrun", [
            "xcodebuild", "-project", stub.appendingPathComponent("Stub.xcodeproj").path,
            "-scheme", "Stub", "-configuration", "Debug",
            "-destination", "generic/platform=iOS",
            "-derivedDataPath", dd.path,
            "-allowProvisioningUpdates",
            "PRODUCT_BUNDLE_IDENTIFIER=\(bundleID)", "DEVELOPMENT_TEAM=\(team)", "CODE_SIGN_STYLE=Automatic",
            "build"])
        let prof = dd.appendingPathComponent("Build/Products/Debug-iphoneos/Stub.app/embedded.mobileprovision")
        guard FileManager.default.fileExists(atPath: prof.path) else {
            throw ShellError(message: tr("Xcode didn't provide a profile for %@.", bundleID))
        }
        let copy = Paths.work.appendingPathComponent("\(bundleID).mobileprovision")
        try? FileManager.default.removeItem(at: copy)
        try FileManager.default.copyItem(at: prof, to: copy)
        return copy
    }

    /// Full pipeline. Returns (signed bundle ID, expiry date).
    static func signAndInstall(_ entry: AppEntry, udid: String, forceNewProfile: Bool,
                               log: @escaping (String) -> Void) async throws -> (String, Date) {
        let fm = FileManager.default
        // No certificate yet? Use the team of the Apple ID signed in to Xcode:
        // the first profile request below makes Xcode create the certificate by itself.
        let existing = try? await identity()
        var teamGuess = existing?.team
        if teamGuess == nil { teamGuess = await xcodeTeamID() }
        guard let team = teamGuess else {
            throw ShellError(message: tr("No Apple ID in Xcode. Open Xcode › Settings › Accounts and add your Apple ID."))
        }
        // Keep the original bundle ID if your account can use it (your own Xcode apps):
        // the iPhone then does an UPDATE and keeps the saves. Otherwise (another dev's app),
        // append your Team ID — always the same, so renewals keep the data too.
        let orig = entry.originalBundleID
        var candidates: [String]
        if let s = entry.signedBundleID {
            candidates = [s]
        } else {
            candidates = [orig]
            if !orig.hasSuffix("." + team) { candidates.append(orig + "." + team) }
        }

        let work = Paths.work.appendingPathComponent(entry.id.uuidString)
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        log(tr("Unzipping %@…", entry.name))
        try await Shell.run("/usr/bin/unzip", ["-q", entry.ipaURL.path, "-d", work.path])
        let payload = work.appendingPathComponent("Payload")
        guard let app = try fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }) else {
            throw ShellError(message: tr("No .app in the IPA."))
        }

        // Extensions (widgets, Live Activities, Watch) each need their own profile: remove them.
        for sub in ["PlugIns", "Extensions", "Watch", "com.apple.WatchPlaceholder", "SC_Info", "_CodeSignature"] {
            try? fm.removeItem(at: app.appendingPathComponent(sub))
        }

        var newID = ""
        var profileURL: URL?
        for (i, cand) in candidates.enumerated() {
            do {
                if forceNewProfile { await deleteLocalProfiles(appID: "\(team).\(cand)") }
                profileURL = try await fetchProfile(bundleID: cand, team: team, log: log)
                newID = cand
                break
            } catch {
                if i == candidates.count - 1 { throw error }
                log(tr("%@ belongs to another account, using %@…", cand, candidates[i + 1]))
            }
        }
        guard let profileURL else { throw ShellError(message: tr("No profile obtained.")) }
        let profile = try await decodeProfile(profileURL)
        guard let ents = profile["Entitlements"] as? [String: Any],
              let expiry = profile["ExpirationDate"] as? Date else {
            throw ShellError(message: tr("Incomplete profile."))
        }

        log(tr("Signing with your account…"))
        let id: Identity
        if let existing { id = existing } else { id = try await identity() }   // created by Xcode just above
        let entsURL = work.appendingPathComponent("entitlements.plist")
        try PropertyListSerialization.data(fromPropertyList: ents, format: .xml, options: 0).write(to: entsURL)
        let embedded = app.appendingPathComponent("embedded.mobileprovision")
        try? fm.removeItem(at: embedded)   // the IPA often already has one: overwrite it
        try fm.copyItem(at: profileURL, to: embedded)

        let plist = app.appendingPathComponent("Info.plist")
        try await Shell.run("/usr/libexec/PlistBuddy", ["-c", "Set :CFBundleIdentifier \(newID)", plist.path])
        _ = try? await Shell.run("/usr/libexec/PlistBuddy", ["-c", "Delete :UISupportedDevices", plist.path])

        // Sign embedded frameworks / dylibs first, then the app
        let fw = app.appendingPathComponent("Frameworks")
        if let items = try? fm.contentsOfDirectory(at: fw, includingPropertiesForKeys: nil) {
            for item in items where ["framework", "dylib"].contains(item.pathExtension) {
                try await Shell.run("/usr/bin/codesign", ["-f", "-s", id.sha1, "--timestamp=none", item.path])
            }
        }
        try await Shell.run("/usr/bin/codesign", ["-f", "-s", id.sha1, "--timestamp=none", "--entitlements", entsURL.path, app.path])

        log(tr("Installing on the iPhone…"))
        try await Shell.run("/usr/bin/xcrun", ["devicectl", "device", "install", "app", "--device", udid, app.path])
        return (newID, expiry)
    }

    static func uninstall(bundleID: String, udid: String) async throws {
        try await Shell.run("/usr/bin/xcrun", ["devicectl", "device", "uninstall", "app", "--device", udid, bundleID])
    }
}
