import Foundation
import Darwin

enum ExploitKind: String {
    case hotd0gWorse = "hotd0g + worse_query"
    case splork      = "splork (not linked)"
    case unknown     = "unknown"
}

enum SandboxError: Error, LocalizedError {
    case splorkNotLinked
    case grantFailed(String)

    var errorDescription: String? {
        switch self {
        case .splorkNotLinked:    return "splork exploit not linked in this build"
        case .grantFailed(let p): return "cannot grant sandbox access for \(p)"
        }
    }
}

struct SandboxManager {
    private static var activeGroup: String?
    private static var activeSymlinkDir: String?
    private static var activeHandle: Int64 = -1
    private static var mgGranted = false
    private static let mgLock = NSLock()

    private static let mgCachesDir =
        "/private/var/containers/Shared/SystemGroup/"
        + "systemgroup.com.apple.mobilegestaltcache/Library/Caches"
    private static let mgPlistPath = mgCachesDir + "/com.apple.MobileGestalt.plist"

    static func currentBuild() -> String {
        var size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: size)
        if sysctlbyname("kern.osversion", &buf, &size, nil, 0) == 0 {
            return String(cString: buf)
        }
        return ""
    }

    static func currentExploit() -> ExploitKind {
        let b = currentBuild()
        guard !b.isEmpty else { return .unknown }
        return b <= "24C5037i" ? .hotd0gWorse : .splork
    }

    // MARK: - entitlements

    static func entitledAppGroups() -> [String] {
        guard let arr = sp_entitled_groups() as NSArray? else { return [] }
        return arr.compactMap { $0 as? String }
    }

    static func resolvableAppGroups() -> [String] {
        return entitledAppGroups().filter { g in
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) != nil
        }
    }

    static func activeAppGroupIdentifier() -> String? { return activeGroup }

    // MARK: - path helpers

    static func groupCachesDir(for group: String) -> String? {
        guard let root = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent("Library/Caches").path
    }

    static func groupCachesPlistPath() -> String? {
        if let sym = activeSymlinkDir {
            return sym + "/com.apple.MobileGestalt.plist"
        }
        if let g = activeGroup, let dir = groupCachesDir(for: g) {
            return dir + "/com.apple.MobileGestalt.plist"
        }
        return nil
    }

    static func groupCachesDir() -> String? {
        if let sym = activeSymlinkDir { return sym }
        if let g = activeGroup { return groupCachesDir(for: g) }
        return nil
    }

    // MARK: - writability

    private static func canWrite(dir: String) -> Bool {
        let probe = dir + "/.splork_probe_\(UUID().uuidString)"
        let ok = FileManager.default.createFile(atPath: probe, contents: Data())
        if ok { try? FileManager.default.removeItem(atPath: probe) }
        return ok
    }

    static func mobileGestaltWritable() -> Bool {
        if canWrite(dir: mgCachesDir) { return true }
        if let sym = activeSymlinkDir, canWrite(dir: sym) { return true }
        return false
    }

    // MARK: - grant

    static func grantMobileGestalt() -> Bool {
        guard currentExploit() != .splork else {
            print("[grant] MobileGestalt: splork not linked")
            return false
        }

        mgLock.lock()
        defer { mgLock.unlock() }

        if mgGranted { return true }

        let entitled = entitledAppGroups()
        let resolvable = resolvableAppGroups()
        print("[grant] bundleID=\(Bundle.main.bundleIdentifier ?? "?")")
        print("[grant] entitled app groups: \(entitled)")
        print("[grant] resolvable app groups: \(resolvable)")

        // Route 1: sp_grant_target (Gestalt-style — symlink stays, extension scoped to symlink path)
        var symPath: NSString?
        let handle = sp_grant_target(mgCachesDir, &symPath)
        if handle >= 0, let sp = symPath as String? {
            activeSymlinkDir = sp
            activeHandle = handle
            let wDirect = canWrite(dir: mgCachesDir)
            let wSymlink = canWrite(dir: sp)
            print("[grant] sp_grant_target → handle \(handle), symlink=\(sp), writable direct=\(wDirect) symlink=\(wSymlink)")
            if wDirect || wSymlink {
                mgGranted = true
                return true
            }
            print("[grant] sp_grant_target gave handle but write refused")
        } else {
            print("[grant] sp_grant_target returned \(handle) (-1 no group, -2 mcm missing, -5 daemon reject, -6 no token)")
        }

        // Route 2: worse_query fallback (in case Gestalt's flags don't match this build)
        let altFlags = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
        for g in resolvable {
            activeGroup = g
            let h = worse_query(mgCachesDir, g, altFlags, true)
            if h > 0 {
                let wDirect = canWrite(dir: mgCachesDir)
                print("[grant] worse_query[\(g)] → handle \(h), writable=\(wDirect)")
                if wDirect {
                    mgGranted = true
                    return true
                }
            } else {
                print("[grant] worse_query[\(g)] returned \(h)")
            }
        }

        // Route 3: hd_grant bookmark (read-only fallback)
        if let r = hd_grant(mgCachesDir), (r["ok"] as? Bool) == true {
            let wDirect = canWrite(dir: mgCachesDir)
            print("[grant] hd_grant bookmark (read-only), writable=\(wDirect)")
        } else {
            print("[grant] hd_grant bookmark failed")
        }

        print("[grant] MobileGestalt: all write routes failed")
        return false
    }

    static func releaseMobileGestalt() {
        mgLock.lock()
        defer { mgLock.unlock() }
        if activeHandle >= 0 {
            sp_release_grant(activeHandle)
            activeHandle = -1
        }
        activeSymlinkDir = nil
        mgGranted = false
    }

    // MARK: - generic grant

    private static func tryExact(_ path: String) -> Bool {
        if path.contains("systemgroup.com.apple.mobilegestaltcache") {
            return grantMobileGestalt()
        }

        let alt = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
        for g in resolvableAppGroups() {
            if worse_query(path, g, alt, false) > 0 {
                print("[grant] \(path) → worse_query[\(g)] ok")
                return true
            }
        }

        if let r = hd_grant(path), (r["ok"] as? Bool) == true {
            // Prefer writable; still accept if ok flag is true
            print("[grant] \(path) → hd_grant bookmark ok")
            return true
        }
        if let r = hd_fid_grant(path), (r["ok"] as? Bool) == true {
            print("[grant] \(path) → hd_fid_grant ok")
            return true
        }
        // Photos route works for more than just Media on some builds
        if let r = hd_photos_grant(path), (r["ok"] as? Bool) == true {
            print("[grant] \(path) → hd_photos_grant ok")
            return true
        }
        return false
    }

    static func grant(_ path: String) throws {
        guard currentExploit() != .splork else { throw SandboxError.splorkNotLinked }
        if tryExact(path) { return }
        let parent = (path as NSString).deletingLastPathComponent
        if !parent.isEmpty && parent != path, tryExact(parent) { return }
        throw SandboxError.grantFailed(path)
    }

    static func grantDirectory(_ dir: String) throws {
        guard currentExploit() != .splork else { throw SandboxError.splorkNotLinked }
        if tryExact(dir) { return }
        // Walk up a couple of parents (Preferences → Library → mobile)
        var parent = (dir as NSString).deletingLastPathComponent
        for _ in 0..<3 {
            if parent.isEmpty || parent == "/" || parent == dir { break }
            if tryExact(parent) { return }
            parent = (parent as NSString).deletingLastPathComponent
        }
        throw SandboxError.grantFailed(dir)
    }
}