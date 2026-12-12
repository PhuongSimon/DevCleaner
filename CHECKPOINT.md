# Checkpoint

- **Thời điểm** — 2026-12-12 20:11 (UTC+07:00)
- **Task** — Old Projects scanner và UI chỉ đọc.
- **Trạng thái** — Hoàn tất mã nguồn Old Projects và kiểm chứng fixture trong workspace.
- **Quyết định** — Nhận diện qua manifest và thêm dấu hiệu đầu ra cho các tên mơ hồ. Mở từng thành phần đường dẫn với `O_NOFOLLOW`. Hiển thị dung lượng tệp ước tính và mtime của thư mục.
- **Kiểm thử** — 6 fixture kiểm tra qua Swift 5.8.1, typecheck macOS 13.0 đạt. Build, XCTest và smoke test `NOT RUN`.

## Package Inventory

- **Thời điểm** — 2026-12-12 20:23 (UTC+07:00)
- **Task** — Package Inventory chỉ đọc.
- **Trạng thái** — Hoàn tất tab Package Inventory và kiểm chứng fixture, gồm lưu ý về rebuild, registry, lockfile và bản sao.
- **Quyết định** — Đọc metadata ở vị trí phổ biến, biến môi trường và venv được chọn. Docker Desktop đang chạy mới truy vấn socket cục bộ bằng curl tuyệt đối. Chỉ cung cấp hướng dẫn rà soát.
- **Kiểm thử** — 5 fixture kiểm tra qua Swift 5.8.1, typecheck macOS 13.0 đạt. Build, XCTest, smoke test và kết nối Docker `NOT RUN`.

## SafetyPolicy, CleanupExecutor và Review

- **Thời điểm** — 2026-12-12 20:39 (UTC+07:00)
- **Task** — P09, kiểm tra an toàn và xác nhận trước khi dọn.
- **Trạng thái** — Hoàn tất P09 ở chế độ dry-run. Review mở từ Old Projects, mặc định bỏ chọn, xác nhận từng dự án. Audit cục bộ chỉ ghi UUID và mã kết quả.
- **Tệp đã sửa** — `Sources/OldProjects/{OldProjectsScanner,SafetyPolicy,ReviewSnapshot,CleanupExecutor}.swift`, `Sources/DevCleaner/{DevCleanerApp,ReviewView}.swift`, `Tests/OldProjectsTests/SafetyPolicyTests.swift`, `CHECKPOINT.md`.
- **Quyết định** — Chỉ xét ModuleCache SwiftPM và cây .class Maven hoặc Gradle ở gốc dự án được chọn trực tiếp dưới home. Clean bị khóa ở UI và executor. Đã rà toàn bộ diff executor, còn race giữa kiểm tra và Trash theo URL.
- **Kiểm thử** — 11 ca policy/executor và 6 ca scanner đạt qua Swift 5.8.1 với assertion tạm trong workspace do CLT thiếu XCTest. Chỉ dùng Trash giả. Kiểm tra kiểu cho macOS 13.0 và `git diff --check` đạt.
- **Việc còn lại** — CI, XCTest qua SwiftPM, build và smoke test UI `NOT RUN`. Cần kiểm chứng danh tính đích trước khi bật Clean.

## System Overview

- **Thời điểm** — 2026-12-12 20:54 (UTC+07:00)
- **Task và trạng thái** — Đã thêm tab System Overview, lấy mẫu tuần tự mỗi 3 giây khi tab và cửa sổ đang hoạt động.
- **Quyết định** — Đọc dung lượng volume chứa home, RAM từ Mach, swap qua sysctl, CPU qua getloadavg. Dữ liệu thiếu hoặc không hợp lệ dùng N/A.
- **Giới hạn** — Áp lực RAM theo sự kiện macOS gần nhất trong phiên active. Danh sách NSWorkspace chỉ mở theo yêu cầu, 40 ứng dụng mỗi đợt. Mục đăng nhập toàn hệ thống N/A.
- **Kiểm thử** — Kiểm tra kiểu metric và UI cho macOS 13.0 đạt. 4/4 fixture đạt qua Swift với assertion tạm do CLT thiếu XCTest. `git diff --check` đạt.
- **Việc còn lại** — CI, XCTest qua SwiftPM, smoke test macOS 13.1, kiểm tra dừng khi đóng cửa sổ và đo CPU, RAM, kích thước app/DMG `NOT RUN`. Chỉ tiêu là mục tiêu chưa đo.

## Review safety và macOS 13.0

- **Thời điểm và trạng thái** — 2026-12-12 21:12 (UTC+07:00). Hoàn tất review và sửa P1 nhỏ trong fixture, venv. NO-GO cho phát hành và Clean thật.
- **Tệp đã sửa** — `docs/REVIEW.md`, `Package.swift`, `Tests/FixtureSupport/WorkspaceFixture.swift`, `Tests/OldProjectsTests/`, `Tests/PackageInventoryTests/PackageInventoryTests.swift`, `CHECKPOINT.md`.
- **Quyết định** — Tạo thư mục test riêng trực tiếp trong repo, kiểm tra danh tính trước teardown, ràng buộc nguồn Trash giả. Tách race của Trash thật thành việc riêng.
- **Kiểm thử** — Typecheck macOS 13.0 x86_64 và arm64 đạt, UI kiểm tra bằng nguồn ghép tạm. 11 ca chọn lọc đạt qua Swift 5.8.1 dùng assertion tạm. `git diff --check` đạt.
- **Còn lại** — Ba P1 mở gồm race khi chuyển Trash, bằng chứng tái tạo, symlink và volume của inventory. CI, XCTest đầy đủ và smoke test `NOT RUN`.

## Hồi quy P0/P1

- **Thời điểm** — 2026-12-12 21:22 (UTC+07:00).
- **Trạng thái và quyết định** — Hoàn tất nhóm Homebrew trong P1 inventory. Neo đường đọc theo prefix và kiểm tra thiết bị từng thành phần. Clean khóa.
- **Tệp đã sửa** — `Sources/PackageInventory/{InventoryIO,PackageInventoryScanner}.swift`, `Tests/{OldProjectsTests,PackageInventoryTests}/`, `.github/workflows/old-projects.yml`, `docs/REVIEW.md`, `CHECKPOINT.md`.
- **Kiểm thử** — PASS hai smoke Swift trên fixture, typecheck inventory macOS 13.0 x86_64/arm64 và cú pháp test. XCTest full, minos, volume lồng, CI và smoke UI `NOT RUN`.
- **Còn lại và lệnh tiếp theo** — P1 inventory ngoài Homebrew và các P1 dọn thật vẫn mở. CI chạy `swift build --product DevCleaner`, kiểm tra minos và chạy `swift test`.
- **Prompt resume** — Đọc `AGENTS.md`, checkpoint, `docs/REVIEW.md` và kiểm tra CI khi được giao. **Quota** — Khung 5 giờ 37%, context 26% riêng, tuần và trực tiếp `UNKNOWN`.

- **Checklist 21:25** — Fixture dùng dữ liệu trong repo và dịch vụ giả. Không khớp mẫu credentials trong 26 tệp Git thấy. Clean khóa.

## Cloud build Intel

- **Thời điểm và trạng thái** — 2026-12-12 21:31 (UTC+07:00). Hoàn tất pipeline Intel thủ công. Tệp đã sửa gồm `scripts/{build,package-dmg}.sh`, `.github/workflows/build.yml`, `README.md` và checkpoint. Đã thay workflow tự chạy cũ.
- **Quyết định** — Chọn `macos-15-intel`, artifact 5 ngày, app 0.1.0 ký ad-hoc. DMG kèm SHA-256.
- **Kiểm thử** — PASS cú pháp Bash, YAML, Info.plist và mẫu kiểm tra minos. CI, XCTest, Release, ký và DMG `NOT RUN`. Job chưa được trigger.
- **Còn lại và resume** — Khi được giao, đọc hướng dẫn và chạy thủ công workflow. Kiểm tra XCTest, Release, minos và DMG. Lệnh job là `bash scripts/build.sh` và `bash scripts/package-dmg.sh`. Khung 5 giờ 28%, tuần và context `UNKNOWN`.
