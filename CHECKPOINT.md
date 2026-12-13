# Checkpoint
## P1 · Đầu ra build

- Preview và chạy thử kiểm tra đầu tệp của JVM và ModuleCache. Khả năng phục hồi và danh tính đích Trash chưa được xác minh. Adapter Trash theo URL đã được gỡ, Clean giữ khóa. Xem docs/REVIEW.md.

## Dashboard · Tổng quan

- Trang mở đầu dùng SystemMetrics để hiển thị dung lượng volume và điều hướng đến các màn quét. Typecheck Intel và ARM đạt. Đã có Cài đặt sáng/tối/theo hệ thống.

## P04 · Developer Cache

- **Thời điểm và trạng thái** — 2026-12-13 12:33 UTC+07. Đã thêm quét từng vị trí và màn hình kết quả, có tiến độ và hủy.
- **Tệp đã sửa** — Sources/PackageInventory/{DeveloperCacheScanner,InventoryIO}.swift, Sources/DevCleaner/{DeveloperCacheView,DevCleanerApp}.swift, Tests/PackageInventoryTests/DeveloperCacheTests.swift, CHECKPOINT.md.
- **Quyết định** — Dùng đường dẫn mặc định đã biết. Giới hạn volume, symlink, độ sâu và số mục. Kết quả từ block được cấp phát, khử hardlink trong từng cây. Maven, Gradle và log VS Code chỉ xem xét. Yarn và pnpm chưa hỗ trợ.
- **Kiểm thử** — PASS 4/4 fixture với assertion Swift tạm, typecheck macOS 13.0 Intel và ARM trên nguồn ghép tạm, parse test, git diff --check. CI, XCTest, volume lồng và smoke UI NOT RUN.
- **Còn lại, lệnh và prompt resume** — Làm Settings native phản ánh phiên bản, phạm vi quét và trạng thái Clean. Chạy swift test trên CI. Smoke test DMG và P1 dọn thật vẫn mở.
- **Quota** — Người dùng báo 71% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## GitHub Actions Intel · DMG kiểm thử có sẵn

- **Thời điểm và trạng thái** — 2026-12-13 12:48 UTC+07. Đã push 0491698 lên ci/ventura-preview. GitHub Actions run 49073301421 đạt. main giữ nguyên.
- **Tệp đã sửa** — .github/workflows/build.yml, README.md, CHECKPOINT.md. Commit gom mã và fixture từ các checkpoint trước. DOCX giữ ở workspace.
- **Quyết định** — Tự chạy workflow khi push đúng nhánh thử nghiệm. Artifact Intel chỉ để kiểm thử, Clean khóa.
- **Kiểm thử** — PASS cú pháp YAML và Bash, git diff --check, swift test và build Release trên CI. CI kiểm tra x86_64, minos 13.0, ký, mở lại DMG và đối chiếu bundle. SHA-256 bản tải về đạt.
- **Tệp và lệnh tiếp theo** — dist/preview-0491698/DevCleaner-macos-x86_64.dmg. Trong thư mục đó chạy shasum -a 256 -c DevCleaner-macos-x86_64.dmg.sha256.
- **Prompt resume** — Kiểm thử app từ đúng DMG Intel trên Ventura 13.1. Kiểm tra mở app, sáng/tối, sidebar, kết quả chỉ đọc, hủy quét và Review dry-run với fixture. Smoke test Ventura NOT RUN.
- **Quota** — Người dùng báo 53% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## Ventura 13.1 Intel · Smoke test

- **Thời điểm và trạng thái** — 2026-12-13 12:57 UTC+07. Người dùng đã mở app. Tiến trình đang chạy khớp executable từ DMG 0491698. App 0.1.0 build 1, Intel.
- **Tệp đã sửa** — CHECKPOINT.md. Fixture cục bộ dưới DevCleanerFixture-* và manifest tại .build/ventura-smoke.json, không đưa vào Git.
- **Kiểm thử** — PASS mở app, SHA-256, chữ ký, đối chiếu executable. Logic scan, mặc định bỏ chọn, dry-run và hủy đạt bằng Swift trên fixture. SHA-256 ba tệp fixture giữ nguyên. Một mẫu tiến trình ghi RSS 23,696 KiB và CPU 0,0%.
- **Còn lại** — Thao tác UI scan/Review, chuyển sidebar, sáng/tối, hủy và benchmark chính thức chưa xác minh. Phiên không có Accessibility cho tự động hóa. Clean vẫn khóa.
- **Lệnh và prompt resume** — Dùng fixture đã lưu trong .build/ventura-smoke.json và chạy lại .build/ventura-fixture-smoke.swift nếu cần. Ghi kết quả smoke UI từ app và xử lý một lỗi đã tái hiện nếu có.
- **Quota** — Người dùng báo 47% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## P10 · Đo Old Projects trên Ventura

- **Thời điểm và trạng thái** — 2026-12-13 13:02 UTC+07. Đo logic scanner bằng Swift trên Ventura 13.1 Intel. Chưa đo đường đi qua giao diện Release.
- **Tệp đã sửa** — CHECKPOINT.md. Fixture và script tạm ở workspace, manifest tại .build/ventura-perf.json. Fixture giữ để so sánh lại, không commit.
- **Kiểm thử** — PASS 3 lượt quét đủ 48 dự án và 48 preview. Fixture 23.088 tệp, 553.488 byte logic, cấp phát 92.352 KiB. Một worker. Scan 14,78 / 15,74 / 14,09 giây. Hủy giữa lượt sau 50 ms, phản hồi 1,59 ms. Hash, inode, size và mtime tất cả tệp giữ nguyên.
- **Kích thước** — DMG 575.914 byte, executable 1.752.640 byte, bundle trên ảnh gắn cấp phát 1.720 KiB.
- **Còn lại, lệnh và prompt resume** — Dùng cùng fixture để đo thời gian trong app Release trước khi tối ưu. UI, RSS đỉnh và CPU bản Release NOT RUN. Chạy lại khi cần bằng swift -module-cache-path .build/module-cache .build/ventura-perf.swift. Clean khóa.
- **Quota** — Người dùng báo 42% đầu lượt. Từng khung và quota hiện tại UNKNOWN.

## P10 · Mẫu tiến trình Release

- 45 mẫu trên Ventura 13.1. RSS trung vị 40.784 KiB, đỉnh 46.260 KiB. CPU ps trung bình 4,36%, đỉnh 46,9%. Mẫu chưa tách idle/scan. Cả hai fixture giữ nguyên.

## Dự án · Kết quả và thời gian quét

- **Thời điểm và trạng thái** — 2026-12-13 13:10 UTC+07. Người dùng báo đã quét được thư mục benchmark trên bản Release 0491698. Thời gian và số dự án từ lượt đó chưa ghi nhận.
- **Tệp đã sửa** — Sources/DevCleaner/DevCleanerApp.swift, CHECKPOINT.md.
- **Quyết định** — Hiển thị số dự án và thời gian từ lúc bấm Quét. Phân biệt hoàn tất, một phần và không đọc được mọi root. Kết quả từ lượt cũ không ghi đè sau khi hủy hoặc quét lại.
- **Kiểm thử** — PASS git diff --check và typecheck app cho macOS 13.0 Intel và ARM trên nguồn ghép tạm. CI run 49075486252 trên 0745e72 đạt XCTest, Release Intel, minos 13.0, ký và kiểm tra bundle trong DMG. SHA-256 bản tải về đạt. Giao diện Dự án đã xác nhận lượt quét đầy đủ trên Ventura. Clean khóa.
- **Còn lại, lệnh và prompt resume** — Người dùng xác nhận Hủy quét và Review chạy thử đạt trên DMG 0745e72. Đã yêu cầu commit và build lại bản chốt v0.1.0 dùng cá nhân. Giao diện sẽ phát triển ở phiên bản sau.
- **Mốc build** — 2026-12-13 13:14 UTC+07. Đã push 0745e72 lên ci/ventura-preview và tải DMG.
- **Smoke test** — 2026-12-13 13:23 UTC+07. Người dùng đã mở bản mới. SHA-256, executable đang chạy và chữ ký khớp DMG 0745e72. Kiểm tra 23.088 tệp benchmark PASS. Lúc 13:25, người dùng xác nhận UI hiện Quét hoàn tất, 48 dự án, 2,12 giây.
- **Chốt bản** — Bump CFBundleVersion lên 2, giữ mã Swift đã kiểm thử. Commit README, scripts/build.sh và checkpoint trên nhánh ci/ventura-preview. Clean khóa. Quota gần nhất người dùng báo 23%, quota hiện tại UNKNOWN.
