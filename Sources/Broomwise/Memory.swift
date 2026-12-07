import SwiftUI
import AppKit

struct ProcGroup: Identifiable {
    let name: String
    let path: String
    var rssKB: Int64
    var count: Int
    var app: NSRunningApplication?
    var id: String { path }
}

@MainActor
final class MemoryModel: ObservableObject {
    @Published var groups: [ProcGroup] = []
    @Published var mem = memoryStats()
    @Published var loading = false

    func refresh() async {
        loading = true
        let raw = await Task.detached { sh("/bin/ps", ["-axo", "pid=,rss=,comm="]).out }.value
        var map: [String: ProcGroup] = [:]
        for line in raw.split(separator: "\n") {
            let p = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard p.count == 3, let rss = Int64(p[1]) else { continue }
            let comm = String(p[2])
            var key = comm, name = (comm as NSString).lastPathComponent
            if let r = comm.range(of: ".app/") {
                key = String(comm[..<r.lowerBound]) + ".app"
                name = ((key as NSString).lastPathComponent as NSString).deletingPathExtension
            }
            var g = map[key] ?? ProcGroup(name: name, path: key, rssKB: 0, count: 0)
            g.rssKB += rss; g.count += 1
            map[key] = g
        }
        let apps = Dictionary(NSWorkspace.shared.runningApplications.compactMap { a in
            a.bundleURL.map { ($0.path, a) } }, uniquingKeysWith: { a, _ in a })
        groups = map.values.map { var g = $0; g.app = apps[g.path]; return g }
            .sorted { $0.rssKB > $1.rssKB }
            .prefix(60).map { $0 }
        mem = memoryStats()
        loading = false
    }
}

struct MemoryView: View {
    @ObservedObject var model: MemoryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PaneHeader(title: "Memory & Processes", subtitle: "What is using your RAM right now. Quit apps you don't need.")
            HStack {
                ProgressView(value: Double(model.mem.used), total: Double(max(model.mem.total, 1)))
                    .frame(width: 220)
                Text("\(Fmt.bytes(Int64(model.mem.used))) of \(Fmt.bytes(Int64(model.mem.total))) in use")
                    .foregroundStyle(.secondary)
                Spacer()
                if model.loading { ProgressView().controlSize(.small) }
                Button("Refresh") { Task { await model.refresh() } }
            }
            List(model.groups) { g in
                HStack {
                    if g.app != nil {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: g.path)).resizable().frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "gearshape").frame(width: 22, height: 22).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading) {
                        Text(g.name)
                        Text(g.app != nil ? "App · \(g.count) processes" : "Background process")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Fmt.bytes(g.rssKB * 1024)).bold()
                    if let app = g.app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                        Button("Quit") { app.terminate(); Task { try? await Task.sleep(nanoseconds: 1_000_000_000); await model.refresh() } }
                        Button("Force") { app.forceTerminate(); Task { try? await Task.sleep(nanoseconds: 700_000_000); await model.refresh() } }
                    }
                }
            }
        }
        .padding()
        .task { if model.groups.isEmpty { await model.refresh() } }
    }
}
