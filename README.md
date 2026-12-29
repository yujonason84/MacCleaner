# Mac 系統資料清理（MacCleaner）

用 SwiftUI 寫的原生 macOS App，可以一鍵清除「系統資料（System Data）」裡能安全刪除的部分。

## 需求
- macOS 13 Ventura 以上（Apple Silicon / Intel 都可以）
- Xcode 15 以上，或 Command Line Tools（`xcode-select --install`）

## 編譯與執行
```bash
cd MacCleaner
chmod +x build_app.sh
./build_app.sh
open build/MacCleaner.app
```
開發時也可以直接 `swift run`，或用 Xcode 打開 `Package.swift`。

## 第一次使用：授予「完全磁碟取用權限」
垃圾桶、iOS 備份、沙盒 App 快取都受 macOS 隱私保護。
請到 **系統設定 → 隱私權與安全性 → 完全磁碟取用權限**，加入 `MacCleaner.app`，然後重新開啟 App。

> 用 ad-hoc 簽章重新編譯後，可能要把權限移除再重新加入一次。

## 清理項目
| 項目 | 內容 | 管理者密碼 |
|---|---|---|
| 使用者快取 | `~/Library/Caches/*` | – |
| 日誌 | `~/Library/Logs`、CrashReporter、`/Library/Logs/DiagnosticReports`、`/var/log` 的已封存日誌 | ✅ |
| Xcode 暫存 ⚠️ | DerivedData、Archives、DeviceSupport、模擬器快取、`simctl delete unavailable` | – |
| Time Machine 本機快照 | `tmutil deletelocalsnapshots` | ✅ |
| iOS 備份與更新檔 ⚠️ | MobileSync 備份、iOS 韌體檔、`/Library/Updates` | ✅ |
| 垃圾桶 ⚠️ | `~/.Trash` | – |
| 開發工具快取 | `brew cleanup`、npm/pnpm/Yarn/Gradle/pip 快取、`go clean -cache` | – |
| Docker | `docker system prune -a -f`（**保留 Volumes**） | – |
| 其他系統資料 | 沙盒 App 快取、郵件附件下載、`/Library/Caches` | ✅ |

⚠️ = 刪除後無法自動重建（例如 iOS 備份、Xcode Archives 裡的 dSYM），預設都會勾選，不要的話可以取消勾選。

## 運作流程
1. 開啟時自動掃描，列出每個項目的大小。
2. 按「一鍵清理」：預設會確認一次（可以勾選「清理前不再確認」，之後直接全自動執行）。
3. 先處理使用者權限的項目，再把所有系統層級的工作合併成一個腳本，**只要輸入一次密碼**。
4. 清理完重新掃描，顯示每個項目實際釋放了多少空間。

## 安全機制
- 只會刪除白名單根目錄（`~/`、`/Library/`、`/var/log/`）底下、而且有一定深度的路徑；`~/Documents`、`/System` 這類重要目錄一律拒絕。
- 不跟隨符號連結。
- 受 SIP 保護或使用中的檔案會直接略過，不會強制刪除。

## 限制
「系統資料」裡還有一些東西，這個 App 刻意不碰：
- 虛擬記憶體 swap / `sleepimage`：系統自己管理，重新開機後會縮小。
- `/private/var/folders` 執行中的暫存檔：刪了可能讓正在執行的 App 當掉，重新開機會自動清掉。
- SIP 保護的系統檔：無法刪除，也不應該刪。
- APFS「可清除」空間：macOS 會在需要時自動釋放。

清理完建議**重新開機一次**，Finder 顯示的容量才會完全更新。
