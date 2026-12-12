import AppKit
import SwiftUI
import SystemOverview

struct SystemOverviewView: View {
    let selected: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.controlActiveState) private var windowState
    @State private var metrics: SystemMetrics?
    @State private var pressure: String?
    @State private var showApps = false
    @State private var applications: [Application] = []
    @State private var limit = 40

    private struct Application: Identifiable {
        let id: pid_t
        let name: String
    }

    private var active: Bool { selected && phase == .active && windowState == .key }

    private var architecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "N/A"
        #endif
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("System Overview").font(.largeTitle)
                    Spacer()
                    Text(active ? "Cập nhật mỗi 3 giây" : "Tạm dừng").foregroundStyle(.secondary)
                }
                Text("\(ProcessInfo.processInfo.operatingSystemVersionString) · Kiến trúc ứng dụng \(architecture)")
                GroupBox("Ổ đĩa chứa thư mục người dùng") {
                    VStack(alignment: .leading, spacing: 6) {
                        value("Dung lượng trống", bytes(metrics?.diskFree))
                        value("Tổng dung lượng", bytes(metrics?.diskTotal))
                        note("Tệp trong Trash vẫn chiếm dung lượng. Số đo này chỉ tính phần trống mà hệ thống báo cáo.")
                    }
                }
                GroupBox("Bộ nhớ") {
                    VStack(alignment: .leading, spacing: 6) {
                        value("RAM đang dùng (ước tính)", bytes(metrics?.memoryUsed, style: .memory))
                        value("RAM vật lý", bytes(metrics?.memoryTotal, style: .memory))
                        value("Swap đang dùng", bytes(metrics?.swapUsed, style: .memory))
                        value("Áp lực bộ nhớ • sự kiện gần nhất", pressure ?? "N/A")
                        note("Ước tính RAM từ các trang nội bộ trừ trang có thể thu hồi, cộng bộ nhớ cố định và bộ nhớ nén. Áp lực bộ nhớ hiện N/A đến khi macOS gửi sự kiện.")
                        note("macOS dùng RAM đệm để mở lại tệp nhanh hơn và có thể thu hồi khi cần. RAM đệm không phải rác. Khả năng mở rộng swap phụ thuộc vào dung lượng trống trên SSD khởi động.")
                    }
                }
                GroupBox("Tải CPU") {
                    VStack(alignment: .leading, spacing: 6) {
                        value("Trung bình 1 / 5 / 15 phút", metrics?.load?.map {
                            $0.formatted(.number.precision(.fractionLength(2)))
                        }.joined(separator: " / ") ?? "N/A")
                        note("getloadavg đo số tác vụ trung bình đang chạy hoặc chờ CPU trên toàn máy. Máy có \(ProcessInfo.processInfo.activeProcessorCount) CPU logic đang hoạt động.")
                    }
                }
                value("Mục đăng nhập toàn hệ thống", "N/A")
                DisclosureGroup("Ứng dụng đang chạy theo NSWorkspace", isExpanded: $showApps) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if applications.isEmpty { Text("N/A") }
                        ForEach(applications.prefix(limit)) { app in
                            value(app.name, "PID \(app.id)")
                        }
                        if applications.count > limit {
                            Button("Xem thêm") {
                                limit += 40
                                applications = runningApps()
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(minWidth: 570, minHeight: 390)
        .task(id: active) {
            guard active else { return }
            await monitor()
        }
        .onChange(of: showApps) { expanded in
            limit = 40
            applications = expanded && active ? runningApps() : []
        }
    }

    private func value(_ label: String, _ text: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(text).monospacedDigit().textSelection(.enabled)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func bytes(_ count: Int64?, style: ByteCountFormatter.CountStyle = .file) -> String {
        guard let count else { return "N/A" }
        return ByteCountFormatter.string(fromByteCount: count, countStyle: style)
    }

    @MainActor
    private func runningApps() -> [Application] {
        Array(NSWorkspace.shared.runningApplications.lazy
            .filter { !$0.isTerminated && $0.processIdentifier > 0 }
            .prefix(limit + 1)
            .map { Application(id: $0.processIdentifier, name: $0.localizedName ?? "N/A") })
    }

    @MainActor
    private func monitor() async {
        pressure = nil
        let events = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        events.setEventHandler {
            guard !events.isCancelled else { return }
            switch events.data {
            case .normal: pressure = "Bình thường"
            case .warning: pressure = "Cảnh báo"
            case .critical: pressure = "Cao"
            default: pressure = nil
            }
        }
        events.activate()
        defer {
            events.setEventHandler(handler: nil)
            events.cancel()
        }
        while !Task.isCancelled {
            let sample = await SystemMetrics.sample()
            guard !Task.isCancelled else { return }
            metrics = sample
            if showApps { applications = runningApps() }
            do {
                try await Task.sleep(nanoseconds: 3_000_000_000)
            } catch { return }
        }
    }
}
