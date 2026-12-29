import Foundation
import Darwin

/// 不綁定 MainActor 的實際掃描 / 刪除邏輯，會在背景執行緒呼叫
enum Cleaner {
    static let home = NSHomeDirectory()

    // MARK: - 安全檢查

    private static var protectedPaths: Set<String> {
        let names = ["", "/Library", "/Documents", "/Desktop", "/Downloads", "/Pictures",
                     "/Movies", "/Music", "/Library/Caches", "/Library/Logs", "/.Trash",
                     "/Library/Containers", "/Library/Application Support"]
        var set = Set(names.map { home + $0 })
        set.formUnion(["/", "/System", "/Library", "/Users", "/Applications", "/private",
                       "/private/var", "/var", "/usr", "/bin", "/sbin", "/etc",
                       "/Library/Caches", "/Library/Logs", "/Library/Updates"])
        return set
    }

    /// 只允許刪除白名單根目錄底下、且有一定深度的路徑
    static func isSafe(_ path: String) -> Bool {
        let std = (path as NSString).standardizingPath
        guard !std.contains("/../"), !protectedPaths.contains(std) else { return false }
        guard (std as NSString).pathComponents.count >= 4 else { return false }
        let allowedRoots = [home + "/", "/Library/", "/private/var/log/", "/var/log/"]
        return allowedRoots.contains { std.hasPrefix($0) }
    }

    // MARK: - 路徑展開與大小計算

    static func expand(_ pattern: String) -> [String] {
        var gt = glob_t()
        defer { globfree(&gt) }
        guard glob(pattern, GLOB_TILDE | GLOB_NOSORT, nil, &gt) == 0 else { return [] }
        var result: [String] = []
        for i in 0..<Int(gt.gl_pathc) {
            if let cstr = gt.gl_pathv[i] {
                result.append(String(cString: cstr))
            }
        }
        return result
    }

    static func allocatedSize(of path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
                                      .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let top = try? url.resourceValues(forKeys: Set(keys)) else { return 0 }
        if top.isSymbolicLink == true { return 0 }
        if top.isDirectory != true { return fileSize(top) }

        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        for case let child as URL in enumerator {
            if let values = try? child.resourceValues(forKeys: Set(keys)) {
                total += fileSize(values)
            }
        }
        return total
    }

    private static func fileSize(_ v: URLResourceValues) -> Int64 {
        guard v.isRegularFile == true else { return 0 }
        return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
    }

    // MARK: - 掃描

    static func scan(_ c: CleanupCategory) -> ScanResult {
        var bytes: Int64 = 0
        var count = 0
        for path in (c.userGlobs + c.adminGlobs).flatMap(expand) where isSafe(path) {
            bytes += allocatedSize(of: path)
            count += 1
        }
        var detail: String? = count > 0 ? "\(count) 個項目" : "無項目"

        switch c.special {
        case .timeMachine:
            let n = timeMachineSnapshots().count
            detail = n > 0 ? "\(n) 個本機快照（大小由系統管理）" : "無本機快照"
        case .docker:
            let info = dockerReclaimable()
            bytes += info.bytes
            detail = info.detail
        case nil:
            break
        }
        return ScanResult(bytes: bytes, itemCount: count, detail: detail)
    }

    static func timeMachineSnapshots() -> [String] {
        let r = Shell.run("/usr/bin/tmutil", ["listlocalsnapshotdates", "/"])
        guard r.status == 0 else { return [] }
        return r.output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.range(of: #"^\d{4}-\d{2}-\d{2}-\d{6}$"#, options: .regularExpression) != nil }
    }

    static func dockerReclaimable() -> (bytes: Int64, detail: String) {
        let r = Shell.runZsh(
            "command -v docker >/dev/null 2>&1 || exit 127; docker system df --format '{{.Type}}|{{.Reclaimable}}'"
        )
        if r.status == 127 { return (0, "未安裝 Docker") }
        if r.status != 0 { return (0, "Docker 未啟動") }

        var total: Int64 = 0
        for line in r.output.split(separator: "\n") {
            let parts = line.split(separator: "|")
            guard parts.count == 2 else { continue }
            if parts[0].localizedCaseInsensitiveContains("volume") { continue } // 不清理 Volumes
            total += parseDockerSize(String(parts[1]))
        }
        return (total, "可回收空間（不含 Volumes）")
    }

    /// 解析 "1.23GB (45%)" 這類 Docker 輸出（十進位單位）
    static func parseDockerSize(_ s: String) -> Int64 {
        let token = s.trimmingCharacters(in: .whitespaces)
            .split(separator: " ").first.map(String.init) ?? ""
        let units: [(String, Double)] = [("TB", 1e12), ("GB", 1e9), ("MB", 1e6),
                                         ("kB", 1e3), ("KB", 1e3), ("B", 1)]
        for (unit, multiplier) in units where token.hasSuffix(unit) {
            if let value = Double(token.dropLast(unit.count)) {
                return Int64(value * multiplier)
            }
        }
        return 0
    }

    // MARK: - 清理

    /// 處理不需管理者權限的項目，回傳紀錄文字
    static func cleanUserItems(_ c: CleanupCategory) -> [String] {
        var logs: [String] = []
        var removed = 0
        var skipped = 0
        let fm = FileManager.default

        for path in c.userGlobs.flatMap(expand) where isSafe(path) {
            do {
                try fm.removeItem(atPath: path)
                removed += 1
            } catch {
                // FileManager 遇到第一個錯誤就會停止；改用 rm -rf 盡可能刪除剩餘內容
                Shell.run("/bin/rm", ["-rf", "--", path])
                if fm.fileExists(atPath: path) { skipped += 1 } else { removed += 1 }
            }
        }
        if removed + skipped > 0 {
            var line = "[\(c.title)] 已刪除 \(removed) 項"
            if skipped > 0 { line += "，\(skipped) 項部分略過（使用中或無權限）" }
            logs.append(line)
        }

        for cmd in c.userCommands {
            let r = Shell.runZsh(cmd.script)
            logs.append("[\(c.title)] \(cmd.label) → \(r.status == 0 ? "完成" : "略過（未安裝或未啟動）")")
        }
        return logs
    }

    /// 將所有需要 root 的工作合併為一個腳本，只需輸入一次密碼
    static func buildAdminScript(for categories: [CleanupCategory]) -> String? {
        var lines = ["#!/bin/bash", "set +e"]
        var hasWork = false

        for c in categories {
            let paths = c.adminGlobs.flatMap(expand).filter(isSafe)
            if !paths.isEmpty {
                hasWork = true
                lines.append("echo \(Shell.quote("[\(c.title)] 清理 \(paths.count) 個系統項目"))")
                for p in paths {
                    let q = Shell.quote(p)
                    lines.append("/bin/rm -rf -- \(q) 2>/dev/null || echo '  略過（受系統保護）：'\(q)")
                }
            }
            if c.special == .timeMachine {
                let snapshots = timeMachineSnapshots()
                if !snapshots.isEmpty {
                    hasWork = true
                    lines.append("echo \(Shell.quote("[\(c.title)] 刪除 \(snapshots.count) 個本機快照"))")
                    for s in snapshots {
                        lines.append("/usr/bin/tmutil deletelocalsnapshots \(Shell.quote(s)) >/dev/null")
                    }
                }
            }
        }
        lines.append("exit 0")
        return hasWork ? lines.joined(separator: "\n") : nil
    }
}
