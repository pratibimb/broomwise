import SwiftUI
import AppKit

struct AppInfo: Identifiable, Hashable {
    let url: URL
    let name: String
    let bundleID: String
    var size: Int64 = 0
    var id: String { url.path }
}

struct Leftover: Identifiable, Hashable {
    let url: URL
    let kind: String
    var size: Int64
    let exact: Bool   // matched by bundle ID (safe) vs by name (review)
    var id: String { url.path }
}

enum AppScanner {
    static func installedApps() -> [AppInfo] {
        let dirs = ["/Applications", "/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        var out: [AppInfo] = []
        for d in dirs {
            for u in children(of: d) where u.pathExtension == "app" {
                guard let b = Bundle(url: u), let id = b.bundleIdentifier, !id.hasPrefix("com.apple.") else { continue }
                let name = (b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (b.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? u.deletingPathExtension().lastPathComponent
                out.append(AppInfo(url: u, name: name, bundleID: id))
            }
        }
        return out.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// True if a file name belongs to `bundleID`. Matches whole dot-separated parts only, so
    /// "com.foo.app" does not claim "com.foo.appstore". Names owned by a more specific installed app are skipped.
    static func matches(_ fileName: String, bundleID: String, otherIDs: Set<String> = []) -> Bool {
        let name = fileName.lowercased(), id = bundleID.lowercased()
        let parts = id.split(separator: ".").count
        guard parts >= 2 else { return false }
        let padded = "." + name + "."
        guard let r = padded.range(of: "." + id + ".") else { return false }
        // A two-part ID ("com.foo") is too broad to claim "com.foo.anything".
        if parts == 2 {
            let rest = padded[r.upperBound...].dropLast()
            if !["", "plist", "savedstate", "binarycookies"].contains(String(rest)) { return false }
        }
        return !otherIDs.contains { other in
            let o = other.lowercased()
            return o.hasPrefix(id + ".") && padded.contains("." + o + ".")
        }
    }

    // Folders under ~/Library searched by bundle ID.
    static let idDirs = ["Application Support", "Caches", "Preferences", "Preferences/ByHost", "Containers",
                         "Group Containers", "Logs", "Saved Application State", "HTTPStorages", "WebKit",
                         "Cookies", "LaunchAgents", "Application Scripts", "Application Support/CrashReporter"]
    // Folders where an exact app-name match is also considered (unchecked by default).
    static let nameDirs: Set<String> = ["Application Support", "Caches", "Logs", "WebKit"]

    static func leftovers(for app: AppInfo) async -> (items: [Leftover], admin: [String]) {
        let fm = FileManager.default
        let lib = NSHomeDirectory() + "/Library"
        let id = app.bundleID.lowercased()
        let fileName = app.url.deletingPathExtension().lastPathComponent
        let names = Set([app.name, fileName].map { $0.lowercased() })
        var found: [(URL, String, Bool)] = [(app.url, "Application", true)]
        let others = Set(installedApps().map(\.bundleID))

        for sub in idDirs {
            let dir = lib + "/" + sub
            for k in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
                let lk = k.lowercased()
                let byID = matches(k, bundleID: id, otherIDs: others)
                var byName = nameDirs.contains(sub) && names.contains(lk)
                if sub.hasSuffix("CrashReporter") { byName = names.contains { lk.hasPrefix($0 + "_") } }
                if byID || byName { found.append((URL(fileURLWithPath: dir + "/" + k), sub, byID)) }
            }
        }
        for k in (try? fm.contentsOfDirectory(atPath: NSHomeDirectory() + "/.config")) ?? [] where names.contains(k.lowercased()) {
            found.append((URL(fileURLWithPath: NSHomeDirectory() + "/.config/" + k), ".config", false))
        }
        let sz = await sizes(of: found.map { $0.0 })
        let items = found.map { Leftover(url: $0.0, kind: $0.1, size: sz[$0.0] ?? 0, exact: $0.2) }

        var admin: [String] = []
        for d in ["/Library/LaunchAgents", "/Library/LaunchDaemons", "/Library/PrivilegedHelperTools",
                  "/Library/Application Support", "/Library/Preferences"] {
            for k in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where matches(k, bundleID: id, otherIDs: others)
                    && k.rangeOfCharacter(from: .controlCharacters) == nil {
                admin.append(d + "/" + k)
            }
        }
        return (items, admin)
    }
}

@MainActor
final class UninstallModel: ObservableObject {
    @Published var apps: [AppInfo] = []
    @Published var selected: AppInfo?
    @Published var leftovers: [Leftover] = []
    @Published var admin: [String] = []
    @Published var checked: Set<String> = []
    @Published var loading = false
    @Published var message = ""

    var checkedSize: Int64 { leftovers.filter { checked.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func loadApps() async {
        apps = AppScanner.installedApps()
        let sz = await sizes(of: apps.map(\.url))
        for i in apps.indices { apps[i].size = sz[apps[i].url] ?? 0 }
    }

    func select(_ app: AppInfo) async {
        selected = app; loading = true; message = ""; leftovers = []; admin = []
        let r = await AppScanner.leftovers(for: app)
        leftovers = r.items; admin = r.admin
        checked = Set(r.items.filter(\.exact).map(\.id))
        loading = false
    }

    func uninstall() async {
        guard let app = selected else { return }
        let chosen = leftovers.filter { checked.contains($0.id) }
        // Quit the app and unload any user launch agents first.
        for r in NSWorkspace.shared.runningApplications where r.bundleIdentifier == app.bundleID { r.terminate() }
        for l in chosen where l.url.path.contains("/LaunchAgents/") {
            sh("/bin/launchctl", ["bootout", "gui/\(getuid())", l.url.path])
        }
        try? await Task.sleep(nanoseconds: 800_000_000)
        let items = chosen.map { ($0.url, $0.size) }
        let res = await Task.detached { Remover.remove(items, permanent: false) }.value
        var msg = "Moved \(res.removed) items (\(Fmt.bytes(res.freed))) to Trash. Empty the Trash to reclaim space."
        if !res.errors.isEmpty { msg += "\nCould not remove: " + res.errors.joined(separator: "; ") }
        await loadApps()
        if res.errors.isEmpty { selected = nil; leftovers = []; admin = [] }
        message = msg
    }

    var adminCommand: String {
        "sudo rm -rf " + admin.map(shellQuote).joined(separator: " ")
    }
}

struct UninstallerView: View {
    @ObservedObject var model: UninstallModel
    @State private var query = ""
    @State private var confirm = false

    var filtered: [AppInfo] {
        query.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TextField("Search apps", text: $query).textFieldStyle(.roundedBorder).padding(8)
                List(filtered, selection: Binding(
                    get: { model.selected?.id },
                    set: { id in if let a = model.apps.first(where: { $0.id == id }) { Task { await model.select(a) } } }
                )) { app in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 24, height: 24)
                        Text(app.name).lineLimit(1)
                        Spacer()
                        Text(Fmt.bytes(app.size)).font(.caption).foregroundStyle(.secondary)
                    }.tag(app.id)
                }
            }
            .frame(width: 300)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { if model.apps.isEmpty { await model.loadApps() } }
    }

    @ViewBuilder var detail: some View {
        if let app = model.selected {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 48, height: 48)
                    VStack(alignment: .leading) {
                        Text(app.name).font(.title2.bold())
                        Text(app.bundleID).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.loading { ProgressView().controlSize(.small) }
                }
                Text("Bundle-ID matches are pre-selected. Name-only matches are unchecked: review them. Everything goes to the Trash.")
                    .font(.caption).foregroundStyle(.secondary)
                List(model.leftovers) { l in
                    Toggle(isOn: Binding(
                        get: { model.checked.contains(l.id) },
                        set: { on in if on { model.checked.insert(l.id) } else { model.checked.remove(l.id) } }
                    )) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(l.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Text(l.exact ? l.kind : "\(l.kind) · name match, review").font(.caption)
                                    .foregroundStyle(l.exact ? Color.secondary : Color.orange)
                            }
                            Spacer()
                            Text(Fmt.bytes(l.size)).foregroundStyle(.secondary)
                        }
                    }.toggleStyle(.checkbox)
                }
                if !model.admin.isEmpty {
                    GroupBox("Needs admin (not removed automatically)") {
                        VStack(alignment: .leading) {
                            ForEach(model.admin, id: \.self) { Text($0).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle) }
                            Button("Copy sudo command") { copyToPasteboard(model.adminCommand) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if !model.message.isEmpty { Text(model.message).foregroundStyle(.green).font(.callout) }
                HStack {
                    Text("Selected: \(Fmt.bytes(model.checkedSize))").foregroundStyle(.secondary)
                    Spacer()
                    Button("Uninstall…") { confirm = true }
                        .buttonStyle(.borderedProminent).tint(.red)
                        .disabled(model.checked.isEmpty || model.loading)
                }
            }
            .padding()
            .confirmationDialog("Uninstall \(app.name)?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Move to Trash", role: .destructive) { Task { await model.uninstall() } }
            } message: { Text("The app will be quit and \(model.checked.count) items moved to the Trash.") }
        } else {
            ContentUnavailableView("Pick an app", systemImage: "trash.slash", description: Text("Select an app to find it and everything it left behind."))
        }
    }
}
