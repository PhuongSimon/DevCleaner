import PackageInventory
import SwiftUI

struct DeveloperCacheView: View {
    @State private var scan: UUID?
    @State private var results: [DeveloperCacheResult] = []
    @State private var stopped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Cache nhà phát triển").font(.largeTitle.bold())
            if scan == nil && results.isEmpty && !stopped {
                ScanWelcome(symbol: "externaldrive.fill", title: "Kiểm tra cache",
                            detail: "Xem dung lượng của các thư mục cache được hỗ trợ.",
                            actionTitle: "Bắt đầu quét", action: start)
            } else {
                HStack {
                    if scan != nil {
                        ProgressView(value: Double(results.count), total: Double(DeveloperCacheScanner.sourceCount)) {
                            Text("Đã kiểm tra \(results.count) / \(DeveloperCacheScanner.sourceCount) vị trí")
                        }
                        Button("Hủy quét") {
                            scan = nil
                            stopped = true
                        }
                    } else {
                        Text(stopped ? "Đã hủy quét. Hiển thị các vị trí đã kiểm tra." :
                                "Đã kiểm tra \(results.count) vị trí.")
                        Spacer()
                        Button("Quét lại", action: start).buttonStyle(.borderedProminent)
                    }
                }
                List(results) { result in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(result.name).font(.headline)
                            Spacer()
                            Text(status(result.status)).monospacedDigit()
                        }
                        Text(result.location.path).foregroundStyle(.secondary).textSelection(.enabled)
                        Text(result.reviewOnly ? "Cần xem xét · Nhật ký hoặc tệp phụ thuộc có thể còn cần dùng." :
                                "Vị trí cache đã biết · Chưa xác minh khả năng phục hồi.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                }
                Text("Dung lượng ước tính từ số block đã cấp phát. APFS clone, snapshot và liên kết có thể ảnh hưởng dung lượng thu hồi thực tế.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .task(id: scan) { [scan] in
            guard let scan else { return }
            await run(scan)
        }
    }

    private func start() {
        stopped = false
        results = []
        scan = UUID()
    }

    @MainActor
    private func run(_ id: UUID) async {
        do {
            try await DeveloperCacheScanner.scan { result in await append(result, to: id) }
        } catch {
            if scan == id { stopped = true }
        }
        if scan == id { scan = nil }
    }

    @MainActor
    private func append(_ result: DeveloperCacheResult, to id: UUID) {
        if scan == id, !Task.isCancelled { results.append(result) }
    }

    private func status(_ status: DeveloperCacheResult.Status) -> String {
        switch status {
        case .measured(let bytes): return bytes.formatted(.byteCount(style: .file))
        case .missing: return "Không tìm thấy"
        case .permission: return "Thiếu quyền"
        case .incomplete: return "Chưa đo được đầy đủ"
        }
    }
}
