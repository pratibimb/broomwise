import SwiftUI

struct JunkItem: Identifiable {
    let url: URL
    var size: Int64
    let categoryID: String
    var id: String { url.path }
}

struct JunkCategory: Identifiable {
    let id: String
    let title: String
    let icon: String
    let detail: String
    let permanent: Bool   // true = deleted for good (regenerable data); false = moved to Trash
    let defaultOn: Bool
    let items: () -> [URL]
}

enum JunkCatalog {
    static func all() -> [JunkCategory] {
        let h = NSHomeDirectory()
        let fm = FileManager.default
        func existing(_ paths: [String]) -> [URL] {
            paths.filter { fm.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
        }
        return [
            JunkCategory(id: "caches", title: "App caches", icon: "internaldrive",
                         detail: "~/Library/Caches. Apps rebuild these automatically. Deleted permanently.",
                         permanent: true, defaultOn: true,
                         items: { children(of: h + "/Library/Caches") { $0.hasPrefix("com.apple.") || $0 == "Broomwise" } }),
            JunkCategory(id: "logs", title: "Logs", icon: "doc.text",
                         detail: "~/Library/Logs. Deleted permanently.",
                         permanent: true, defaultOn: true,
                         items: { children(of: h + "/Library/Logs") }),
            JunkCategory(id: "xcode", title: "Xcode build junk", icon: "hammer",
                         detail: "DerivedData, device support, simulator caches. Rebuilt on demand.",
                         permanent: true, defaultOn: true,
                         items: {
                             children(of: h + "/Library/Developer/Xcode/DerivedData")
                             + children(of: h + "/Library/Developer/Xcode/iOS DeviceSupport")
                             + children(of: h + "/Library/Developer/Xcode/watchOS DeviceSupport")
                             + existing([h + "/Library/Developer/CoreSimulator/Caches"])
                         }),
            JunkCategory(id: "devcache", title: "Developer caches", icon: "terminal",
                         detail: "npm, uv and pip download caches. Re-downloaded when needed.",
                         permanent: true, defaultOn: true,
                         items: { existing([h + "/.npm/_cacache", h + "/.cache/uv", h + "/.cache/pip"]) }),
            JunkCategory(id: "trash", title: "Trash", icon: "trash",
                         detail: "Empties your Trash permanently. Needs Full Disk Access to read.",
                         permanent: true, defaultOn: true,
                         items: { children(of: h + "/.Trash") }),
            JunkCategory(id: "installers", title: "Old installers in Downloads", icon: "shippingbox",
                         detail: ".dmg / .pkg / .iso older than 14 days. Moved to Trash.",
                         permanent: false, defaultOn: false,
                         items: {
                             let cutoff = Date().addingTimeInterval(-14 * 86400)
                             return children(of: h + "/Downloads").filter { u in
                                 guard ["dmg", "pkg", "iso"].contains(u.pathExtension.lowercased()) else { return false }
                                 let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                                 return (d ?? Date()) < cutoff
                             }
                         }),
            JunkCategory(id: "iosbackups", title: "iPhone/iPad backups", icon: "iphone",
                         detail: "Old device backups. Moved to Trash. Review before cleaning.",
                         permanent: false, defaultOn: false,
                         items: { children(of: h + "/Library/Application Support/MobileSync/Backup") }),
        ]
    }
}

@MainActor
final class JunkModel: ObservableObject {
    let cats = JunkCatalog.all()
    @Published var items: [String: [JunkItem]] = [:]
    @Published var selected: Set<String> = []
    @Published var scanning = false
    @Published var cleaning = false
    @Published var scanned = false
    @Published var message = ""

    var totalFound: Int64 { items.values.flatMap { $0 }.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { items.values.flatMap { $0 }.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func total(_ c: JunkCategory) -> Int64 { (items[c.id] ?? []).reduce(0) { $0 + $1.size } }
    func allSelected(_ c: JunkCategory) -> Bool {
        let l = items[c.id] ?? []
        return !l.isEmpty && l.allSatisfy { selected.contains($0.id) }
    }
    func setAll(_ c: JunkCategory, _ on: Bool) {
        let ids = (items[c.id] ?? []).map(\.id)
        if on { selected.formUnion(ids) } else { selected.subtract(ids) }
    }

    func scan() async {
        scanning = true; message = ""; items = [:]; selected = []
        for c in cats {
            let urls = c.items()
            let sz = await sizes(of: urls)
            let list = urls.map { JunkItem(url: $0, size: sz[$0] ?? 0, categoryID: c.id) }
                .filter { $0.size > 0 }
                .sorted { $0.size > $1.size }
            items[c.id] = list
            if c.defaultOn { selected.formUnion(list.map(\.id)) }
        }
        scanning = false; scanned = true
    }

    func clean() async {
        cleaning = true
        var res = RemoveResult()
        for c in cats {
            let chosen = (items[c.id] ?? []).filter { selected.contains($0.id) }.map { ($0.url, $0.size) }
            if chosen.isEmpty { continue }
            let perm = c.permanent
            let r = await Task.detached { Remover.remove(chosen, permanent: perm) }.value
            res.merge(r)
        }
        await scan()
        var msg = "Cleaned \(res.removed) items, \(Fmt.bytes(res.freed))."
        if !res.errors.isEmpty { msg += " \(res.errors.count) skipped (in use or protected)." }
        message = msg
        cleaning = false
    }
}

struct CleanupView: View {
    @ObservedObject var model: JunkModel
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PaneHeader(title: "Cleanup", subtitle: "Find junk, review it, then clean. Nothing is deleted until you confirm.")
            HStack {
                Button(model.scanning ? "Scanning…" : (model.scanned ? "Rescan" : "Scan")) { Task { await model.scan() } }
                    .disabled(model.scanning || model.cleaning)
                if model.scanning || model.cleaning { ProgressView().controlSize(.small) }
                Spacer()
                Text("Selected: \(Fmt.bytes(model.selectedSize))").foregroundStyle(.secondary)
                Button("Clean selected") { confirm = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.selected.isEmpty || model.scanning || model.cleaning)
            }
            if !model.message.isEmpty { Text(model.message).foregroundStyle(.green) }
            if !model.scanned && !model.scanning {
                ContentUnavailableView("Ready to scan", systemImage: "sparkles", description: Text("Press Scan to see what can be cleaned."))
            } else {
                List {
                    ForEach(model.cats) { c in
                        if !(model.items[c.id] ?? []).isEmpty {
                            CategoryRow(model: model, cat: c)
                        }
                    }
                }
            }
        }
        .padding()
        .confirmationDialog("Clean \(Fmt.bytes(model.selectedSize))?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Clean", role: .destructive) { Task { await model.clean() } }
        } message: {
            Text("Cache/log/dev categories are deleted permanently (they regenerate). Installers and backups go to the Trash. All actions are logged. Use at your own risk: no responsibility is taken for data loss.")
        }
    }
}

struct CategoryRow: View {
    @ObservedObject var model: JunkModel
    let cat: JunkCategory

    var body: some View {
        DisclosureGroup {
            ForEach((model.items[cat.id] ?? []).prefix(200)) { item in
                Toggle(isOn: Binding(
                    get: { model.selected.contains(item.id) },
                    set: { on in if on { model.selected.insert(item.id) } else { model.selected.remove(item.id) } }
                )) {
                    HStack {
                        Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(Fmt.bytes(item.size)).foregroundStyle(.secondary).font(.caption)
                    }
                }
                .toggleStyle(.checkbox)
            }
        } label: {
            Toggle(isOn: Binding(get: { model.allSelected(cat) }, set: { model.setAll(cat, $0) })) {
                HStack {
                    Image(systemName: cat.icon).frame(width: 22)
                    VStack(alignment: .leading) {
                        Text(cat.title).bold()
                        Text(cat.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Fmt.bytes(model.total(cat))).bold()
                }
            }
            .toggleStyle(.checkbox)
        }
        .padding(.vertical, 2)
    }
}
