# Kế hoạch DevCleaner MVP v0.1

Mục tiêu là một app native dùng SwiftUI, AppKit và Foundation cho macOS 13.1, RAM 8 GB và SSD 256 GB. Deployment target là macOS 13.0. MVP giúp người dùng kiểm tra dữ liệu phát triển và đưa các mục đã xác nhận vào Trash theo [chính sách an toàn](SAFETY.md).

## Đóng gói và build

- Bắt đầu bằng Swift Package executable, một target logic có thể kiểm thử và một test target, không có dependency ngoài. CI build release rồi đóng gói `DevCleaner.app` với executable trong `Contents/MacOS` và `Info.plist` ghi mã định danh, phiên bản, tên executable và hệ điều hành tối thiểu. Chuyển sang Xcode project tối giản nếu quản lý bundle, resource hoặc cấu hình ký bằng Swift Package trở nên khó kiểm chứng. [Apple PackageDescription](https://developer.apple.com/documentation/packagedescription)
- Build và test trên GitHub Actions runner macOS. Chọn runner và artifact theo kiến trúc máy đích, `arm64` cho Apple silicon hoặc `x86_64` cho Intel. Nếu chưa biết kiến trúc, P03 xác nhận trước khi chốt artifact. CI kiểm tra kiến trúc và deployment target trong binary, đồng thời xác nhận cấu trúc bundle. Chạy smoke test mở app trên macOS 13.1 của máy đích trước khi xác nhận tương thích. [GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- Dùng toolchain có sẵn trên runner. Không cài tool local, dùng telemetry, daemon hoặc quyền quản trị. Nếu thiếu compiler local, ghi `NOT RUN` và chuyển kiểm thử sang CI.

## Kiến trúc và vòng đời scan

| Thành phần | Trách nhiệm |
| --- | --- |
| Scanner chỉ đọc | Duyệt các root đã phê duyệt, thu metadata và kích thước ước tính, phát kết quả theo lô. |
| Inventory | Đọc metadata từ nguồn đã định nghĩa cho package, runtime, SDK và Docker. Trả nguồn, trạng thái và phiên bản nếu xác minh được. |
| Safety policy | Phân loại ứng viên, giải thích quyết định và cấp điều kiện đủ cho Review & Clean. Mặc định chặn khi thiếu bằng chứng. |
| Cleanup executor | Nhận từng mục đã xác nhận, kiểm tra lại policy và danh tính filesystem, xử lý tuần tự và trả kết quả từng mục. |
| View model | Quản lý scan hiện hành, lô kết quả, tiến độ, hủy, lựa chọn, preview và kết quả cleanup. Cập nhật trạng thái UI trên main actor. |
| UI | SwiftUI cho sáu màn hình. Dùng `NSOpenPanel` để người dùng chọn thư mục project. |

- Scan async ngoài main actor. Khởi điểm tối đa 2 worker cho mỗi scan, duyệt theo luồng với hàng đợi và lô kết quả có giới hạn. Dừng khi chạm giới hạn độ sâu hoặc số mục theo nguồn và báo kết quả một phần. Gắn ID cho mỗi lượt scan để bỏ qua kết quả đến muộn.
- Kiểm tra hủy giữa các mục và trước khi phát lô. Khi người dùng hủy, ngừng cấp việc mới và đánh dấu kết quả là chưa đầy đủ. Các mục từ scan đã hủy cần quét lại trước khi dọn.
- Chỉ duyệt root cho từng adapter và thư mục project đã chọn. Không quét toàn ổ, đi qua symlink hay vượt ranh giới volume đã phê duyệt. Ghi nhận mục không đọc được và tiếp tục với phần còn lại trong phạm vi.

## Tiêu chí nghiệm thu theo module

| Module | Tiêu chí nghiệm thu |
| --- | --- |
| Dashboard | Mở được sáu khu vực trong app, có thao tác scan và hủy, hiển thị trạng thái chưa scan, đang scan, một phần, hoàn tất hoặc lỗi. Tổng ước tính lọc mục trùng và phân biệt dung lượng ứng viên với dung lượng hệ thống. |
| Developer Cache | Liệt kê các ứng viên theo nguồn allowlist, đường dẫn, loại, dung lượng ước tính và lý do đủ hoặc thiếu điều kiện. Cache lạ, thiếu quyền và symlink không thể chọn dọn. |
| Old Projects | Người dùng chọn root bằng `NSOpenPanel`. Kết quả phân biệt ngày sửa đổi với thời điểm sử dụng và hiển thị thời điểm sử dụng là chưa biết nếu thiếu tín hiệu đáng tin. Không đề xuất xóa project. Chỉ artifact khớp quy tắc mới có thể chuyển sang Review & Clean. |
| Package Inventory | Hiển thị package, runtime, SDK và Docker theo nguồn cùng phiên bản nếu đọc được. Phân biệt có dữ liệu, không phát hiện được, thiếu quyền và nguồn chưa hỗ trợ. Không có thao tác uninstall, prune hay xóa volume. |
| Review & Clean | Preview hiển thị đường dẫn, lý do, dung lượng ước tính và thao tác Trash. Người dùng xác nhận từng mục. Mục thay đổi sau preview bị bỏ qua. Kết quả hiển thị riêng mục đã chuyển, bỏ qua và thất bại. |
| System Overview | Hiển thị phiên bản macOS, kiến trúc, RAM và dung lượng của volume chứa thư mục người dùng. Dùng truy vấn metadata hệ thống, không duyệt toàn ổ. Hiển thị chưa biết khi truy vấn thất bại. |

## Thứ tự triển khai

| Mốc | Phạm vi và điều kiện chốt |
| --- | --- |
| P03 | Xác nhận kiến trúc máy đích. Tạo cấu trúc build và CI macOS. Build release, test và kiểm tra bundle tối thiểu, deployment target cùng kiến trúc. |
| P04 | Tạo scanner chỉ đọc, kiểu dữ liệu ứng viên và fixture. Xác minh giới hạn phạm vi, concurrency và hủy. |
| P05 | Thêm safety policy và Developer Cache với allowlist hẹp. Xác minh phân loại và dung lượng ước tính bằng fixture. |
| P06 | Thêm Old Projects với `NSOpenPanel`, metadata có nhãn rõ và nhận diện artifact theo loại project. |
| P07 | Thêm Package Inventory chỉ đọc cho package, runtime, SDK và Docker. |
| P08 | Ghép view model, Dashboard và System Overview. Xác minh điều hướng, trạng thái tiến độ và kết quả một phần. |
| P09 | Thêm Review & Clean, xác nhận từng mục và executor. Kiểm thử thay đổi filesystem sau preview và lỗi Trash trước khi bật thao tác. |
| P10 | Chạy kiểm thử tích hợp và đo hiệu năng trên fixture. Smoke test bundle trên máy đích macOS 13.1. Ghi kết quả, giới hạn và kiểm thử chưa chạy. |

## Fixture và đo hiệu năng

- Tạo mỗi fixture trong thư mục tạm riêng dưới workspace. Dùng cache giả, project có source và artifact giả, metadata package/runtime/SDK/Docker giả, cùng một cây lớn sinh từ dữ liệu tổng hợp có cấu trúc và kích thước cố định. Dùng dịch vụ Trash giả đưa nội dung vào thư mục cách ly bên trong fixture. Dùng cây trước và sau để xác nhận scan/inventory chỉ đọc và cleanup chỉ tác động mục được chọn. Các trường hợp lỗi nằm trong [chính sách an toàn](SAFETY.md).
- Đo bản release với cùng fixture, cùng bản OS và kiến trúc. Sau khoảng 30 giây ở trạng thái chờ, đo ba lượt scan đầy đủ và một lượt hủy giữa chừng. Ghi median và lượt tệ nhất cho thời gian scan, thời gian phản hồi khi hủy và CPU trung bình/đỉnh bằng lấy mẫu tiến trình mỗi giây. Ghi RAM ở trạng thái chờ và RSS cao nhất khi scan. Ghi số file, dung lượng fixture và số worker để tái lập phép đo.
- Báo kích thước theo byte của executable, bundle `.app` trên đĩa và artifact nén. Ghi riêng số liệu runner và máy đích. Mục tiêu ban đầu trên máy 8 GB là RSS lúc chờ ≤100 MiB, đỉnh khi scan ≤200 MiB, CPU lúc chờ trung bình ≤1% của một lõi và bundle release ≤20 MiB. Khi scan, UI vẫn nhận thao tác hủy. Dùng kết quả P10 để xác nhận hoặc điều chỉnh các mục tiêu đề xuất.
