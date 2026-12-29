import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var engine: CleanerEngine
    @AppStorage("skipConfirm") private var skipConfirm = false
    @State private var showConfirm = false
    @State private var showLog = true

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !engine.hasFullDiskAccess { fullDiskAccessBanner }
            List {
                ForEach($engine.categories) { $category in
                    CategoryRow(category: $category, disabled: engine.isBusy)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            Divider()
            footer
        }
        .frame(minWidth: 780, minHeight: 680)
        .task { await engine.scan() }
        .alert("確認清理", isPresented: $showConfirm) {
            Button("立即清理", role: .destructive) { startClean() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("將刪除約 \(engine.selectedBytes.formattedBytes) 的資料，此動作無法復原。系統層級項目會要求輸入一次管理者密碼。")
        }
    }

    private func startClean() {
        Task { await engine.cleanAll() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 16) {
            Image(systemName: "sparkles")
                .font(.system(size: 36))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 6) {
                Text("Mac 系統資料清理").font(.title2.bold())
                Text("可用空間 \(engine.freeSpace.formattedBytes)，總容量 \(engine.totalSpace.formattedBytes)")
                    .foregroundStyle(.secondary)
                ProgressView(value: engine.usedFraction)
                    .tint(engine.usedFraction > 0.9 ? Color.red : Color.accentColor)
                    .frame(maxWidth: 340)
            }
            Spacer()
            Button {
                Task { await engine.scan() }
            } label: {
                Label("重新掃描", systemImage: "arrow.clockwise")
            }
            .disabled(engine.isBusy)
        }
        .padding(20)
    }

    // MARK: - Full Disk Access

    private var fullDiskAccessBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange)
            Text("尚未授予「完全磁碟取用權限」，垃圾桶、iOS 備份、沙盒 App 快取可能無法掃描或清理。")
                .font(.callout)
            Spacer()
            Button("開啟系統設定") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("重新檢查") { engine.checkFullDiskAccess() }
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已選取可清理：\(engine.selectedBytes.formattedBytes)").font(.headline)
                    Text(engine.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Toggle("清理前不再確認", isOn: $skipConfirm)
                    .toggleStyle(.checkbox)
                Button {
                    if skipConfirm { startClean() } else { showConfirm = true }
                } label: {
                    Label("一鍵清理", systemImage: "trash.fill")
                        .frame(minWidth: 120)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(engine.isBusy || !engine.hasSelection)
            }

            if engine.isBusy {
                ProgressView(value: engine.progress)
            }

            DisclosureGroup("執行紀錄", isExpanded: $showLog) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(engine.log.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(8)
                    }
                    .frame(height: 130)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onChange(of: engine.log.count) { _ in
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Row

struct CategoryRow: View {
    @Binding var category: CleanupCategory
    let disabled: Bool

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $category.isEnabled)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(disabled)
            Image(systemName: category.icon)
                .font(.title2)
                .frame(width: 32)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(category.title).font(.headline)
                    if category.needsAdmin {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help("部分項目需要管理者密碼")
                    }
                    if category.isDestructive {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .help("此類資料刪除後無法自動重建")
                    }
                }
                Text(category.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            statusView.frame(minWidth: 150, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .opacity(category.isEnabled ? 1 : 0.5)
    }

    @ViewBuilder
    private var statusView: some View {
        switch category.status {
        case .pending:
            Text("—").foregroundStyle(.secondary)
        case .scanning, .cleaning:
            ProgressView().controlSize(.small)
        case .ready:
            VStack(alignment: .trailing, spacing: 2) {
                Text(category.result?.bytes.formattedBytes ?? "—")
                    .font(.body.monospacedDigit().bold())
                if let detail = category.result?.detail {
                    Text(detail).font(.caption2).foregroundStyle(.secondary)
                }
            }
        case .done(let freed):
            Label("已釋放 \(freed.formattedBytes)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .lineLimit(1)
        }
    }
}
