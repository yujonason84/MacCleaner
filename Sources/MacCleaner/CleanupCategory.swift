import Foundation

struct ToolCommand {
    let label: String
    let script: String
}

struct ScanResult {
    var bytes: Int64
    var itemCount: Int
    var detail: String?
}

struct CleanupCategory: Identifiable {
    enum Special { case timeMachine, docker }

    enum Status {
        case pending, scanning, ready, cleaning
        case done(Int64)
        case failed(String)
    }

    let id: String
    let title: String
    let subtitle: String
    let icon: String
    /// 標示刪除後無法重新產生的資料（例如 iOS 備份）
    var isDestructive = false
    /// 以使用者身分刪除的路徑（支援萬用字元）
    var userGlobs: [String] = []
    /// 需管理者權限刪除的路徑（支援萬用字元）
    var adminGlobs: [String] = []
    /// 以使用者身分執行的清理指令
    var userCommands: [ToolCommand] = []
    var special: Special? = nil

    var isEnabled = true
    var result: ScanResult? = nil
    var status: Status = .pending

    var needsAdmin: Bool { !adminGlobs.isEmpty || special == .timeMachine }
}

extension CleanupCategory {
    static var all: [CleanupCategory] {
        let h = NSHomeDirectory()
        return [
            CleanupCategory(
                id: "userCaches",
                title: "使用者快取",
                subtitle: "~/Library/Caches：App 與系統服務的快取，會在需要時自動重建",
                icon: "archivebox",
                userGlobs: ["\(h)/Library/Caches/*"]
            ),
            CleanupCategory(
                id: "logs",
                title: "系統與應用程式日誌",
                subtitle: "使用者日誌、當機報告、/var/log 的已封存日誌",
                icon: "doc.text.magnifyingglass",
                userGlobs: [
                    "\(h)/Library/Logs/*",
                    "\(h)/Library/Application Support/CrashReporter/*",
                ],
                adminGlobs: [
                    "/Library/Logs/DiagnosticReports/*",
                    "/private/var/log/*.gz",
                    "/private/var/log/*.bz2",
                    "/private/var/log/asl/*.asl",
                ]
            ),
            CleanupCategory(
                id: "xcode",
                title: "Xcode 暫存",
                subtitle: "DerivedData、Archives、DeviceSupport、模擬器快取與失效模擬器",
                icon: "hammer",
                isDestructive: true,
                userGlobs: [
                    "\(h)/Library/Developer/Xcode/DerivedData/*",
                    "\(h)/Library/Developer/Xcode/Archives/*",
                    "\(h)/Library/Developer/Xcode/iOS DeviceSupport/*",
                    "\(h)/Library/Developer/Xcode/watchOS DeviceSupport/*",
                    "\(h)/Library/Developer/Xcode/tvOS DeviceSupport/*",
                    "\(h)/Library/Developer/CoreSimulator/Caches/*",
                ],
                userCommands: [
                    ToolCommand(
                        label: "xcrun simctl delete unavailable",
                        // 先確認已安裝開發工具，避免觸發「安裝 Command Line Tools」視窗
                        script: "xcode-select -p >/dev/null 2>&1 && xcrun simctl delete unavailable"
                    ),
                ]
            ),
            CleanupCategory(
                id: "timeMachine",
                title: "Time Machine 本機快照",
                subtitle: "儲存在內建磁碟上的本機快照（不影響外接備份碟）",
                icon: "clock.arrow.circlepath",
                special: .timeMachine
            ),
            CleanupCategory(
                id: "iosBackups",
                title: "iOS 裝置備份與軟體更新檔",
                subtitle: "iPhone/iPad 本機備份、iOS 韌體檔、/Library/Updates",
                icon: "iphone",
                isDestructive: true,
                userGlobs: [
                    "\(h)/Library/Application Support/MobileSync/Backup/*",
                    "\(h)/Library/iTunes/iPhone Software Updates/*",
                    "\(h)/Library/iTunes/iPad Software Updates/*",
                    "\(h)/Library/iTunes/iPod Software Updates/*",
                ],
                adminGlobs: ["/Library/Updates/*"]
            ),
            CleanupCategory(
                id: "trash",
                title: "垃圾桶",
                subtitle: "清空 ~/.Trash",
                icon: "trash",
                isDestructive: true,
                userGlobs: ["\(h)/.Trash/*", "\(h)/.Trash/.[!.]*"]
            ),
            CleanupCategory(
                id: "devCaches",
                title: "開發工具快取",
                subtitle: "Homebrew、npm、pnpm、Yarn、Gradle、Go build cache",
                icon: "shippingbox",
                userGlobs: [
                    "\(h)/.npm/_cacache",
                    "\(h)/Library/pnpm/store",
                    "\(h)/.yarn/berry/cache",
                    "\(h)/.gradle/caches",
                    "\(h)/.cache/pip",
                ],
                userCommands: [
                    ToolCommand(label: "brew cleanup -s --prune=all",
                                script: "command -v brew >/dev/null 2>&1 && brew cleanup -s --prune=all"),
                    ToolCommand(label: "go clean -cache",
                                script: "command -v go >/dev/null 2>&1 && go clean -cache"),
                ]
            ),
            CleanupCategory(
                id: "docker",
                title: "Docker 映像與資料",
                subtitle: "未使用的映像、已停止的容器、網路與 Build Cache（保留 Volumes）",
                icon: "cube.box",
                userCommands: [
                    ToolCommand(label: "docker system prune -a -f",
                                script: "command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 && docker system prune -a -f"),
                ],
                special: .docker
            ),
            CleanupCategory(
                id: "otherSystem",
                title: "其他系統資料",
                subtitle: "沙盒 App 快取、郵件附件下載、/Library/Caches 系統快取",
                icon: "internaldrive",
                userGlobs: [
                    "\(h)/Library/Containers/*/Data/Library/Caches/*",
                    "\(h)/Library/Containers/com.apple.mail/Data/Library/Mail Downloads/*",
                ],
                adminGlobs: ["/Library/Caches/*"]
            ),
        ]
    }
}
