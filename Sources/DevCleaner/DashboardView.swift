import SwiftUI
import SystemOverview

struct DashboardView: View {
    let selected: Bool
    let openProjects: () -> Void
    let openPackages: () -> Void
    let openSystem: () -> Void
    @State private var metrics: SystemMetrics?
    @State private var refresh = UUID()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Tổng quan").font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                storage
                HStack(alignment: .top, spacing: 14) {
                    action("Dự án", icon: "folder.fill",
                           detail: "Chọn thư mục để tìm đầu ra build và xem dung lượng ước tính.",
                           button: "Mở Dự án", primary: true, action: openProjects)
                    action("Gói phần mềm", icon: "shippingbox.fill",
                           detail: "Kiểm kê gói, runtime và SDK trên máy.",
                           button: "Mở Gói phần mềm", primary: false, action: openPackages)
                }
            }
            .frame(maxWidth: 880)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .task(id: selected ? refresh : nil) {
            guard selected else { return }
            metrics = nil
            let sample = await SystemMetrics.sample()
            guard !Task.isCancelled else { return }
            metrics = sample
        }
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Ổ đĩa chứa thư mục người dùng", systemImage: "internaldrive")
                    .font(.headline)
                Spacer()
                Button { refresh = UUID() } label: {
                    Image(systemName: "arrow.clockwise")
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Làm mới dung lượng ổ đĩa")
            }
            if let free = metrics?.diskFree, let total = metrics?.diskTotal {
                Text(bytes(free) + " trống")
                    .font(.system(size: 35, weight: .semibold, design: .rounded))
                ProgressView(value: Double(total - free), total: Double(total))
                    .tint(.white)
                    .accessibilityLabel("Dung lượng đã dùng")
                    .accessibilityValue(bytes(total - free) + " trên " + bytes(total))
                Text("Đã dùng \(bytes(total - free)) trên \(bytes(total))")
                    .foregroundStyle(.white.opacity(0.85))
            } else {
                Text(metrics == nil ? "Đang đọc dung lượng…" : "Chưa đọc được dung lượng ổ đĩa")
                    .font(.title3)
            }
            Button(action: openSystem) {
                Label("Xem thông tin hệ thống", systemImage: "arrow.right")
                    .font(.callout.weight(.medium))
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.17, blue: 0.41),
                                              Color(red: 0.19, green: 0.29, blue: 0.55)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    private func action(_ title: String, icon: String, detail: String, button: String,
                        primary: Bool, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(title).font(.title3.bold())
            Text(detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            if primary {
                Button(button, action: action).buttonStyle(.borderedProminent)
            } else {
                Button(button, action: action).buttonStyle(.bordered)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file))
    }
}
