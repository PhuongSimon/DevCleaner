# DevCleaner

DevCleaner là dự án tiện ích dọn dẹp dữ liệu phát triển trên macOS, hướng tới máy chạy macOS 13.1 với RAM 8 GB và SSD 256 GB.

Ứng dụng dùng SwiftUI, AppKit và Foundation với deployment target macOS 13.0. Màn hình Tổng quan hiển thị dung lượng ổ đĩa và dẫn đến các khu vực quét chỉ đọc. Từ màn hình Dự án, bạn có thể xem trước và chạy thử. Chức năng chuyển vào Trash đang khóa theo [kết quả rà soát an toàn](docs/REVIEW.md).

Mở **DevCleaner → Settings** hoặc nhấn **⌘,** để đổi chế độ sáng, tối hoặc theo hệ thống, xem phạm vi quét và kiểm tra phiên bản đang dùng.

## v0.1.0 · Bản dùng cá nhân cho Mac Intel

Trên macOS Ventura 13.1, bản kiểm thử đã mở được, quét 48 dự án mẫu trong 2,12 giây, hủy quét và hoàn tất Review chạy thử. Bản chốt giữ nguyên mã ứng dụng đã kiểm thử và tăng số bản dựng lên 2. Phạm vi bản này là xem dung lượng, kiểm kê và chạy thử. Các cải tiến giao diện sẽ được xem xét ở phiên bản sau.

## Build DMG trên GitHub Actions

1. Khi workflow có trên nhánh mặc định, vào **Actions → Build DevCleaner DMG → Run workflow**, chọn nhánh cần build và chạy.
2. Khi job thành công, mở trang của lượt chạy và tải **DevCleaner-macos-x86_64** trong mục **Artifacts**. Artifact được giữ 5 ngày.
3. Giải nén artifact và xác minh checksum trong thư mục vừa giải nén trước khi mở DMG.

```sh
shasum -a 256 -c DevCleaner-macos-x86_64.dmg.sha256
```

Workflow chạy trên runner Intel `macos-15-intel` khi bạn chạy thủ công hoặc đẩy commit lên nhánh thử nghiệm `ci/ventura-preview`. Job ghi commit và phiên bản Swift, chạy `swift test`, biên dịch Release, kiểm tra slice x86_64 và `minos` 13.0, rồi tạo và ký `DevCleaner.app`. Các test filesystem tạo fixture trong checkout và dùng dịch vụ Trash giả. Bước đóng gói mở DMG ở chế độ chỉ đọc, kiểm tra lại chữ ký và đối chiếu executable cùng Info.plist trước khi ghi checksum SHA-256. [Workflow](.github/workflows/build.yml) · [Script build](scripts/build.sh) · [Script đóng gói](scripts/package-dmg.sh)

Chữ ký ad-hoc dùng để kiểm tra tính toàn vẹn của bundle. Bản DMG chưa qua notarization của Apple.

Xem [AGENTS.md](AGENTS.md) để biết quy tắc làm việc và [CHECKPOINT.md](CHECKPOINT.md) để theo dõi trạng thái.
