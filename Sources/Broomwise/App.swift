import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case overview = "Overview", cleanup = "Cleanup", uninstaller = "Uninstaller",
         startup = "Startup Items", memory = "Memory", spaceLens = "Space Lens", largeFiles = "Large Files"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.67percent"
        case .cleanup: return "sparkles"
        case .uninstaller: return "trash.square"
        case .startup: return "power"
        case .memory: return "memorychip"
        case .spaceLens: return "chart.pie"
        case .largeFiles: return "doc.zipper"
        }
    }
}

struct PaneHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.largeTitle.bold())
            Text(subtitle).foregroundStyle(.secondary)
        }
    }
}

struct ContentView: View {
    @State private var pane: Pane? = .overview
    @StateObject private var junk = JunkModel()
    @StateObject private var uninstall = UninstallModel()
    @StateObject private var startup = StartupModel()
    @StateObject private var memory = MemoryModel()
    @StateObject private var lens = LensModel()
    @StateObject private var large = LargeFilesModel()

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in
                Label(p.rawValue, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            switch pane ?? .overview {
            case .overview: OverviewView(junk: junk, startup: startup) { pane = .cleanup }
            case .cleanup: CleanupView(model: junk)
            case .uninstaller: UninstallerView(model: uninstall)
            case .startup: StartupView(model: startup)
            case .memory: MemoryView(model: memory)
            case .spaceLens: SpaceLensView(model: lens)
            case .largeFiles: LargeFilesView(model: large)
            }
        }
    }
}

struct OverviewView: View {
    @ObservedObject var junk: JunkModel
    @ObservedObject var startup: StartupModel
    var goCleanup: () -> Void
    @State private var disk = diskStats()
    @State private var mem = memoryStats()
    @State private var fda = hasFullDiskAccess()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PaneHeader(title: "Broomwise", subtitle: "An open-source cleaner for macOS. Nothing runs in the background; everything is on demand.")
                if !fda {
                    GroupBox {
                        HStack {
                            Text("Full Disk Access is off. Trash and some caches can't be read. Add this app in System Settings → Privacy & Security → Full Disk Access, then relaunch.")
                            Spacer()
                            Button("Open settings") { openFullDiskAccessSettings() }
                        }
                    }
                }
                GroupBox {
                    Label("Use at your own risk. Broomwise is free, open-source software with no warranty. We take no responsibility for any data loss. Back up your Mac and check every list before you confirm.",
                          systemImage: "exclamationmark.triangle.fill")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(alignment: .top, spacing: 16) {
                    card("Disk", icon: "internaldrive") {
                        let used = disk.total - disk.available
                        ProgressView(value: Double(used), total: Double(max(disk.total, 1)))
                        Text("\(Fmt.bytes(used)) used · \(Fmt.bytes(disk.available)) free").font(.callout)
                    }
                    card("Memory", icon: "memorychip") {
                        ProgressView(value: Double(mem.used), total: Double(max(mem.total, 1)))
                        Text("\(Fmt.bytes(Int64(mem.used))) of \(Fmt.bytes(Int64(mem.total)))").font(.callout)
                    }
                    card("Reclaimable junk", icon: "sparkles") {
                        if junk.scanning { ProgressView().controlSize(.small) }
                        else if junk.scanned { Text(Fmt.bytes(junk.totalFound)).font(.title.bold()) }
                        else { Text("Not scanned yet").foregroundStyle(.secondary) }
                        HStack {
                            Button(junk.scanned ? "Review" : "Scan now") {
                                if !junk.scanned { Task { await junk.scan() } }
                                goCleanup()
                            }
                        }
                    }
                }
                Text("Every deletion is logged to ~/Library/Application Support/Broomwise/deletions.log. Protected paths (iCloud, Keychains, SSH keys, top-level folders) can never be deleted by this app.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .onAppear { disk = diskStats(); mem = memoryStats(); fda = hasFullDiskAccess() }
    }

    func card<C: View>(_ title: String, icon: String, @ViewBuilder _ content: () -> C) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: { Label(title, systemImage: icon) }
    }
}

@main
struct BroomwiseApp: App {
    var body: some Scene {
        WindowGroup("Broomwise") {
            ContentView().frame(minWidth: 980, minHeight: 640)
        }
    }
}
