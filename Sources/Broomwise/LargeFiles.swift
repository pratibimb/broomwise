import SwiftUI
import AppKit

struct BigFile: Identifiable {
    let url: URL
    let size: Int64
    let modified: Date?
    var id: String { url.path }
}

@MainActor
final class LargeFilesModel: ObservableObject {
    @Published var files: [BigFile] = []
    @Published var checked: Set<String> = []
    @Published var minMB = 500
    @Published var loading = false
    @Published var scanned = false
    @Published var message = ""

    var checkedSize: Int64 { files.filter { checked.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func scan() async {
        loading = true; message = ""; checked = []
        let mb = minMB
        let result: [BigFile] = await Task.detached {
            let bytes = Int64(mb) * 1_048_576
            let q = "kMDItemFSSize > \(bytes) && kMDItemContentTypeTree != 'public.folder'"
            let paths = sh("/usr/bin/mdfind", ["-onlyin", NSHomeDirectory(), q]).out.split(separator: "\n").map(String.init)
            let skip = ["/Library/CloudStorage", "/Library/Mobile Documents", ".photoslibrary", ".app/", "/.git/", "/Library/Developer/CoreSimulator"]
            var out: [BigFile] = []
            for p in paths where !skip.contains(where: { p.contains($0) }) {
                let u = URL(fileURLWithPath: p)
                guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                      let s = v.fileSize else { continue }
                out.append(BigFile(url: u, size: Int64(s), modified: v.contentModificationDate))
            }
            return out.sorted { $0.size > $1.size }
        }.value
        files = result; loading = false; scanned = true
    }

    func trashChecked() async {
        let items = files.filter { checked.contains($0.id) }.map { ($0.url, $0.size) }
        let r = await Task.detached { Remover.remove(items, permanent: false) }.value
        message = "Moved \(r.removed) files (\(Fmt.bytes(r.freed))) to Trash." + (r.errors.isEmpty ? "" : " Skipped: \(r.errors.count).")
        await scan()
    }
}

struct LargeFilesView: View {
    @ObservedObject var model: LargeFilesModel
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PaneHeader(title: "Large Files", subtitle: "Big files in your home folder (Spotlight index). Review, then move to Trash.")
            HStack {
                Picker("Larger than", selection: $model.minMB) {
                    Text("100 MB").tag(100); Text("500 MB").tag(500); Text("1 GB").tag(1024); Text("5 GB").tag(5120)
                }.frame(width: 220)
                Button(model.loading ? "Scanning…" : "Scan") { Task { await model.scan() } }.disabled(model.loading)
                if model.loading { ProgressView().controlSize(.small) }
                Spacer()
                Text("Selected: \(Fmt.bytes(model.checkedSize))").foregroundStyle(.secondary)
                Button("Move to Trash") { confirm = true }.buttonStyle(.borderedProminent)
                    .disabled(model.checked.isEmpty || model.loading)
            }
            if !model.message.isEmpty { Text(model.message).foregroundStyle(.green) }
            if !model.scanned && !model.loading {
                ContentUnavailableView("Ready to scan", systemImage: "doc.zipper", description: Text("Press Scan to find large files."))
            } else {
                List(model.files) { f in
                    Toggle(isOn: Binding(
                        get: { model.checked.contains(f.id) },
                        set: { on in if on { model.checked.insert(f.id) } else { model.checked.remove(f.id) } }
                    )) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(f.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Text(f.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                            }
                            Spacer()
                            if let m = f.modified { Text(m.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary) }
                            Text(Fmt.bytes(f.size)).bold().frame(width: 80, alignment: .trailing)
                            Button { NSWorkspace.shared.activateFileViewerSelecting([f.url]) } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless)
                        }
                    }.toggleStyle(.checkbox)
                }
            }
        }
        .padding()
        .confirmationDialog("Move \(Fmt.bytes(model.checkedSize)) to Trash?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { Task { await model.trashChecked() } }
        } message: { Text("You can restore them from the Trash until you empty it.") }
    }
}
