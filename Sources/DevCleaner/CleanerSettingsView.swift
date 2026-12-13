import OldProjects
import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: return "Theo hệ thống"
        case .light: return "Sáng"
        case .dark: return "Tối"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct CleanerSettingsView: View {
    @Binding var appearance: AppAppearance

    var body: some View {
        Form {
            Section("Giao diện") {
                Picker("Chế độ hiển thị", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }

            Section("Phạm vi quét") {
                LabeledContent("Dự án", value: "Thư mục bạn chọn")
                LabeledContent("Cache", value: "Các vị trí mặc định được hỗ trợ")
                LabeledContent("Gói phần mềm", value: "Nguồn được hỗ trợ và môi trường ảo bạn chọn")
            }

            Section("Dọn dẹp") {
                LabeledContent("Chuyển vào Trash") {
                    Label(CleanupExecutor.canClean ? "Có thể dùng" : "Đang khóa",
                          systemImage: CleanupExecutor.canClean ? "checkmark.shield" : "lock.shield")
                }
                if !CleanupExecutor.canClean {
                    Text("Bạn có thể xem trước và chạy thử từ màn hình Dự án.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Thông tin ứng dụng") {
                LabeledContent("Phiên bản", value: bundleValue("CFBundleShortVersionString"))
                LabeledContent("Bản dựng", value: bundleValue("CFBundleVersion"))
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
    }

    private func bundleValue(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "Không có thông tin"
    }
}
