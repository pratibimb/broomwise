import SwiftUI

struct AgentItem: Identifiable {
    enum Scope { case user, systemAgent, systemDaemon }
    let label: String
    let path: String
    let program: String
    let scope: Scope
    let runAtLoad: Bool
    var disabled: Bool
    var loaded: Bool
    var id: String { path }
}

struct BTMItem: Identifiable {
    let id = UUID()
    let name: String
    let developer: String
    let type: String
}

enum StartupScanner {
    static func agents() -> [AgentItem] {
        let h = NSHomeDirectory()
        let uid = getuid()
        let loaded = Set(sh("/bin/launchctl", ["list"]).out.split(separator: "\n")
            .compactMap { $0.split(separator: "\t").last.map(String.init) })
        var disabled = Set<String>()
        for line in sh("/bin/launchctl", ["print-disabled", "gui/\(uid)"]).out.split(separator: "\n")
        where line.contains("=> disabled") || line.contains("=> true") {
            let parts = line.split(separator: "\"")
            if parts.count >= 2 { disabled.insert(String(parts[1])) }
        }
        var out: [AgentItem] = []
        let dirs: [(String, AgentItem.Scope)] = [(h + "/Library/LaunchAgents", .user),
                                                 ("/Library/LaunchAgents", .systemAgent),
                                                 ("/Library/LaunchDaemons", .systemDaemon)]
        for (dir, scope) in dirs {
            for u in children(of: dir) where u.pathExtension == "plist" && !u.lastPathComponent.hasPrefix("com.apple.") {
                guard let d = NSDictionary(contentsOfFile: u.path) as? [String: Any],
                      let label = d["Label"] as? String,
                      label.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
                let prog = (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first ?? ""
                let off = disabled.contains(label) || (d["Disabled"] as? Bool ?? false)
                out.append(AgentItem(label: label, path: u.path, program: prog, scope: scope,
                                     runAtLoad: d["RunAtLoad"] as? Bool ?? false, disabled: off, loaded: loaded.contains(label)))
            }
        }
        return out
    }

    static func loginItems() -> [String] {
        let r = sh("/usr/bin/osascript", ["-e", "tell application \"System Events\" to get the name of every login item"])
        return r.out.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ", ").filter { !$0.isEmpty }
    }

    static func removeLoginItem(_ name: String) {
        sh("/usr/bin/osascript", scriptArgs("tell application \"System Events\" to delete (every login item whose name is (item 1 of argv))", name))
    }

    /// The value reaches AppleScript as `argv`, so it is never parsed as code.
    static func scriptArgs(_ body: String, _ value: String) -> [String] {
        ["-e", "on run argv", "-e", body, "-e", "end run", "--", value]
    }

    static func backgroundItems() -> [BTMItem] {
        let out = sh("/usr/bin/sfltool", ["dumpbtm"]).out
        var cur: [String: String] = [:]
        var items: [BTMItem] = []
        var seen = Set<String>()
        func flush() {
            guard let name = cur["Name"], (cur["Disposition"] ?? "").hasPrefix("[enabled") else { return }
            let type = cur["Type"] ?? ""
            let ident = (cur["Identifier"] ?? "") + (cur["URL"] ?? "")
            if ident.contains("com.apple") || (cur["Developer"] ?? "").contains("Apple") { return }
            guard ["agent", "daemon", "login item", "background tasks"].contains(where: { type.contains($0) }) else { return }
            let key = name + type
            if seen.insert(key).inserted {
                items.append(BTMItem(name: name, developer: cur["Developer"] ?? "", type: type))
            }
        }
        func value(_ line: String) -> String { line.components(separatedBy: ": ").dropFirst().joined(separator: ": ") }
        for raw in out.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Name:") { flush(); cur = ["Name": value(line)] }
            else if line.hasPrefix("Developer Name:") { cur["Developer"] = value(line) }
            else if line.hasPrefix("Type:") { cur["Type"] = value(line) }
            else if line.hasPrefix("Disposition:") { cur["Disposition"] = value(line) }
            else if line.hasPrefix("Identifier:") { cur["Identifier"] = value(line) }
            else if line.hasPrefix("URL:") { cur["URL"] = value(line) }
        }
        flush()
        return items.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
}

@MainActor
final class StartupModel: ObservableObject {
    @Published var agents: [AgentItem] = []
    @Published var loginItems: [String] = []
    @Published var btm: [BTMItem] = []
    @Published var loading = false

    func refresh() async {
        loading = true
        let a = await Task.detached { StartupScanner.agents() }.value
        let l = await Task.detached { StartupScanner.loginItems() }.value
        agents = a; loginItems = l
        loading = false
    }

    /// `sfltool` makes macOS ask for an administrator password, so this runs only on request.
    func loadBackgroundItems() async {
        loading = true
        btm = await Task.detached { StartupScanner.backgroundItems() }.value
        loading = false
    }

    func setEnabled(_ item: AgentItem, _ on: Bool) async {
        let target = "gui/\(getuid())/\(item.label)"
        await Task.detached {
            if on {
                sh("/bin/launchctl", ["enable", target])
                sh("/bin/launchctl", ["bootstrap", "gui/\(getuid())", item.path])
            } else {
                sh("/bin/launchctl", ["bootout", target])
                sh("/bin/launchctl", ["disable", target])
            }
        }.value
        await refresh()
    }

    func removeLoginItem(_ name: String) async {
        await Task.detached { StartupScanner.removeLoginItem(name) }.value
        await refresh()
    }

    func sudoCommand(_ item: AgentItem) -> String {
        let domain = item.scope == .systemDaemon ? "system" : "gui/\(getuid())"
        // The label comes from a third-party file: quote it before it reaches a terminal.
        let target = shellQuote("\(domain)/\(item.label)")
        return "sudo launchctl bootout \(target); sudo launchctl disable \(target)"
    }
}

struct StartupView: View {
    @ObservedObject var model: StartupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PaneHeader(title: "Startup Items", subtitle: "Everything that starts on its own when your Mac boots or you log in.")
            HStack {
                Button("Refresh") { Task { await model.refresh() } }
                if model.loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Open Login Items settings") { openLoginItemsSettings() }
            }
            List {
                Section("Login items (removable here)") {
                    if model.loginItems.isEmpty { Text("None").foregroundStyle(.secondary) }
                    ForEach(Array(model.loginItems.enumerated()), id: \.offset) { _, name in
                        HStack {
                            Text(name)
                            Spacer()
                            Button("Remove") { Task { await model.removeLoginItem(name) } }
                        }
                    }
                }
                Section("Launch agents & daemons (third-party)") {
                    ForEach(model.agents) { a in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(a.label).lineLimit(1).truncationMode(.middle)
                                Text("\(a.scope == .user ? "User agent" : a.scope == .systemAgent ? "System agent" : "System daemon") · \(a.runAtLoad ? "starts at login" : "on demand") · \(a.loaded ? "running/loaded" : "not loaded")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if a.scope == .user {
                                Toggle("", isOn: Binding(get: { !a.disabled }, set: { on in Task { await model.setEnabled(a, on) } }))
                                    .labelsHidden().toggleStyle(.switch)
                            } else {
                                Button("Copy sudo command") { copyToPasteboard(model.sudoCommand(a)) }
                            }
                        }
                    }
                }
                Section("Background items (managed by macOS: toggle in System Settings)") {
                    if model.btm.isEmpty {
                        Button("Show background items (macOS asks for an admin password)") { Task { await model.loadBackgroundItems() } }
                            .disabled(model.loading)
                    }
                    ForEach(model.btm) { b in
                        HStack {
                            Text(b.name)
                            Spacer()
                            Text(b.type.components(separatedBy: " (").first ?? b.type).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding()
        .task { if model.agents.isEmpty { await model.refresh() } }
    }
}
