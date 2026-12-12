# Checkpoint

- **Thời điểm** — 2026-12-12 19:51 (UTC+07:00)
- **Task** — Bổ sung hướng dẫn chọn model và cơ chế dự phòng quota Plus.
- **Trạng thái** — Hoàn tất.
- **Tệp đã sửa** — `AGENTS.md`, `CHECKPOINT.md`.
- **Quyết định** — Chọn model theo loại việc và áp dụng ngưỡng dựa trên tỷ lệ quota còn lại thấp nhất đang hiển thị.
- **Kiểm thử** — Đã kiểm tra các mục chọn model, năm ngưỡng quota và giới hạn 60 dòng. Build và kiểm thử app `NOT RUN` vì chỉ cập nhật tài liệu.
- **Việc còn lại** — Chờ chủ dự án giao task tiếp theo.
- **Lệnh tiếp theo** — `/model`, rồi `/status` trong giao diện Codex trước task tiếp theo.
- **Prompt resume** — Đọc `AGENTS.md` và `CHECKPOINT.md`, chọn model theo loại việc, kiểm tra quota Plus và áp dụng ngưỡng tương ứng trước khi bắt đầu task.
- **Quota Plus quan sát được** — `UNKNOWN` cho cả khung 5 giờ và khung tuần.
