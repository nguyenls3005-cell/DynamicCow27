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
    static let appGroup = "group.cc.forcequit.splork"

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

    private static func tryExact(_ path: String) -> Bool {
        let alt = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26

        if worse_query(path, appGroup, alt, false) > 0 {
            print("[grant] \(path) → worse_query ok")
            return true
        }
        if let r = hd_grant(path) as? [AnyHashable: Any], (r["ok"] as? Bool) == true {
            print("[grant] \(path) → hd_grant bookmark ok")
            return true
        }
        if let r = hd_fid_grant(path) as? [AnyHashable: Any], (r["ok"] as? Bool) == true {
            print("[grant] \(path) → hd_fid_grant ok")
            return true
        }
        if path.hasPrefix("/private/var/mobile/Media") {
            if let r = hd_photos_grant(path) as? [AnyHashable: Any], (r["ok"] as? Bool) == true {
                print("[grant] \(path) → hd_photos_grant ok")
                return true
            }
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
        throw SandboxError.grantFailed(dir)
    }
}