import AppKit
import OldProjects
import SwiftUI

@main
struct DevCleanerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage("appearance") private var appearance = AppAppearance.system

    var body: some Scene {
        WindowGroup("DevCleaner") {
            CleanerWorkspace()
                .preferredColorScheme(appearance.colorScheme)
        }
        Settings {
            CleanerSettingsView(appearance: $appearance)
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}

private struct CleanerWorkspace: View {
    private enum Page { case dashboard, cache, projects, packages, overview }
    @State private var page: Page? = .dashboard

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading) {
                Label("DevCleaner", systemImage: "sparkles")
                    .font(.title2.bold())
                    .padding(16)
                List(selection: $page) {
                    Label("Tổng quan", systemImage: "square.grid.2x2").tag(Page.dashboard)
                    Section("Kiểm tra") {
                        Label("Cache nhà phát triển", systemImage: "externaldrive").tag(Page.cache)
                        Label("Dự án", systemImage: "folder").tag(Page.projects)
                        Label("Gói phần mềm", systemImage: "shippingbox").tag(Page.packages)
                        Label("Hệ thống", systemImage: "cpu").tag(Page.overview)
                    }
                }
                .listStyle(.sidebar)
                Label("Chỉ đọc · Dọn thử", systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(16)
            }
            .navigationSplitViewColumnWidth(min: 186, ideal: 204, max: 252)
        } detail: {
            // Keep scans and their results alive when navigating between pages.
            ZStack {
                DashboardView(selected: page == .dashboard || page == nil,
                              openProjects: { page = .projects },
                              openPackages: { page = .packages },
                              openSystem: { page = .overview })
                    .workspacePage(page == .dashboard || page == nil)
                OldProjectsView().workspacePage(page == .projects)
                DeveloperCacheView().workspacePage(page == .cache)
                PackageInventoryView().workspacePage(page == .packages)
                SystemOverviewView(selected: page == .overview).workspacePage(page == .overview)
            }
            .frame(minWidth: 640, idealWidth: 780, minHeight: 510, idealHeight: 600)
            .background(LinearGradient(colors: [.indigo.opacity(0.09), .cyan.opacity(0.04), .clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .tint(.indigo)
    }
}

private extension View {
    func workspacePage(_ visible: Bool) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(visible ? 1 : 0)
            .disabled(!visible)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
    }
}

struct ScanWelcome: View {
    let symbol: String
    let title: String
    let detail: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ViewThatFits(in: .vertical) {
                ZStack {
                    Circle().fill(.cyan.opacity(0.10))
                    Circle().stroke(.indigo.opacity(0.22), lineWidth: 1).padding(9)
                    Circle().fill(LinearGradient(colors: [.cyan, .blue, .indigo],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .padding(20)
                        .shadow(color: .indigo.opacity(0.28), radius: 14, y: 8)
                    Image(systemName: symbol).font(.system(size: 44, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(width: 154, height: 154)
                .accessibilityHidden(true)
                EmptyView()
            }
            Text(title).font(.title.bold())
            Text(detail).foregroundStyle(.secondary).frame(maxWidth: 380)
            Button(actionTitle, action: action)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

private struct OldProjectsView: View {
    private struct ScanRequest: Equatable {
        let id = UUID()
        let startedAt = ContinuousClock.now
    }

    @State private var roots: [URL] = []
    @State private var request: ScanRequest?
    @State private var result: OldProjectsScan?
    @State private var elapsedSeconds: Double?
    @State private var status: String?
    @State private var review: ReviewPreview?
    @State private var outcomes: [ReviewResult] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Dự án").font(.largeTitle.bold())
            if roots.isEmpty {
                ScanWelcome(symbol: "folder.fill", title: "Kiểm tra thư mục dự án",
                            detail: "Tìm các tệp do công cụ build tạo ra và xem dung lượng ước tính. Bạn chọn phạm vi quét.",
                            actionTitle: "Chọn thư mục…", action: selectRoots)
            } else {
                HStack {
                    Button("Chọn thư mục…", action: selectRoots)
                        .disabled(request != nil)
                    Button("Quét", action: startScan)
                        .buttonStyle(.borderedProminent)
                        .disabled(roots.isEmpty || request != nil)
                    if let result, !result.review.items.isEmpty {
                        Button("Xem trước và dọn thử…") { review = result.review }
                    }
                    if request != nil {
                        Button("Hủy quét") {
                            request = nil
                            status = "Đã hủy quét."
                        }
                        ProgressView().controlSize(.small)
                        Text("Đang quét…").foregroundStyle(.secondary)
                    }
                }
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
                scanSummary(result)
                if !result.unavailableRoots.isEmpty {
                    DisclosureGroup("Thư mục không thể quét (\(result.unavailableRoots.count))") {
                        ForEach(result.unavailableRoots, id: \.self) { root in
                            Text(root.path).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if result.projects.isEmpty {
                    Text(result.isPartial ? "Các vị trí đã đọc chưa có kết quả." : "Không tìm thấy dự án.")
                        .foregroundStyle(.secondary)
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
        .task(id: request) { [request, roots] in
            if let request {
                await scan(request, roots: roots)
            }
        }
    }

    private func scanSummary(_ scan: OldProjectsScan) -> some View {
        let allUnavailable = scan.unavailableRoots.count == roots.count
        let title = allUnavailable ? "Không thể quét các thư mục đã chọn" :
            (scan.isPartial ? "Quét một phần" : "Quét hoàn tất")
        return VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: scan.isPartial ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.headline)
                .foregroundStyle(scan.isPartial ? Color.orange : Color.green)
            if let elapsedSeconds {
                let seconds = elapsedSeconds.formatted(.number.precision(.fractionLength(2)))
                Text("\(scan.projects.count) dự án · \(seconds) giây").monospacedDigit()
            }
            if scan.isPartial && !allUnavailable {
                Text("Một số mục nằm ngoài giới hạn quét hoặc không thể đọc.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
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
        elapsedSeconds = nil
        outcomes = []
        status = nil
    }

    private func startScan() {
        result = nil
        elapsedSeconds = nil
        outcomes = []
        status = nil
        request = ScanRequest()
    }

    @MainActor
    private func scan(_ active: ScanRequest, roots: [URL]) async {
        let worker = Task.detached(priority: .utility) {
            try OldProjectsScanner.scan(roots: roots)
        }
        do {
            let scanned = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard request == active, !Task.isCancelled else { return }
            let duration = active.startedAt.duration(to: .now).components
            elapsedSeconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
            result = scanned
            request = nil
        } catch {
            guard request == active, !Task.isCancelled else { return }
            status = "Không thể hoàn tất quét."
            request = nil
        }
    }
}
