import AppKit
import PackageInventory
import SwiftUI

struct PackageInventoryView: View {
    @State private var venvRoots: [URL] = []
    @State private var scanID: UUID?
    @State private var reports: [InventoryReport] = []
    @State private var status: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Gói phần mềm").font(.largeTitle.bold())
            HStack {
                if !reports.isEmpty || scanID != nil || status != nil {
                    Button("Quét lại", action: startScan)
                        .buttonStyle(.borderedProminent)
                        .disabled(scanID != nil)
                }
                Button("Chọn thư mục venv…", action: selectVenvRoots)
                    .disabled(scanID != nil)
                if scanID != nil {
                    Button("Hủy quét") {
                        scanID = nil
                        status = "Đã hủy quét."
                    }
                    ProgressView().controlSize(.small)
                    Text("Đang quét…").foregroundStyle(.secondary)
                }
            }
            if venvRoots.isEmpty {
                Text("Có thể chọn thư mục venv hoặc thư mục dự án chứa .venv hay venv.")
                    .foregroundStyle(.secondary)
            } else {
                DisclosureGroup("Thư mục đã chọn (\(venvRoots.count))") {
                    ScrollView {
                        VStack(alignment: .leading) {
                            ForEach(venvRoots, id: \.self) { Text($0.path) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 90)
                }
            }
            DisclosureGroup("Lưu ý trước khi chọn dọn") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Rà soát package và runtime theo dự án phụ thuộc. Kiểm tra dữ liệu và bản sao của Docker volume trước khi thay đổi.")
                    Text("Dự án đã deploy vẫn có thể cần rebuild. Registry có thể mất package hoặc phiên bản cần để cài lại node_modules. Thiếu lockfile có thể khiến .venv khó tái tạo.")
                    Text("Chỉ cân nhắc dọn artifact khi đã có source, lockfile và các bản sao cần thiết.")
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let status { Text(status).foregroundStyle(.secondary) }
            if reports.isEmpty && scanID == nil && status == nil {
                ScanWelcome(symbol: "shippingbox.fill", title: "Kiểm kê môi trường phát triển",
                            detail: "Xem các gói, runtime và SDK được phát hiện trên máy. Thao tác này không gỡ cài đặt.",
                            actionTitle: "Bắt đầu quét", action: startScan)
            }
            if !reports.isEmpty {
                List(reports) { report in
                    Section {
                        if report.items.isEmpty {
                            Text(report.issues.isEmpty ? "Không phát hiện ở các vị trí được kiểm tra." : "Kết quả nguồn • UNKNOWN")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(report.issues, id: \.self) { issue in
                            Text(issueText(issue)).foregroundStyle(.secondary)
                        }
                        ForEach(report.items) { inventoryRow($0) }
                    } header: {
                        Text(report.source.rawValue)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(minWidth: 570, minHeight: 390, alignment: .topLeading)
        .task(id: scanID) { [scanID, venvRoots] in
            if let scanID { await scan(id: scanID, roots: venvRoots) }
        }
    }

    private func startScan() {
        reports = []
        status = nil
        scanID = UUID()
    }

    private func selectVenvRoots() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục venv hoặc dự án"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = false
        guard panel.runModal() == .OK else { return }
        venvRoots = panel.urls
        reports = []
        status = nil
    }

    private func inventoryRow(_ item: InventoryItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.name).font(.headline)
            Text("Phiên bản • \(item.version ?? "UNKNOWN")")
            Text("Nguồn • \(item.origin)").foregroundStyle(.secondary)
            Text("Dung lượng ước tính • \(item.size.map { $0.formatted(.byteCount(style: .file)) } ?? "UNKNOWN")")
            Text("Phụ thuộc • \(dependencyText(item.dependency))")
        }
        .textSelection(.enabled)
        .padding(.vertical, 4)
    }

    private func dependencyText(_ status: InventoryItem.Dependency?) -> String {
        switch status {
        case .requested: return "Được yêu cầu cài trực tiếp"
        case .installedAsDependency: return "Được cài làm dependency"
        case .declared(let count): return "Khai báo \(count) dependency"
        case .linked: return "Package liên kết"
        case .volumeReferences(let count): return "\(count) tham chiếu theo Docker"
        case nil: return "UNKNOWN"
        }
    }

    private func issueText(_ issue: InventoryReport.Issue) -> String {
        switch issue {
        case .permission: return "Thiếu quyền đọc một số metadata."
        case .incomplete: return "Kết quả một phần do metadata không hợp lệ, lỗi đọc hoặc giới hạn quét."
        case .dockerUnavailable: return "Thông tin Docker Engine hoặc volume chưa xác định. Nguồn hỗ trợ là Docker Desktop đang chạy qua socket cục bộ."
        }
    }

    @MainActor
    private func scan(id: UUID, roots: [URL]) async {
        let desktopRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.docker.docker" && !$0.isTerminated
        }
        let worker = Task.detached(priority: .utility) {
            try PackageInventoryScanner.scan(venvRoots: roots, dockerDesktopRunning: desktopRunning)
        }
        do {
            let inventory = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard scanID == id, !Task.isCancelled else { return }
            reports = inventory
            scanID = nil
        } catch {
            guard scanID == id, !Task.isCancelled else { return }
            status = "Không thể hoàn tất quét."
            scanID = nil
        }
    }
}
