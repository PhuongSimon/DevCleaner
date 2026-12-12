import OldProjects
import SwiftUI

struct ReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding private var outcomes: [ReviewResult]
    @State private var selection: ReviewSelection
    @State private var worker: Task<[ReviewResult], Never>?
    private let groups: [(project: URL, items: [ReviewItem])]

    init(preview: ReviewPreview, outcomes: Binding<[ReviewResult]>) {
        _outcomes = outcomes
        _selection = State(initialValue: ReviewSelection(preview: preview))
        groups = Dictionary(grouping: preview.items, by: \.project)
            .map { (project: $0.key, items: $0.value) }
            .sorted { $0.project.path < $1.project.path }
    }

    private var editable: Bool { worker == nil && outcomes.isEmpty && !selection.preview.isPartial }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review & Clean").font(.title)
            Text("Chạy thử kiểm tra lại đường dẫn, quyền và nội dung từng mục. Clean đang khóa trong khi chờ kiểm thử CI và xác minh an toàn khi chuyển vào Trash.")
            Text("Dự án đã deploy vẫn có thể cần build lại. Hãy kiểm tra source, lockfile và bản sao trước khi dọn.")
                .foregroundStyle(.secondary)
            if selection.preview.isPartial {
                Text("Lượt quét chưa đầy đủ. Hãy quét lại trước khi xác nhận.").foregroundStyle(.orange)
            }
            List {
                ForEach(groups, id: \.project) { group in
                    Section {
                        ForEach(group.items) { item in
                            row(item)
                        }
                        if editable {
                            confirmation(group.project, items: group.items)
                        }
                    } header: {
                        Text(group.project.path).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !outcomes.isEmpty {
                summary
            }
            Text("Chuyển vào Trash chưa giải phóng dung lượng. Dung lượng chỉ được thu hồi sau khi bạn dọn Trash.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                if let worker {
                    ProgressView().controlSize(.small)
                    Button("Dừng") { worker.cancel() }
                } else if outcomes.isEmpty {
                    Text("Đã chọn \(selection.selected.count) mục")
                }
                Spacer()
                Button("Đóng") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(worker != nil)
                Button("Chạy thử") { start(dryRun: true) }
                    .disabled(!editable || !selection.ready)
                Button("Clean") { start(dryRun: false) }
                    .disabled(!CleanupExecutor.canClean || !editable || !selection.ready)
            }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 720, minHeight: 500, idealHeight: 610)
        .interactiveDismissDisabled(worker != nil)
        .onDisappear { worker?.cancel() }
    }

    private func row(_ item: ReviewItem) -> some View {
        HStack(alignment: .top) {
            if outcomes.isEmpty {
                Toggle("Chọn \(item.url.lastPathComponent)", isOn: Binding(
                    get: { selection.selected.contains(item.id) },
                    set: { selection.select(item.id, enabled: $0) }
                ))
                .labelsHidden()
                .disabled(!editable || item.block != nil)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.url.path).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text("Nguồn • \(item.evidence)")
                Text("Ước tính • \(item.size.formatted(.byteCount(style: .file))) (\(item.size) byte)")
                if let reason = item.block {
                    Text("Bị chặn • \(reason.message)").foregroundStyle(.secondary)
                } else {
                    Text(item.isCache
                         ? "Cache có thể tạo lại • Cấu trúc ModuleCache khớp SwiftPM. Lần build sau có thể chậm hơn."
                         : "Cần xem xét • Chỉ tìm thấy đầu ra .class đúng cấu trúc. Có thể cần biên dịch lại.")
                    Text("Thao tác dự kiến • Chuyển thư mục vào Trash").foregroundStyle(.secondary)
                }
                if let result = outcomes.first(where: { $0.id == item.id }) {
                    switch result.outcome {
                    case .checked: Text("Chạy thử đạt • Dữ liệu giữ nguyên.").foregroundStyle(.green)
                    case .moved: Text("Đã chuyển vào Trash.")
                    case .blocked(let reason): Text(reason.message).foregroundStyle(.orange)
                    }
                }
            }
            .textSelection(.enabled)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func confirmation(_ project: URL, items: [ReviewItem]) -> some View {
        let count = items.filter { selection.selected.contains($0.id) }.count
        if count > 0 {
            Toggle("Tôi xác nhận \(count) mục đã chọn trong nhóm này để chạy thử.", isOn: Binding(
                get: { selection.confirmed.contains(project) },
                set: { selection.confirm(project, enabled: $0) }
            ))
        }
    }

    private var summary: some View {
        let checked = outcomes.filter { $0.outcome == .checked }.count
        let moved = outcomes.filter { $0.outcome == .moved }.count
        let other = outcomes.count - checked - moved
        return Text("Chạy thử đạt \(checked) • Đã chuyển \(moved) • Bỏ qua hoặc lỗi \(other). Quét lại để xác nhận lượt mới.")
    }

    @MainActor
    private func start(dryRun: Bool) {
        guard editable, selection.ready, dryRun || CleanupExecutor.canClean else { return }
        let request = selection
        let task = Task.detached(priority: .utility) {
            dryRun ? ReviewDryRun.run(request) : CleanupExecutor.run(request)
        }
        worker = task
        Task {
            outcomes = await task.value
            worker = nil
        }
    }
}

private extension ReviewBlock {
    var message: String {
        switch self {
        case .unselectedRoot: return "Cần chọn trực tiếp thư mục gốc dự án."
        case .unsafePath: return "Đường dẫn được bảo vệ hoặc gốc quá rộng."
        case .unsupported: return "Loại đầu ra này chỉ được xem. Quy tắc dọn chưa hỗ trợ."
        case .protectedContent: return "Cây chứa dữ liệu được bảo vệ hoặc ngoài cấu trúc cho phép."
        case .link: return "Phát hiện liên kết tượng trưng hoặc tệp có nhiều liên kết."
        case .volume: return "Đường dẫn đi qua volume khác."
        case .changed: return "Danh tính hoặc nội dung đã thay đổi. Hãy quét lại."
        case .missing: return "Mục đã mất hoặc đường dẫn đã đổi. Hãy quét lại."
        case .permission: return "Thiếu quyền hoặc chủ sở hữu không khớp."
        case .incomplete: return "Chưa thể kiểm tra đầy đủ cây thư mục."
        case .overlap: return "Đường dẫn trùng hoặc lồng với mục đã chọn."
        case .cancelled: return "Đã hủy trước khi xử lý mục này."
        case .locked: return "Thao tác bị khóa hoặc xác nhận đã hết hiệu lực."
        case .trashFailed: return "Chuyển vào Trash thất bại. Hãy kiểm tra lại mục này."
        }
    }
}
