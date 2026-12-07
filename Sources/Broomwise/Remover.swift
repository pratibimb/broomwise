import Foundation

/// Hard guardrails: nothing outside these rules is ever deleted.
enum Safety {
    // Cloud-synced or secret locations: deleting here could propagate to the cloud or lose keys.
    // Lowercase, because the default macOS filesystem ignores letter case.
    static let denied = ["/library/mobile documents", "/library/cloudstorage", "/library/keychains", "/.ssh", "/.gnupg"]

    static func realPath(_ path: String) -> String? {
        guard let r = realpath(path, nil) else { return nil }
        defer { free(r) }
        return String(cString: r)
    }

    static func allowed(_ url: URL, home: String = NSHomeDirectory()) -> Bool {
        let std = url.standardizedFileURL
        // Resolve symlinks in the parent folders, so a link cannot lead a delete into a protected place.
        // The last component stays as is: removing a symlink removes the link, not its target.
        guard let parent = realPath(std.deletingLastPathComponent().path),
              let home = realPath(home) else { return false }
        let p = (parent == "/" ? "" : parent) + "/" + std.lastPathComponent
        let low = p.lowercased()
        // /Applications/Foo.app (top-level bundles only)
        if low.hasPrefix("/applications/"), low.hasSuffix(".app"), p.split(separator: "/").count == 2 { return true }
        guard p.hasPrefix(home + "/") else { return false }
        for d in denied where (low + "/").contains(d + "/") { return false }
        let rel = low.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        if rel.count < 2 { return false }                       // never a top-level home item
        if rel[0] == "library" {
            if rel.count < 3 { return false }                   // never ~/Library/<X> itself
            if rel.contains(where: { $0.hasPrefix("com.apple.") }) { return false }
        }
        return true
    }
}

struct RemoveResult {
    var freed: Int64 = 0
    var removed = 0
    var errors: [String] = []
    mutating func merge(_ o: RemoveResult) {
        freed += o.freed; removed += o.removed; errors += o.errors
    }
}

enum Remover {
    static let logDir = NSHomeDirectory() + "/Library/Application Support/Broomwise"

    /// permanent == false -> Trash (recoverable). Every deletion is logged.
    static func remove(_ items: [(URL, Int64)], permanent: Bool) -> RemoveResult {
        var r = RemoveResult()
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: Date())
        var log = ""
        for (url, size) in items {
            guard Safety.allowed(url) else {
                r.errors.append("Blocked (protected path): \(url.path)")
                continue
            }
            do {
                if permanent { try fm.removeItem(at: url) }
                else { try fm.trashItem(at: url, resultingItemURL: nil) }
                r.freed += size
                r.removed += 1
                // File names may contain newlines or tabs; strip them so they cannot forge log lines.
                let safe = url.path.components(separatedBy: .controlCharacters).joined(separator: "?")
                log += "\(stamp)\t\(permanent ? "DELETE" : "TRASH")\t\(size)\t\(safe)\n"
            } catch {
                r.errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !log.isEmpty {
            try? fm.createDirectory(atPath: logDir, withIntermediateDirectories: true)
            let path = logDir + "/deletions.log"
            if let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile(); h.write(Data(log.utf8)); try? h.close()
            } else {
                try? log.write(toFile: path, atomically: true, encoding: .utf8)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
        return r
    }
}
