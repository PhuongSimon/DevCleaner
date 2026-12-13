# Checkpoint
## P1 · Danh tính đích Trash

- Đã gỡ adapter Trash theo URL. API dọn vẫn khóa. Ba tình huống thay đối tượng hoặc cây con sau xác minh đã tái hiện bằng fixture. Xem docs/REVIEW.md.

## P1 · Nhận diện đầu ra build và khả năng phục hồi

- **Thời điểm và trạng thái** — 2026-12-13 12:18 UTC+07. Preview và chạy thử chặn tệp sai định dạng. Khả năng phục hồi vẫn chưa được xác minh. Clean khóa.
- **Tệp đã sửa** — Sources/OldProjects/{SafetyPolicy,ReviewSnapshot}.swift, Sources/DevCleaner/ReviewView.swift, Tests/OldProjectsTests/SafetyPolicyTests.swift, docs/{REVIEW,SAFETY}.md, CHECKPOINT.md.
- **Quyết định** — Đọc tối đa 10 byte trên descriptor đã mở. Kiểm tra .class, .pcm, .swiftmodule và marker rỗng. Giao diện ghi chưa xác minh khả năng tạo lại.
- **Kiểm thử** — PASS 26/26 ca Old Projects với assertion Swift tạm. Typecheck macOS 13.0 Intel và ARM, parse test, git diff --check đạt. CI, XCTest và thử build phục hồi NOT RUN.
- **Còn lại và lệnh tiếp theo** — Hai P1 dọn thật vẫn chặn mở Clean. Docker còn giới hạn socket. CI chạy swift test.
- **Prompt resume** — Làm một task Dashboard chỉ đọc theo sidebar hiện có. Dùng số liệu đã xác minh, giữ Clean khóa.
- **Quota và model** — Người dùng báo 77% đầu lượt. Từng khung, quota hiện tại và reasoning UNKNOWN. Model GPT-6.2 Sol.

## Dashboard · Tổng quan

- **Thời điểm và trạng thái** — 2026-12-13 12:29 UTC+07. Đã thêm Dashboard làm trang mở đầu trong sidebar.
- **Tệp đã sửa** — Sources/DevCleaner/{DashboardView,DevCleanerApp}.swift và CHECKPOINT.md.
- **Quyết định** — Dùng SystemMetrics cho dung lượng volume chứa thư mục người dùng. Lấy mẫu khi mở trang hoặc bấm làm mới. Nút mở màn hình Dự án và Gói phần mềm để người dùng chọn phạm vi và khởi động quét.
- **Kiểm thử** — PASS typecheck app macOS 13.0 Intel và ARM trên nguồn ghép tạm, git diff --check. CI, XCTest và kiểm tra UI trực tiếp NOT RUN.
- **Còn lại, lệnh và prompt resume** — Làm Developer Cache chỉ đọc theo P04 trong DOCX. Đọc docs/SAFETY.md, kiểm tra allowlist trên fixture, chạy swift test trên CI. Clean khóa. Settings và smoke test DMG còn thiếu.
- **Quota** — Người dùng báo 73% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## P04 · Developer Cache

- **Thời điểm và trạng thái** — 2026-12-13 12:33 UTC+07. Đã thêm quét từng vị trí và màn hình kết quả, có tiến độ và hủy.
- **Tệp đã sửa** — Sources/PackageInventory/{DeveloperCacheScanner,InventoryIO}.swift, Sources/DevCleaner/{DeveloperCacheView,DevCleanerApp}.swift, Tests/PackageInventoryTests/DeveloperCacheTests.swift, CHECKPOINT.md.
- **Quyết định** — Dùng đường dẫn mặc định đã biết. Giới hạn volume, symlink, độ sâu và số mục. Kết quả từ block được cấp phát, khử hardlink trong từng cây. Maven, Gradle và log VS Code chỉ xem xét. Yarn và pnpm chưa hỗ trợ.
- **Kiểm thử** — PASS 4/4 fixture với assertion Swift tạm, typecheck macOS 13.0 Intel và ARM trên nguồn ghép tạm, parse test, git diff --check. CI, XCTest, volume lồng và smoke UI NOT RUN.
- **Còn lại, lệnh và prompt resume** — Làm Settings native phản ánh phiên bản, phạm vi quét và trạng thái Clean. Chạy swift test trên CI. Smoke test DMG và P1 dọn thật vẫn mở.
- **Quota** — Người dùng báo 71% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## Cài đặt macOS

- **Thời điểm và trạng thái** — 2026-12-13 12:34 UTC+07. Thêm cửa sổ Settings native. Hiển thị phạm vi quét, trạng thái Clean, phiên bản và bản dựng.
- **Tệp đã sửa** — Sources/DevCleaner/{CleanerSettingsView,DevCleanerApp}.swift, README.md, CHECKPOINT.md.
- **Quyết định** — Lưu chế độ sáng, tối hoặc theo hệ thống bằng AppStorage và áp dụng cho cả hai cửa sổ. Đọc phiên bản từ bundle. Clean khóa.
- **Kiểm thử** — PASS typecheck macOS 13.0 Intel và ARM trên nguồn ghép tạm với cảnh báo thành lỗi. git diff --check đạt. CI và smoke UI NOT RUN.
- **Còn lại, lệnh và prompt resume** — Chốt kiểm tra pipeline Intel và chuẩn bị DMG chỉ đọc. Xác minh trạng thái workflow và nhánh trước khi chạy CI. Lệnh job là bash scripts/build.sh và bash scripts/package-dmg.sh. Các điều kiện cho Clean thật vẫn mở.
- **Quota** — Người dùng báo 67% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## GitHub Actions Intel · Kiểm tra DMG

- **Thời điểm và trạng thái** — 2026-12-13 12:37 UTC+07. Đã rà workflow Intel và thêm bước xác minh bundle bên trong DMG. HEAD và origin/main lưu cục bộ cùng ở 3f9038b, các thay đổi chưa commit.
- **Tệp đã sửa** — scripts/{build,package-dmg}.sh, README.md, CHECKPOINT.md.
- **Quyết định** — Ghi commit, OS và Swift vào log. Mở DMG chỉ đọc trong runner, kiểm tra chữ ký, executable, Info.plist và liên kết Applications trước khi ghi checksum.
- **Kiểm thử** — PASS YAML, bash -n cho hai script và git diff --check. Hai fixture dùng hdiutil/codesign giả đạt, gồm DMG hợp lệ và executable bị đổi. CI, ký, gắn DMG thật và smoke test Ventura NOT RUN.
- **Còn lại và lệnh tiếp theo** — Kiểm tra diff, commit tệp dự án lên nhánh build khi được giao và chạy workflow Build DevCleaner DMG. Lệnh job là bash scripts/build.sh và bash scripts/package-dmg.sh.
- **Prompt resume** — Xác định quyền và nhánh GitHub để chạy CI trên đúng commit hiện tại. Theo dõi XCTest, kiến trúc, minos 13.0 và DMG. Clean khóa.
- **Quota** — Người dùng báo 64% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## GitHub Actions Intel · Nhánh kiểm thử

- **Thời điểm và trạng thái** — 2026-12-13 12:41 UTC+07. Đã tạo nhánh ci/ventura-preview để đưa đúng mã hiện tại lên CI.
- **Tệp đã sửa** — .github/workflows/build.yml, README.md, CHECKPOINT.md. Commit thử nghiệm gom mã và fixture đã rà từ các checkpoint trước, giữ DOCX ở máy.
- **Quyết định** — Tự chạy workflow khi push đúng nhánh thử nghiệm, vẫn hỗ trợ bấm chạy thủ công. Clean khóa.
- **Kiểm thử** — PASS YAML, cú pháp Bash và git diff --check trước khi push. XCTest, CI, DMG và smoke test Ventura chờ kết quả.
- **Còn lại, lệnh và prompt resume** — Theo dõi workflow trên đúng SHA từ nhánh ci/ventura-preview, tải DMG nếu CI đạt và đối chiếu SHA-256. Lệnh job là bash scripts/build.sh và bash scripts/package-dmg.sh.
- **Quota** — Người dùng báo 53% đầu lượt. Từng khung và quota hiện tại UNKNOWN.
