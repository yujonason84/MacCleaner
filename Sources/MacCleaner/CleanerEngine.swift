import Foundation
import SwiftUI

extension Int64 {
    var formattedBytes: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

@MainActor
final class CleanerEngine: ObservableObject {
    @Published var categories: [CleanupCategory] = CleanupCategory.all
    @Published private(set) var isBusy = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var statusMessage = "準備就緒"
    @Published private(set) var log: [String] = []
    @Published private(set) var freeSpace: Int64 = 0
    @Published private(set) var totalSpace: Int64 = 0
    @Published private(set) var hasFullDiskAccess = true

    init() {
        refreshDiskSpace()
        checkFullDiskAccess()
    }

    var selectedBytes: Int64 {
        categories.filter(\.isEnabled).compactMap { $0.result?.bytes }.reduce(0, +)
    }

    var hasSelection: Bool { categories.contains { $0.isEnabled } }

    var usedFraction: Double {
        guard totalSpace > 0 else { return 0 }
        return min(1, max(0, Double(totalSpace - freeSpace) / Double(totalSpace)))
    }

    // MARK: - 磁碟與權限

    func refreshDiskSpace() {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        if let v = try? url.resourceValues(forKeys: keys) {
            freeSpace = v.volumeAvailableCapacityForImportantUsage ?? 0
            totalSpace = Int64(v.volumeTotalCapacity ?? 0)
        }
    }

    /// 以讀取 ~/Library/Safari 判斷是否已取得「完全磁碟取用權限」
    func checkFullDiskAccess() {
        let probe = NSHomeDirectory() + "/Library/Safari"
        guard FileManager.default.fileExists(atPath: probe) else {
            hasFullDiskAccess = true
            return
        }
        hasFullDiskAccess = (try? FileManager.default.contentsOfDirectory(atPath: probe)) != nil
    }

    // MARK: - 掃描

    func scan() async {
        guard !isBusy else { return }
        isBusy = true
        progress = 0
        checkFullDiskAccess()
        appendLog("開始掃描…")

        for i in categories.indices {
            categories[i].status = .scanning
            statusMessage = "掃描中：\(categories[i].title)"
            let category = categories[i]
            let result = await Task.detached(priority: .userInitiated) {
                Cleaner.scan(category)
            }.value
            categories[i].result = result
            categories[i].status = .ready
            progress = Double(i + 1) / Double(categories.count)
        }

        refreshDiskSpace()
        statusMessage = "掃描完成，可清理約 \(selectedBytes.formattedBytes)"
        appendLog(statusMessage)
        isBusy = false
    }

    // MARK: - 一鍵清理

    func cleanAll() async {
        guard !isBusy else { return }
        let indices = categories.indices.filter { categories[$0].isEnabled }
        guard !indices.isEmpty else { return }

        isBusy = true
        progress = 0
        refreshDiskSpace()
        let freeBefore = freeSpace
        let totalSteps = Double(indices.count * 2 + 1)
        var step = 0.0
        appendLog("===== 開始清理 =====")

        // 1. 一般使用者權限即可處理的項目
        for i in indices {
            categories[i].status = .cleaning
            statusMessage = "清理中：\(categories[i].title)"
            let category = categories[i]
            let lines = await Task.detached(priority: .userInitiated) {
                Cleaner.cleanUserItems(category)
            }.value
            for line in lines { appendLog(line) }
            step += 1
            progress = step / totalSteps
        }

        // 2. 需要管理者權限的項目（合併成一次授權）
        let selected = indices.map { categories[$0] }
        let adminScript = await Task.detached { Cleaner.buildAdminScript(for: selected) }.value
        if let script = adminScript {
            statusMessage = "等待管理者授權…"
            appendLog("執行系統層級項目（需要輸入管理者密碼）")
            let r = await Task.detached { Shell.runAsAdmin(script: script) }.value
            if r.status == 0 {
                for line in r.output.split(separator: "\n") where !line.isEmpty {
                    appendLog(String(line))
                }
            } else {
                appendLog("系統層級項目未執行：\(r.output.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
        }
        step += 1
        progress = step / totalSteps

        // 3. 重新計算各項目大小，得出實際釋放量
        for i in indices {
            statusMessage = "重新計算：\(categories[i].title)"
            let category = categories[i]
            let before = category.result?.bytes ?? 0
            let after = await Task.detached(priority: .userInitiated) {
                Cleaner.scan(category)
            }.value
            categories[i].result = after
            categories[i].status = .done(max(0, before - after.bytes))
            step += 1
            progress = step / totalSteps
        }

        refreshDiskSpace()
        let gained = max(0, freeSpace - freeBefore)
        statusMessage = "清理完成！可用空間增加 \(gained.formattedBytes)（APFS 可能需要幾分鐘才會完全反映）"
        appendLog(statusMessage)
        appendLog("===== 清理結束 =====")
        isBusy = false
    }

    // MARK: - 紀錄

    private func appendLog(_ text: String) {
        let time = Date().formatted(date: .omitted, time: .standard)
        log.append("[\(time)] \(text)")
        if log.count > 2000 { log.removeFirst(log.count - 2000) }
    }
}
