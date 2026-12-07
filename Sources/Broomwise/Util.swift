import Foundation
import AppKit
import Darwin

enum Fmt {
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}

/// Run an executable and capture stdout. Blocking.
@discardableResult
func sh(_ exe: String, _ args: [String] = []) -> (out: String, code: Int32) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return ("", -1) }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (String(decoding: data, as: UTF8.self), p.terminationStatus)
}

/// Disk usage (allocated) of a file or folder, via `du`.
func diskUsage(of url: URL) -> Int64 {
    let r = sh("/usr/bin/du", ["-sk", url.path])
    guard let first = r.out.split(whereSeparator: { $0 == "\t" || $0 == " " }).first,
          let kb = Int64(first) else { return 0 }
    return kb * 1024
}

/// Sizes for many URLs with bounded concurrency.
func sizes(of urls: [URL], concurrency: Int = 8) async -> [URL: Int64] {
    var result: [URL: Int64] = [:]
    await withTaskGroup(of: (URL, Int64).self) { group in
        var i = 0
        while i < min(concurrency, urls.count) {
            let u = urls[i]; i += 1
            group.addTask { (u, diskUsage(of: u)) }
        }
        for await (u, s) in group {
            result[u] = s
            if i < urls.count {
                let n = urls[i]; i += 1
                group.addTask { (n, diskUsage(of: n)) }
            }
        }
    }
    return result
}

func children(of path: String, skip: (String) -> Bool = { _ in false }) -> [URL] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
    return names
        .filter { $0 != ".DS_Store" && $0 != ".localized" && !skip($0) }
        .map { URL(fileURLWithPath: path).appendingPathComponent($0) }
}

func hasFullDiskAccess() -> Bool {
    let probe = NSHomeDirectory() + "/Library/Safari"
    guard FileManager.default.fileExists(atPath: probe) else { return true }
    return (try? FileManager.default.contentsOfDirectory(atPath: probe)) != nil
}

func openFullDiskAccessSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
}

func openLoginItemsSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
}

func copyToPasteboard(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}

func shellQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

struct MemStats {
    var used: UInt64
    var total: UInt64
}

func memoryStats() -> MemStats {
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
    var info = vm_statistics64()
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
        }
    }
    let total = ProcessInfo.processInfo.physicalMemory
    guard kr == KERN_SUCCESS else { return MemStats(used: 0, total: total) }
    let page = UInt64(sysconf(_SC_PAGESIZE))
    let used = (UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * page
    return MemStats(used: used, total: total)
}

func diskStats() -> (total: Int64, available: Int64) {
    let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
    let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys)
    return (Int64(v?.volumeTotalCapacity ?? 0), v?.volumeAvailableCapacityForImportantUsage ?? 0)
}
