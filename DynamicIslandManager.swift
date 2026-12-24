import Foundation
import Combine
import UIKit

enum DIDeviceType: String, CaseIterable {
    case iPhoneAir   = "iPhoneAir"
    case iPhone18Pro = "iPhone18Pro"

    var label: String {
        switch self {
        case .iPhoneAir:   return "iPhone Air"
        case .iPhone18Pro: return "iPhone 18 Pro / Pro Max"
        }
    }

    var subtype: Int {
        switch self {
        case .iPhoneAir:   return 2736
        case .iPhone18Pro: return 2662
        }
    }

    var canvasWidth: Int {
        switch self {
        case .iPhoneAir:   return 1260
        case .iPhone18Pro: return 1320
        }
    }

    var canvasHeight: Int {
        switch self {
        case .iPhoneAir:   return 2736
        case .iPhone18Pro: return 2868
        }
    }
}

final class DynamicIslandManager: ObservableObject {
    static let shared = DynamicIslandManager()

    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "di_enabled")
    @Published var deviceType: DIDeviceType =
        DIDeviceType(rawValue: UserDefaults.standard.string(forKey: "di_device") ?? "") ?? .iPhoneAir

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

    private func readValidPlist(at path: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let obj = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any],
              obj["CacheExtra"] != nil
        else { return nil }
        return obj
    }

    /// Paths that can reach the MobileGestalt plist. Both resolve to the same
    /// inode when the symlink is in place, but the sandbox extension may be
    /// scoped to only one — read/write must try both.
    private func mgCandidatePaths() -> [String] {
        var paths = [mgPath]
        if let sym = SandboxManager.groupCachesPlistPath(), sym != mgPath {
            paths.append(sym)
        }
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
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt is not a valid plist — refusing to back up"])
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

    @discardableResult
    func restoreBackup() -> Result<Void, Error> {
        guard hasBackup() else {
            return .failure(NSError(domain: "DI", code: 1,
                                    userInfo: [NSLocalizedDescriptionKey: "no backup file"]))
        }
        guard let backupData = try? Data(contentsOf: backupURL),
              let parsed = try? PropertyListSerialization.propertyList(
                from: backupData, options: [], format: nil) as? [String: Any],
              parsed["CacheExtra"] != nil
        else {
            return .failure(NSError(domain: "DI", code: 2,
                                    userInfo: [NSLocalizedDescriptionKey: "backup is corrupt — refusing to restore"]))
        }
        do {
            guard SandboxManager.grantMobileGestalt() else {
                throw NSError(domain: "DI", code: 14,
                              userInfo: [NSLocalizedDescriptionKey: "cannot grant MobileGestalt cache access for restore"])
            }
            guard SandboxManager.mobileGestaltWritable() else {
                throw NSError(domain: "DI", code: 17,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt directory is read-only — worse_query symlink failed"])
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
                                        userInfo: [NSLocalizedDescriptionKey: "existing backup is invalid — refusing to write"]))
            }
        }

        if case .failure(let e) = writeSubtype(type.subtype) { return .failure(e) }
        if case .failure(let e) = writeIOKit(type) { return .failure(e) }

        DispatchQueue.main.async {
            self.isEnabled = true
            self.deviceType = type
            UserDefaults.standard.set(true, forKey: "di_enabled")
            UserDefaults.standard.set(type.rawValue, forKey: "di_device")
            UserDefaults.standard.synchronize()
            print("[DI] enabled: \(type.label) — subtype \(type.subtype), canvas \(type.canvasWidth)x\(type.canvasHeight)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { respringBackboard() }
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
                                    userInfo: [NSLocalizedDescriptionKey: "no valid backup — refusing to disable"]))
        }

        if case .failure(let e) = restoreBackup() { return .failure(e) }

        do {
            try SandboxManager.grantDirectory(iokitDir)
            if FileManager.default.fileExists(atPath: iokitPath) {
                try FileManager.default.removeItem(atPath: iokitPath)
                print("[DI] removed iokit plist")
            }
        } catch {
            print("[DI] iokit cleanup failed (continuing): \(error.localizedDescription)")
        }

        DispatchQueue.main.async {
            self.isEnabled = false
            UserDefaults.standard.set(false, forKey: "di_enabled")
            UserDefaults.standard.synchronize()
            print("[DI] disabled")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { respringBackboard() }
        }
        return .success(())
    }

    // MARK: - internals

    /// Write plist via every candidate path. Extension may be scoped to one.
    private func writeBothPaths(_ data: Data) throws {
        var lastError: Error?
        for path in mgCandidatePaths() {
            do {
                try data.write(to: URL(fileURLWithPath: path), options: .atomic)
                print("[DI] wrote MobileGestalt via \(path == mgPath ? "direct" : "symlink") path")
                return
            } catch {
                lastError = error
                print("[DI] write refused at \(path == mgPath ? "direct" : "symlink") path: \(error.localizedDescription)")
            }
        }
        throw lastError ?? NSError(domain: "DI", code: 18,
                                   userInfo: [NSLocalizedDescriptionKey: "write failed on all candidate paths"])
    }

    private func writeSubtype(_ subtype: Int) -> Result<Void, Error> {
        do {
            guard SandboxManager.grantMobileGestalt() else {
                throw NSError(domain: "DI", code: 15,
                              userInfo: [NSLocalizedDescriptionKey: "cannot grant MobileGestalt cache access for write"])
            }
            guard SandboxManager.mobileGestaltWritable() else {
                throw NSError(domain: "DI", code: 16,
                              userInfo: [NSLocalizedDescriptionKey:
                                "MobileGestalt directory is read-only — worse_query symlink did not yield write"])
            }

            var data: Data?
            for path in mgCandidatePaths() {
                if let d = try? Data(contentsOf: URL(fileURLWithPath: path)), !d.isEmpty {
                    data = d; break
                }
            }
            guard let currentData = data,
                  let plist = try? PropertyListSerialization.propertyList(
                    from: currentData, options: .mutableContainersAndLeaves, format: nil
                  ) as? NSMutableDictionary,
                  let cacheExtra = plist["CacheExtra"] as? NSMutableDictionary
            else {
                throw NSError(domain: "DI", code: 20,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt unreadable or malformed"])
            }

            let artwork: NSMutableDictionary
            if let existing = cacheExtra["oPeik/9e8lQWMszEjbPzng"] as? NSMutableDictionary {
                artwork = existing
            } else {
                artwork = NSMutableDictionary()
                cacheExtra["oPeik/9e8lQWMszEjbPzng"] = artwork
            }
            artwork["ArtworkDeviceSubType"] = subtype
            plist["CacheExtra"] = cacheExtra

            let newData = try PropertyListSerialization.data(
                fromPropertyList: plist, format: .binary, options: 0)
            guard let check = try? PropertyListSerialization.propertyList(
                    from: newData, options: [], format: nil) as? [String: Any],
                  let checkCacheExtra = check["CacheExtra"] as? [String: Any],
                  let checkArtwork = checkCacheExtra["oPeik/9e8lQWMszEjbPzng"] as? [String: Any],
                  (checkArtwork["ArtworkDeviceSubType"] as? Int) == subtype
            else {
                throw NSError(domain: "DI", code: 21,
                              userInfo: [NSLocalizedDescriptionKey: "in-memory validation failed — refusing to write"])
            }

            try writeBothPaths(newData)
            print("[DI] MobileGestalt subtype → \(subtype) (\(newData.count) B written)")

            // Post-write verify from whichever path is readable now.
            let verified = mgCandidatePaths().contains { path -> Bool in
                guard let post = readValidPlist(at: path),
                      let pce = post["CacheExtra"] as? [String: Any],
                      let pa  = pce["oPeik/9e8lQWMszEjbPzng"] as? [String: Any],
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
                    print("[DI] auto-restore FAILED — restore manually")
                }
                throw NSError(domain: "DI", code: 22,
                              userInfo: [NSLocalizedDescriptionKey: "post-write validation failed; restored from backup"])
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private func writeIOKit(_ type: DIDeviceType) -> Result<Void, Error> {
        do {
            try SandboxManager.grantDirectory(iokitDir)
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
                              userInfo: [NSLocalizedDescriptionKey: "iokit plist validation failed — removed"])
            }
            print("[DI] iokit \(type.canvasWidth)x\(type.canvasHeight) → \(iokitName)")
            return .success(())
        } catch {
            return .failure(error)
        }
    }
}