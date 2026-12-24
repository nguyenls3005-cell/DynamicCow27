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

            guard let data = try? Data(contentsOf: URL(fileURLWithPath: mgPath)) else {
                throw NSError(domain: "DI", code: 10,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt unreadable"])
            }
            guard let parsed = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil) as? [String: Any],
                  parsed["CacheExtra"] != nil
            else {
                throw NSError(domain: "DI", code: 11,
                              userInfo: [NSLocalizedDescriptionKey: "MobileGestalt is not a valid plist — refusing to back up"])
            }

            try data.write(to: backupURL, options: .atomic)

            var url = backupURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)

            guard readValidPlist(at: backupURL.path) != nil else {
                try? FileManager.default.removeItem(at: backupURL)
                throw NSError(domain: "DI", code: 12,
                              userInfo: [NSLocalizedDescriptionKey: "backup validation failed"])
            }
            print("[DI] backup ok: \(data.count) B → \(backupURL.lastPathComponent)")
            return .success("\(data.count) B")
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
            try backupData.write(to: URL(fileURLWithPath: mgPath), options: .atomic)
            guard readValidPlist(at: mgPath) != nil else {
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

        // 1. First-time backup. Never overwrites. Validate existing otherwise.
        if !hasBackup() {
            if case .failure(let e) = backup(overwrite: false) { return .failure(e) }
        } else {
            guard readValidPlist(at: backupURL.path) != nil else {
                return .failure(NSError(domain: "DI", code: 4,
                                        userInfo: [NSLocalizedDescriptionKey: "existing backup is invalid — refusing to write"]))
            }
        }

        // 2. Write MobileGestalt subtype.
        if case .failure(let e) = writeSubtype(type.subtype) { return .failure(e) }

        // 3. Write iokit canvas plist.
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

    private func writeSubtype(_ subtype: Int) -> Result<Void, Error> {
        do {
            guard SandboxManager.grantMobileGestalt() else {
                throw NSError(domain: "DI", code: 15,
                              userInfo: [NSLocalizedDescriptionKey: "cannot grant MobileGestalt cache access for write"])
            }
            guard SandboxManager.mobileGestaltWritable() else {
                throw NSError(domain: "DI", code: 16,
                              userInfo: [NSLocalizedDescriptionKey:
                                "MobileGestalt directory is read-only — worse_query symlink gave no write extension (hd_grant only grants read)"])
            }

            let url = URL(fileURLWithPath: mgPath)

            guard let data = try? Data(contentsOf: url),
                  let plist = try? PropertyListSerialization.propertyList(
                    from: data, options: .mutableContainersAndLeaves, format: nil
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

            try newData.write(to: url, options: .atomic)
            print("[DI] MobileGestalt subtype → \(subtype) (\(newData.count) B written)")

            guard let post = readValidPlist(at: mgPath),
                  let postCacheExtra = post["CacheExtra"] as? [String: Any],
                  let postArtwork = postCacheExtra["oPeik/9e8lQWMszEjbPzng"] as? [String: Any],
                  (postArtwork["ArtworkDeviceSubType"] as? Int) == subtype
            else {
                print("[DI] POST-WRITE VERIFY FAILED — auto-restoring from backup")
                if let bd = try? Data(contentsOf: backupURL),
                   (try? bd.write(to: url, options: .atomic)) != nil {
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