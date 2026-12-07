import SwiftUI
import AppKit

struct Entry: Identifiable {
    let url: URL
    let size: Int64
    let isDir: Bool
    var id: String { url.path }
}

@MainActor
final class LensModel: ObservableObject {
    @Published var current = URL(fileURLWithPath: NSHomeDirectory())
    @Published var entries: [Entry] = []
    @Published var loading = false
    @Published var message = ""
    private var stack: [URL] = []

    var maxSize: Int64 { entries.map(\.size).max() ?? 1 }
    var canGoUp: Bool { !stack.isEmpty }

    func scan() async {
        loading = true; message = ""
        let urls = children(of: current.path)
        let sz = await sizes(of: urls)
        entries = urls.map { u in
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir)
            return Entry(url: u, size: sz[u] ?? 0, isDir: isDir.boolValue)
        }.sorted { $0.size > $1.size }
        loading = false
    }

    func open(_ u: URL) async { stack.append(current); current = u; await scan() }
    func up() async { if let p = stack.popLast() { current = p; await scan() } }
    func choose() async {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
        if p.runModal() == .OK, let u = p.url { stack = []; current = u; await scan() }
    }
    func trash(_ e: Entry) async {
        let r = await Task.detached { Remover.remove([(e.url, e.size)], permanent: false) }.value
        message = r.errors.isEmpty ? "Moved \(e.url.lastPathComponent) to Trash." : r.errors.joined(separator: "; ")
        await scan()
    }
}

struct SpaceLensView: View {
    @ObservedObject var model: LensModel
    @State private var pending: Entry?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PaneHeader(title: "Space Lens", subtitle: "See what is taking up space. Click a folder to drill in.")
            HStack {
                Button { Task { await model.up() } } label: { Label("Up", systemImage: "chevron.left") }.disabled(!model.canGoUp)
                Text(model.current.path).font(.callout.monospaced()).lineLimit(1).truncationMode(.head)
                Spacer()
                if model.loading { ProgressView().controlSize(.small) }
                Button("Choose folder…") { Task { await model.choose() } }
                Button("Rescan") { Task { await model.scan() } }
            }
            if !model.message.isEmpty { Text(model.message).foregroundStyle(.green) }
            List(model.entries) { e in
                HStack {
                    Image(systemName: e.isDir ? "folder.fill" : "doc").foregroundStyle(e.isDir ? Color.accentColor : Color.secondary).frame(width: 22)
                    Text(e.url.lastPathComponent).lineLimit(1).truncationMode(.middle).frame(width: 260, alignment: .leading)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.55))
                            .frame(width: max(2, geo.size.width * CGFloat(e.size) / CGFloat(max(model.maxSize, 1))))
                    }.frame(height: 10)
                    Text(Fmt.bytes(e.size)).frame(width: 80, alignment: .trailing).bold()
                    Button { NSWorkspace.shared.activateFileViewerSelecting([e.url]) } label: { Image(systemName: "magnifyingglass") }.help("Reveal in Finder")
                    Button { pending = e } label: { Image(systemName: "trash") }.help("Move to Trash")
                        .disabled(!Safety.allowed(e.url))
                }
                .contentShape(Rectangle())
                .onTapGesture { if e.isDir { Task { await model.open(e.url) } } }
            }
        }
        .padding()
        .confirmationDialog("Move \(pending?.url.lastPathComponent ?? "") to Trash?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { e in
            Button("Move to Trash", role: .destructive) { Task { await model.trash(e) } }
        }
        .task { if model.entries.isEmpty { await model.scan() } }
    }
}
