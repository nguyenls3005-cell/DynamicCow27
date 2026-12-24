import Foundation
import Combine
import UIKit

enum DIDeviceType: String, CaseIterable, Identifiable {
    // Primary Dynamic Island layouts (kept as-is)
    case iPhoneAir      = "iPhoneAir"
    case iPhone18Pro    = "iPhone18Pro"

    // Other subtypes
    case iPhone14Pro    = "iPhone14Pro"
    case iPhone14ProMax = "iPhone14ProMax"
    case iPhone15Pro    = "iPhone15Pro"
    case iPhone15ProMax = "iPhone15ProMax"
    case iPhone16Pro    = "iPhone16Pro"
    case iPhone16ProMax = "iPhone16ProMax"
    case iPhone17Pro    = "iPhone17Pro"
    case iPhone17ProMax = "iPhone17ProMax"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .iPhoneAir:      return "iPhone Air"
        case .iPhone18Pro:    return "iPhone 18 Pro / Pro Max"
        case .iPhone14Pro:    return "iPhone 14 Pro"
        case .iPhone14ProMax: return "iPhone 14 Pro Max"
        case .iPhone15Pro:    return "iPhone 15 Pro"
        case .iPhone15ProMax: return "iPhone 15 Pro Max"
        case .iPhone16Pro:    return "iPhone 16 Pro"
        case .iPhone16ProMax: return "iPhone 16 Pro Max"
        case .iPhone17Pro:    return "iPhone 17 Pro"
        case .iPhone17ProMax: return "iPhone 17 Pro Max"
        }
    }

    /// ArtworkDeviceSubType key written into MobileGestalt
    var subtype: Int {
        switch self {
        case .iPhoneAir:      return 2736
        case .iPhone18Pro:    return 2662
        case .iPhone14Pro:    return 2556
        case .iPhone14ProMax: return 2796
        case .iPhone15Pro:    return 2556
        case .iPhone15ProMax: return 2796
        case .iPhone16Pro:    return 2622
        case .iPhone16ProMax: return 2868
        case .iPhone17Pro:    return 2622
        case .iPhone17ProMax: return 2868
        }
    }

    var canvasWidth: Int {
        switch self {
        case .iPhoneAir:      return 1260
        case .iPhone18Pro:    return 1320
        case .iPhone14Pro:    return 1179
        case .iPhone14ProMax: return 1290
        case .iPhone15Pro:    return 1179
        case .iPhone15ProMax: return 1290
        case .iPhone16Pro:    return 1206
        case .iPhone16ProMax: return 1320
        case .iPhone17Pro:    return 1206
        case .iPhone17ProMax: return 1320
        }
    }

    var canvasHeight: Int {
        switch self {
        case .iPhoneAir:      return 2736
        case .iPhone18Pro:    return 2868
        case .iPhone14Pro:    return 2556
        case .iPhone14ProMax: return 2796
        case .iPhone15Pro:    return 2556
        case .iPhone15ProMax: return 2796
        case .iPhone16Pro:    return 2622
        case .iPhone16ProMax: return 2868
        case .iPhone17Pro:    return 2622
        case .iPhone17ProMax: return 2868
        }
    }

    var isPrimary: Bool {
        self == .iPhoneAir || self == .iPhone18Pro
    }

    static var primaryCases: [DIDeviceType] { [.iPhoneAir, .iPhone18Pro] }
    static var otherCases: [DIDeviceType] {
        [.iPhone14Pro, .iPhone14ProMax, .iPhone15Pro, .iPhone15ProMax,
         .iPhone16Pro, .iPhone16ProMax, .iPhone17Pro, .iPhone17ProMax]
    }
}

final class DynamicIslandManager: ObservableObject {
    static let shared = DynamicIslandManager()

    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "di_enabled")
    @Published var deviceType: DIDeviceType =
        DIDeviceType(rawValue: UserDefaults.standard.string(forKey: "di_device") ?? "") ?? .iPhoneAir

    /// When true, only write ArtworkDeviceSubType to MobileGestalt.
    /// Does NOT write the IOKit canvas plist (no resolution / status-bar fix).
    /// Default is false → fix status bar (write iokit).
    @Published var dontFixStatusBar: Bool = UserDefaults.standard.bool(forKey: "di_dont_fix_statusbar")

    /// Live ArtworkDeviceSubType read from MobileGestalt (nil if unreadable).
    @Published var currentSubtype: Int? = nil

    /// Human label for the live subtype (e.g. "iPhone 16 Pro (2622)" or "Original (2556)").
    @Published var currentSubtypeLabel: String = "—"

    private let mgCachesDir = "/private/var/containers/Shared/SystemGroup/"
        + "systemgroup.com.apple.mobilegestaltcache/Library/Caches"
    private var mgPath: String { mgCachesDir + "/com.apple.MobileGestalt.plist" }

    private let iokitDir = "/private/var/mobile/Library/Preferences"
    private let iokitName = "com.apple.iokit.IOMobileGraphicsFamily.plist"
    private var iokitPath: String { iokitDir + "/" + iokitName }

    private var backupURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("MobileGestalt.backup")
    }

    func hasBackup() -> Bool {
        FileManager.default.fileExists(atPath: backupURL.path)
    }

    func backupInfo() -> String {
        guard hasBackup(),
              let attrs = try? FileManager.default.attributesOfItem(atPath: backupURL.path),
              let size = attrs[.size] as? UInt64,
              let date = attrs[.modificationDate] as? Date
        else { return "no backup" }
        let f = DateFormatter(); f.dateFormat = "MMM d, HH:mm"
        return "\(size) B · \(f.string(from: date))"
    }

    func setDontFixStatusBar(_ value: Bool) {
        dontFixStatusBar = value
        UserDefaults.standard.set(value, forKey: "di_dont_fix_statusbar")
        UserDefaults.standard.synchronize()
    }

    // MARK: - live MobileGestalt read

    /// Read ArtworkDeviceSubType from the live MobileGestalt cache.
    func readCurrentSubtype() -> Int? {
        // Prefer granted / symlink path; fall back to direct path without grant attempt first.
        let paths = mgCandidatePaths()
        for path in paths {
            if let n = subtypeFromPlist(at: path) {
                return n
            }
        }
        // Try grant then re-read
        _ = SandboxManager.grantMobileGestalt()
        for path in mgCandidatePaths() {
            if let n = subtypeFromPlist(at: path) {
                return n
            }
        }
        return nil
    }

    private func subtypeFromPlist(at path: String) -> Int? {
        guard let root = readValidPlist(at: path),
              let extra = root["CacheExtra"] as? [String: Any],
              let art = extra["oPeik/9e8lQWMszEjbPzng"] as? [String: Any]
        else { return nil }
        if let n = art["ArtworkDeviceSubType"] as? Int { return n }
        if let n = art["ArtworkDeviceSubType"] as? NSNumber { return n.intValue }
        return nil
    }

    /// Map a raw subtype int to a known DIDeviceType (first match wins).
    func deviceType(forSubtype n: Int) -> DIDeviceType? {
        DIDeviceType.allCases.first { $0.subtype == n }
    }

    /// Refresh published currentSubtype / label from disk. Safe to call from background then hop to main.
    func refreshFromPlist() {
        let n = readCurrentSubtype()
        let label: String
        if let n = n {
            if let t = deviceType(forSubtype: n) {
                label = "\(t.label) (\(n))"
            } else {
                label = "Original (\(n))"
            }
        } else {
            label = "—"
        }
        DispatchQueue.main.async {
            self.currentSubtype = n
            self.currentSubtypeLabel = label
            // If enabled flag is set, keep deviceType in sync with live value when possible
            if self.isEnabled, let n = n, let t = self.deviceType(forSubtype: n) {
                self.deviceType = t
            }
            print("[DI] live subtype → \(label)")
        }
    }

    private func readValidPlist(at path: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let obj = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any],
              obj["CacheExtra"] != nil
        else { return nil }
        return obj
    }

    /// Symlink path first — extension is scoped there. Direct path is fallback.
    private func mgCandidatePaths() -> [String] {
        var paths: [String] = []
        if let sym = SandboxManager.groupCachesPlistPath(), sym != mgPath {
            paths.append(sym)
        }
        paths.append(mgPath)
        return paths
    }

    // MARK: - backup / restore

    @discardableResult
    func backup(overwrite: Bool = false) -> Result<String, Error> {
        if hasBackup() && !overwrite {
            return .success("backup already exists")
        }
        do {
            guard SandboxManager.grantMobileGestalt() else {
                throw NSError(domain: "DI", code: 13,
                              userInfo: [NSLocalizedDescriptionKey: "cannot grant MobileGestalt cache access"])
            }

            var data: Data?
            for path in mgCandidatePaths() {
                if let d = try? Data(contentsOf: URL(fileURLWithPath: path)), !d.isEmpty {
                    data = d; break
                }
            }
            guard let currentData = data else {
                throw NSError(domain: "DI", code: 10,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt unreadable"])
            }
            guard let parsed = try? PropertyListSerialization.propertyList(
                    from: currentData, options: [], format: nil) as? [String: Any],
                  parsed["CacheExtra"] != nil
            else {
                throw NSError(domain: "DI", code: 11,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt not a valid plist"])
            }

            try currentData.write(to: backupURL, options: .atomic)
            var url = backupURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)

            guard readValidPlist(at: backupURL.path) != nil else {
                try? FileManager.default.removeItem(at: backupURL)
                throw NSError(domain: "DI", code: 12,
                              userInfo: [NSLocalizedDescriptionKey: "backup validation failed"])
            }
            print("[DI] backup ok: \(currentData.count) B → \(backupURL.lastPathComponent)")
            return .success("\(currentData.count) B")
        } catch {
            print("[DI] backup failed: \(error.localizedDescription)")
            return .failure(error)
        }
    }

    private func writeBothPaths(_ data: Data) throws {
        guard SandboxManager.grantMobileGestalt() else {
            throw NSError(domain: "DI", code: 13,
                          userInfo: [NSLocalizedDescriptionKey: "cannot grant MobileGestalt cache access"])
        }
        var wrote = false
        for path in mgCandidatePaths() {
            do {
                try data.write(to: URL(fileURLWithPath: path), options: .atomic)
                wrote = true
                print("[DI] wrote \(data.count) B → \(path)")
            } catch {
                print("[DI] write failed for \(path): \(error.localizedDescription)")
            }
        }
        guard wrote else {
            throw NSError(domain: "DI", code: 14,
                          userInfo: [NSLocalizedDescriptionKey: "could not write MobileGestalt to any path"])
        }
    }

    @discardableResult
    func restoreBackup() -> Result<Void, Error> {
        do {
            guard hasBackup() else {
                throw NSError(domain: "DI", code: 2,
                              userInfo: [NSLocalizedDescriptionKey: "no backup to restore"])
            }
            let backupData = try Data(contentsOf: backupURL)
            guard readValidPlist(at: backupURL.path) != nil else {
                throw NSError(domain: "DI", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "backup is not a valid MobileGestalt plist"])
            }
            try writeBothPaths(backupData)
            guard mgCandidatePaths().contains(where: { readValidPlist(at: $0) != nil }) else {
                throw NSError(domain: "DI", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "post-restore validation failed"])
            }
            print("[DI] restored MobileGestalt from backup (\(backupData.count) B)")
            return .success(())
        } catch {
            print("[DI] restore failed: \(error.localizedDescription)")
            return .failure(error)
        }
    }

    // MARK: - enable / disable

    @discardableResult
    func enable(_ type: DIDeviceType) -> Result<Void, Error> {
        guard SandboxManager.currentExploit() != .splork else {
            return .failure(SandboxError.splorkNotLinked)
        }

        if !hasBackup() {
            if case .failure(let e) = backup(overwrite: false) { return .failure(e) }
        } else {
            guard readValidPlist(at: backupURL.path) != nil else {
                return .failure(NSError(domain: "DI", code: 4,
                                        userInfo: [NSLocalizedDescriptionKey: "existing backup is invalid"]))
            }
        }

        if case .failure(let e) = writeSubtype(type.subtype) { return .failure(e) }

        // Only write IOKit (resolution / status-bar fix) when the toggle is OFF.
        // Preferences is often ungrantable on current hotd0g — soft-fail so subtype still applies.
        if !dontFixStatusBar {
            if case .failure(let e) = writeIOKit(type) {
                print("[DI] IOKit write failed (continuing with subtype only): \(e.localizedDescription)")
            }
        } else {
            print("[DI] skip IOKit — Don't fix status bar is ON (subtype only)")
        }

        DispatchQueue.main.async {
            self.isEnabled = true
            self.deviceType = type
            UserDefaults.standard.set(true, forKey: "di_enabled")
            UserDefaults.standard.set(type.rawValue, forKey: "di_device")
            UserDefaults.standard.synchronize()
            let mode = self.dontFixStatusBar ? "subtype-only" : "subtype+iokit"
            print("[DI] enabled: \(type.label) — subtype \(type.subtype), canvas \(type.canvasWidth)x\(type.canvasHeight) [\(mode)]")
            self.refreshFromPlist()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NeoRespring.perform() }
        }
        return .success(())
    }

    @discardableResult
    func disable() -> Result<Void, Error> {
        guard SandboxManager.currentExploit() != .splork else {
            return .failure(SandboxError.splorkNotLinked)
        }
        guard hasBackup(), readValidPlist(at: backupURL.path) != nil else {
            return .failure(NSError(domain: "DI", code: 5,
                                    userInfo: [NSLocalizedDescriptionKey: "no valid backup"]))
        }

        // Restore original MobileGestalt from backup
        if case .failure(let e) = restoreBackup() { return .failure(e) }

        // Delete IOKit canvas file (stock resolution)
        removeIOKit()

        SandboxManager.releaseMobileGestalt()

        DispatchQueue.main.async {
            self.isEnabled = false
            UserDefaults.standard.set(false, forKey: "di_enabled")
            UserDefaults.standard.removeObject(forKey: "di_device")
            UserDefaults.standard.synchronize()
            print("[DI] disabled — backup restored, iokit removed")
            self.refreshFromPlist()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NeoRespring.perform() }
        }
        return .success(())
    }

    /// Grant Preferences (or parents) and delete the IOKit canvas plist if present.
    private func removeIOKit() {
        let candidates = [
            iokitDir,
            "/private/var/mobile/Library",
            "/private/var/mobile",
        ]
        for dir in candidates {
            do { try SandboxManager.grantDirectory(dir) } catch {
                print("[DI] iokit grant \(dir): \(error.localizedDescription)")
            }
        }
        guard FileManager.default.fileExists(atPath: iokitPath) else {
            print("[DI] iokit plist already absent")
            return
        }
        do {
            try FileManager.default.removeItem(atPath: iokitPath)
            print("[DI] removed iokit plist")
        } catch {
            print("[DI] iokit remove failed: \(error.localizedDescription)")
        }
    }

    // MARK: - writers

    private func writeSubtype(_ subtype: Int) -> Result<Void, Error> {
        do {
            guard SandboxManager.grantMobileGestalt() else {
                throw NSError(domain: "DI", code: 13,
                              userInfo: [NSLocalizedDescriptionKey: "cannot grant MobileGestalt cache access"])
            }

            var data: Data?
            var sourcePath: String?
            for path in mgCandidatePaths() {
                if let d = try? Data(contentsOf: URL(fileURLWithPath: path)), !d.isEmpty {
                    data = d; sourcePath = path; break
                }
            }
            guard let currentData = data else {
                throw NSError(domain: "DI", code: 20,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt unreadable for subtype write"])
            }

            guard var root = try PropertyListSerialization.propertyList(
                    from: currentData, options: [.mutableContainers], format: nil) as? [String: Any],
                  var cacheExtra = root["CacheExtra"] as? [String: Any]
            else {
                throw NSError(domain: "DI", code: 21,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt missing CacheExtra"])
            }

            // Key for ArtworkDeviceSubType nested under product-attributes dict
            let productKey = "oPeik/9e8lQWMszEjbPzng"
            var artwork = (cacheExtra[productKey] as? [String: Any]) ?? [:]
            artwork["ArtworkDeviceSubType"] = subtype
            cacheExtra[productKey] = artwork
            root["CacheExtra"] = cacheExtra

            let newData = try PropertyListSerialization.data(
                fromPropertyList: root, format: .binary, options: 0)
            try writeBothPaths(newData)

            // Sanity: the value we just wrote is present
            guard let checkRoot = readValidPlist(at: sourcePath ?? mgPath),
                  let checkExtra = checkRoot["CacheExtra"] as? [String: Any],
                  let checkArtwork = checkExtra[productKey] as? [String: Any],
                  (checkArtwork["ArtworkDeviceSubType"] as? Int) == subtype
            else {
                throw NSError(domain: "DI", code: 22,
                              userInfo: [NSLocalizedDescriptionKey: "post-write local check failed"])
            }

            print("[DI] MobileGestalt subtype → \(subtype) (\(newData.count) B)")

            let verified = mgCandidatePaths().contains { path -> Bool in
                guard let post = readValidPlist(at: path),
                      let pce = post["CacheExtra"] as? [String: Any],
                      let pa  = pce[productKey] as? [String: Any],
                      (pa["ArtworkDeviceSubType"] as? Int) == subtype
                else { return false }
                return true
            }
            guard verified else {
                print("[DI] POST-WRITE VERIFY FAILED — auto-restoring from backup")
                if let bd = try? Data(contentsOf: backupURL),
                   (try? writeBothPaths(bd)) != nil {
                    print("[DI] auto-restore succeeded")
                } else {
                    print("[DI] auto-restore FAILED")
                }
                throw NSError(domain: "DI", code: 22,
                              userInfo: [NSLocalizedDescriptionKey: "post-write validation failed"])
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private func writeIOKit(_ type: DIDeviceType) -> Result<Void, Error> {
        do {
            // Try Preferences dir, then parent Library (Samae-style)
            var granted = false
            let candidates = [
                iokitDir,
                "/private/var/mobile/Library",
                "/private/var/mobile",
            ]
            for dir in candidates {
                do {
                    try SandboxManager.grantDirectory(dir)
                    granted = true
                    print("[DI] granted for IOKit via \(dir)")
                    break
                } catch {
                    print("[DI] grant failed for \(dir): \(error.localizedDescription)")
                }
            }
            guard granted else {
                throw NSError(domain: "DI", code: 29,
                              userInfo: [NSLocalizedDescriptionKey: "cannot grant sandbox access for Preferences (tried parents)"])
            }

            let dict: [String: Any] = [
                "canvas_width":  type.canvasWidth,
                "canvas_height": type.canvasHeight,
            ]
            let data = try PropertyListSerialization.data(
                fromPropertyList: dict, format: .binary, options: 0)
            let url = URL(fileURLWithPath: iokitPath)
            try data.write(to: url, options: .atomic)

            guard let check = try? Data(contentsOf: url),
                  let parsed = try? PropertyListSerialization.propertyList(
                    from: check, options: [], format: nil) as? [String: Any],
                  (parsed["canvas_width"] as? Int) == type.canvasWidth,
                  (parsed["canvas_height"] as? Int) == type.canvasHeight
            else {
                try? FileManager.default.removeItem(at: url)
                throw NSError(domain: "DI", code: 30,
                              userInfo: [NSLocalizedDescriptionKey: "iokit validation failed — removed"])
            }
            print("[DI] iokit \(type.canvasWidth)x\(type.canvasHeight) → \(iokitName)")
            return .success(())
        } catch {
            return .failure(error)
        }
    }
}
