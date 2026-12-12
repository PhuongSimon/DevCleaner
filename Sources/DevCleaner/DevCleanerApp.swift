import AppKit
import OldProjects
import SwiftUI

@main
struct DevCleanerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("DevCleaner") {
            CleanerTabs()
        }
    }
}

private struct CleanerTabs: View {
    private enum Tab { case projects, packages, overview }
    @State private var tab = Tab.projects

    var body: some View {
        TabView(selection: $tab) {
            OldProjectsView().tabItem { Text("Old Projects") }.tag(Tab.projects)
            PackageInventoryView().tabItem { Text("Package Inventory") }.tag(Tab.packages)
            SystemOverviewView(selected: tab == .overview)
                .tabItem { Text("System Overview") }.tag(Tab.overview)
        }
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

private struct OldProjectsView: View {
    @State private var roots: [URL] = []
    @State private var scanID: UUID?
    @State private var result: OldProjectsScan?
    @State private var status: String?
    @State private var review: ReviewPreview?
    @State private var outcomes: [ReviewResult] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Old Projects").font(.largeTitle)
            HStack {
                Button("Chọn thư mục…", action: selectRoots)
                    .disabled(scanID != nil)
                Button("Quét", action: startScan)
                    .disabled(roots.isEmpty || scanID != nil)
                if let result, !result.review.items.isEmpty {
                    Button("Review & Clean…") { review = result.review }
                }
                if scanID != nil {
                    Button("Hủy quét") {
                        scanID = nil
                        status = "Đã hủy quét."
                    }
                    ProgressView().controlSize(.small)
                    Text("Đang quét…").foregroundStyle(.secondary)
                }
            }
            if roots.isEmpty {
                Text("Chọn một hoặc nhiều thư mục chứa dự án.").foregroundStyle(.secondary)
            } else {
                DisclosureGroup("Thư mục đã chọn (\(roots.count))") {
                    ForEach(roots, id: \.self) { root in
                        Text(root.path).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let status {
                Text(status).foregroundStyle(.secondary)
            }
            if let result {
                if result.isPartial {
                    Text("Quét một phần. Một số mục nằm ngoài giới hạn quét hoặc không thể đọc.")
                        .foregroundStyle(.secondary)
                }
                if !result.unavailableRoots.isEmpty {
                    DisclosureGroup("Thư mục không thể quét (\(result.unavailableRoots.count))") {
                        ForEach(result.unavailableRoots, id: \.self) { root in
                            Text(root.path).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if result.projects.isEmpty {
                    Text("Không tìm thấy dự án.").foregroundStyle(.secondary)
                } else {
                    Text("Các mục sinh ra được gợi ý để xem xét. Dung lượng ước tính từ kích thước tệp.")
                        .foregroundStyle(.secondary)
                    List(result.projects) { project in
                        Section {
                            if project.artifacts.isEmpty {
                                Text("Không có mục sinh ra đủ dấu hiệu nhận diện.")
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(project.artifacts) { artifact in
                                artifactRow(artifact)
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(project.url.path).textSelection(.enabled)
                                Text(project.manifests.joined(separator: ", "))
                                Text("Ngày sửa đổi thư mục dự án • \(project.modificationDate.formatted())")
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(minWidth: 570, minHeight: 390, alignment: .topLeading)
        .sheet(item: $review) { preview in
            ReviewView(preview: preview, outcomes: $outcomes)
        }
        .task(id: scanID) { [scanID, roots] in
            if let scanID {
                await scan(id: scanID, roots: roots)
            }
        }
    }

    private func artifactRow(_ artifact: ProjectArtifact) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(artifact.url.lastPathComponent).font(.headline)
            Text(artifact.evidence).foregroundStyle(.secondary)
            Text("Dung lượng ước tính • \(artifact.size.formatted(.byteCount(style: .file)))")
            Text("Ngày sửa đổi • \(artifact.modificationDate.formatted())")
        }
        .textSelection(.enabled)
        .padding(.vertical, 4)
    }

    private func selectRoots() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục dự án"
        panel.prompt = "Chọn"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.resolvesAliases = false
        guard panel.runModal() == .OK else { return }
        roots = panel.urls
        result = nil
        outcomes = []
        status = nil
    }

    private func startScan() {
        result = nil
        outcomes = []
        status = nil
        scanID = UUID()
    }

    @MainActor
    private func scan(id: UUID, roots: [URL]) async {
        let worker = Task.detached(priority: .utility) {
            try OldProjectsScanner.scan(roots: roots)
        }
        do {
            let scanned = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard scanID == id, !Task.isCancelled else { return }
            result = scanned
            scanID = nil
        } catch {
            guard scanID == id, !Task.isCancelled else { return }
            status = "Không thể hoàn tất quét."
            scanID = nil
        }
    }
}
