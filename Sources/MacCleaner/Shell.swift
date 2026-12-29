import Foundation

struct ShellResult {
    let status: Int32
    let output: String
}

enum Shell {
    /// 以目前使用者身分執行指令
    @discardableResult
    static func run(_ launchPath: String, _ args: [String]) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args

        var env = ProcessInfo.processInfo.environment
        let extraPath = [
            "/opt/homebrew/bin", "/usr/local/bin",
            "/Applications/Docker.app/Contents/Resources/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ].joined(separator: ":")
        env["PATH"] = extraPath + ":" + (env["PATH"] ?? "")
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return ShellResult(status: -1, output: error.localizedDescription)
        }
        // 先讀完輸出再等待結束，避免 pipe 塞滿造成死結
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ShellResult(status: process.terminationStatus,
                           output: String(decoding: data, as: UTF8.self))
    }

    /// 透過 login zsh 執行，以取得使用者設定的 PATH（brew、go…）
    @discardableResult
    static func runZsh(_ command: String) -> ShellResult {
        run("/bin/zsh", ["-lc", command])
    }

    /// 以管理者權限執行一段 bash 腳本（系統會跳出一次密碼視窗）
    static func runAsAdmin(script: String) -> ShellResult {
        let fm = FileManager.default
        let url = fm.temporaryDirectory
            .appendingPathComponent("maccleaner-\(UUID().uuidString).sh")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        } catch {
            return ShellResult(status: -1, output: "無法建立暫存腳本：\(error.localizedDescription)")
        }
        defer { try? fm.removeItem(at: url) }

        let escapedPath = url.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = """
        do shell script "/bin/bash " & quoted form of "\(escapedPath)" with prompt "Mac 系統資料清理需要管理者權限，以清除系統快取、日誌與 Time Machine 本機快照。" with administrator privileges
        """
        let result = run("/usr/bin/osascript", ["-e", appleScript])
        return ShellResult(status: result.status,
                           output: result.output.replacingOccurrences(of: "\r", with: "\n"))
    }

    /// 將字串包成安全的 shell 單引號字串
    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
