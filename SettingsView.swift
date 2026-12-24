import SwiftUI
import UIKit

struct SettingsView: View {

    @ObservedObject private var console = Console.shared
    @ObservedObject private var di = DynamicIslandManager.shared

    @State private var buildInfo = ""
    @State private var activeExploit = ""
    @State private var escapePath = "/private/var/mobile/Media"
    @State private var version = ""
    @State private var showRestoreAlert = false
    @State private var showResetAlert = false
    @State private var showIdentityAlert = false
    @State private var identityText = ""
    @State private var copyCount = 0

    var body: some View {
        List {
            versionSection
            buildSection
            backupSection
            escapeSection
            utilitiesSection
            logSection
        }
        .navigationTitle("Settings")
        .onAppear {
            buildInfo = SandboxManager.currentBuild()
            activeExploit = SandboxManager.currentExploit().rawValue
            version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
        }
        .alert("App Identity", isPresented: $showIdentityAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(identityText)
        }
    }

    private var versionSection: some View {
        Section {
            HStack {
                Text("Version")
                Spacer()
                Text(version).foregroundStyle(.secondary)
            }
        } header: {
            Text("General")
        }
    }

    private var buildSection: some View {
        Section {
            HStack {
                Text("Build")
                Spacer()
                Text(buildInfo.isEmpty ? "?" : buildInfo).foregroundStyle(.secondary)
            }
            HStack {
                Text("Exploit")
                Spacer()
                Text(activeExploit).foregroundStyle(.secondary)
            }
            if SandboxManager.currentExploit() == .splork {
                Text("Build > 24C5037i (27.3 beta 1). The splork exploit path is not linked in this tree — every DI and grant action fails until it is.")
                    .font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text("Build / Route")
        } footer: {
            Text("≤ 24C5037i → hotd0g + worse_query. Above → splork (not linked).")
        }
    }

    private var backupSection: some View {
        Section {
            HStack {
                Text("Backup")
                Spacer()
                Text(di.backupInfo()).foregroundStyle(.secondary)
            }

            Button("Backup MobileGestalt now (overwrite)") {
                DispatchQueue.global().async {
                    switch di.backup(overwrite: true) {
                    case .success(let msg): print("[util] backup: \(msg)")
                    case .failure(let e):   print("[util] backup: \(e.localizedDescription)")
                    }
                }
            }

            Button("Restore from backup") {
                showRestoreAlert = true
            }
            .foregroundColor(.red)
            .alert("Restore MobileGestalt?", isPresented: $showRestoreAlert) {
                Button("Yes", role: .destructive) {
                    DispatchQueue.global().async {
                        switch di.restoreBackup() {
                        case .success:
                            print("[util] restore ok")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                NeoRespring.perform()
                            }
                        case .failure(let e):
                            print("[util] restore: \(e.localizedDescription)")
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Restores MobileGestalt from the latest backup and resprings.")
            }
        } header: {
            Text("MobileGestalt Backup")
        } footer: {
            Text("Backup is taken automatically on first Enable. Never overwritten unless you tap 'Backup now'. Disable refuses to run if no valid backup exists.")
        }
    }

    private var escapeSection: some View {
        Section {
            TextField("Path", text: $escapePath)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Grant this path") {
                DispatchQueue.global().async {
                    do {
                        try SandboxManager.grant(escapePath)
                        print("[escape] granted: \(escapePath)")
                    } catch {
                        print("[escape] failed: \(error.localizedDescription)")
                    }
                }
            }
            .disabled(escapePath.isEmpty)
        } header: {
            Text("Sandbox Escape")
        } footer: {
            Text("Manually grant a path via the active exploit. Auto-routes worse_query → hd_grant → hd_fid_grant → hd_photos_grant, then walks to the parent directory if exact fails.")
        }
    }

    private var utilitiesSection: some View {
        Section {
            Button("Reset DI state (UserDefaults only)") {
                showResetAlert = true
            }
            .alert("Reset DI state?", isPresented: $showResetAlert) {
                Button("Yes", role: .destructive) {
                    UserDefaults.standard.removeObject(forKey: "di_enabled")
                    UserDefaults.standard.removeObject(forKey: "di_device")
                    UserDefaults.standard.synchronize()
                    di.isEnabled = false
                    print("[util] DI UserDefaults cleared — MobileGestalt and backup untouched")
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clears the 'enabled' flag and device selection. Does NOT touch MobileGestalt or the backup file.")
            }

            Button("Show app identity") {
                let r: [AnyHashable: Any] = hd_identity() ?? [:]
                identityText = """
                bundle: \(r["bundleID"] ?? "?")
                os: \(r["os"] ?? "?")
                build: \(r["build"] ?? "?")
                uid: \(r["uid"] ?? "?")
                pid: \(r["pid"] ?? "?")
                machine: \(r["machine"] ?? "?")
                """
                showIdentityAlert = true
            }

            Button("Neospring") {
                NeoRespring.perform()
            }
        } header: {
            Text("Utilities")
        }
    }

    private var logSection: some View {
        Section {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(console.output)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("bottom")
                }
                .frame(height: 260)
                .onChange(of: console.output) { _ in
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }

            Button {
                UIPasteboard.general.string = console.output
                copyCount += 1
                print("[util] log copied to clipboard (\(console.output.count) chars)")
            } label: {
                HStack {
                    Image(systemName: "doc.on.doc")
                    Text(copyCount > 0 ? "Copy log (\(copyCount))" : "Copy log")
                }
            }
            .disabled(console.output.isEmpty)

            Button("Clear") { console.output = "" }
        } header: {
            Text("Log")
        } footer: {
            Text("Captures stdout from the app. 'Copy log' puts the full buffer on the pasteboard — paste into Notes or Messages.")
        }
    }
}