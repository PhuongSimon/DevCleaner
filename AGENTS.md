# Hướng dẫn cho coding agent

## Nền tảng và build

- DevCleaner nhắm tới máy chạy macOS 13.1, RAM 8 GB, SSD 256 GB. Đặt deployment target macOS 13.0.
- Dùng SwiftUI, AppKit và Foundation native. Không dùng Electron, dependency ngoài, telemetry, daemon hoặc `sudo`.
- Không cài công cụ local. Build trên GitHub Actions.

## Phạm vi và an toàn

- Agent chỉ làm việc trong workspace. Không thay đổi file thật ngoài repo và không chạy lệnh dọn thật. Dữ liệu thử chỉ nằm trong fixture tạm được tạo trong workspace.
- Không xóa mã nguồn, secrets, cơ sở dữ liệu hoặc package và volume chưa được xác minh.
- App quét ở chế độ chỉ đọc, hiển thị bản xem trước và yêu cầu người dùng xác nhận từng mục. Chuyển vào Trash khi phù hợp. Kiểm tra lại đường dẫn và symlink ngay trước mỗi thao tác dọn.

## Quy trình mỗi lượt

- Chỉ thực hiện một task mỗi lượt. Đọc `AGENTS.md`, `CHECKPOINT.md` và các tệp liên quan trực tiếp. Giới hạn log và tránh đọc toàn bộ repo hoặc thư mục home.
- Giữ đúng phạm vi được giao. Nếu máy thiếu compiler local, ghi `NOT RUN` và để CI chạy kiểm thử.
- Cập nhật `CHECKPOINT.md` sau mỗi task nhỏ hoặc mốc nhỏ và giữ tệp tối đa 60 dòng. Ghi thời điểm, task, trạng thái, tệp đã sửa, quyết định, kiểm thử đã chạy và kết quả hoặc `NOT RUN`, việc còn lại, lệnh tiếp theo, prompt resume và quota quan sát được hoặc `UNKNOWN`. Không ghi secrets hay đường dẫn riêng tư.

## 1.1 Chọn model trước mỗi công việc

| Nhóm | Model hoặc thiết lập |
| --- | --- |
| Mặc định | GPT-6.2 Sol / Medium, hoặc model Sol có sẵn gần nhất. |
| Việc nhỏ, rõ ràng | GPT-6 Luna / Low nếu có. Nếu không, dùng Sol / Low hoặc Medium. |
| An toàn khi xóa, bug khó | GPT-6.3 Astra / Medium hoặc Sol / High, chỉ dùng khi cần. |
| Tốc độ | Dùng Standard. Tránh Fast/Ultrafast và tránh dùng Extra High làm mặc định. |

Trong Codex, dùng `/model` để chọn model và reasoning mà tài khoản hiển thị, rồi dùng `/status` để xác nhận. Có thể dùng `/statusline` để bật rate limits và thống kê context nếu phiên bản hỗ trợ. Model và quyền truy cập có thể thay đổi. Chỉ chọn model có trong picker.

## 1.2 Cơ chế dự phòng quota Plus 5–10%

| Quota còn lại thấp nhất | Hành động |
| --- | --- |
| Trên 30% | Dùng một prompt nhỏ và lưu checkpoint ngay sau mốc. |
| 21–30% | Chỉ làm một việc ngắn rồi kiểm tra lại quota. |
| 11–20% | Chỉ chốt việc đang làm, lưu tiến độ và dừng sớm. Không bắt đầu module hoặc task mới. |
| 6–10% | Dừng việc chính. Chỉ lưu memo ngắn nếu thật sự cần. |
| 0–5% | Không gửi thêm prompt. Chủ dự án tự ghi memo bằng Terminal hoặc trình soạn thảo. |

- Kiểm tra rate limits nếu xem được. Dùng tỷ lệ còn lại thấp nhất trong các giới hạn hiển thị, gồm khung 5 giờ, khung tuần và các giới hạn liên quan. Theo dõi context window riêng. Nếu khung 5 giờ còn 60% và khung tuần còn 14%, lưu tiến độ và dừng.
- Nếu không xem được quota, dùng số chủ dự án cung cấp hoặc yêu cầu họ kiểm tra. Ghi `UNKNOWN` cho số liệu còn thiếu và không ước đoán.
- Mục tiêu là dừng khi quota còn ≥10%. Mốc 5% dành cho dự phòng khẩn cấp. Lưu tiến độ trước khi chạm mốc này.
- Khi chủ dự án báo `STOP`, ưu tiên ghi memo ngắn rồi dừng. Không tự tăng quyền hoặc mua credits.
