# Chính sách an toàn MVP v0.1

## Phạm vi quét và phân loại

- Scan và inventory ở chế độ chỉ đọc. Review kiểm tra thêm đầu tệp của một số đầu ra build trong phạm vi đã chọn. Mỗi nguồn khai báo root được phép, giới hạn duyệt và volume. Root project do người dùng chọn bằng `NSOpenPanel`. Từ chối root quá rộng như toàn ổ hoặc toàn bộ home. Bỏ qua symlink, thư mục gắn volume khác và mục thiếu quyền. Nếu dừng do giới hạn hoặc lỗi, hiển thị phần chưa kiểm tra.
- Giữ phạm vi thử nghiệm trong workspace. Chỉ tạo và thay đổi dữ liệu giả trong fixture tạm. Dùng dịch vụ Trash giả trong test. Không chạy lệnh dọn thật, yêu cầu nâng quyền hoặc cài tool local.

| Phân loại | Điều kiện và hành động |
| --- | --- |
| Cache tái tạo | Đường dẫn, loại mục và nguồn khớp quy tắc allowlist, với căn cứ cho thấy công cụ có thể tái tạo nội dung. Có thể đưa vào preview. |
| Cần xem xét | Bao gồm project và artifact nghi là nội dung sinh ra. Chỉ artifact khớp quy tắc theo loại project, trong root đã chọn và được xác nhận riêng mới có thể dọn. Các mục thiếu bằng chứng chỉ để xem. |
| Không cho xóa | Source, secrets, khóa/chứng chỉ, cơ sở dữ liệu, cấu hình dự án, package đã cài, runtime, SDK, Docker và volume. Chặn mục hoặc cây chứa nội dung được bảo vệ, chưa xác minh hoặc không thể kiểm tra đầy đủ. |

- Mỗi quy tắc allowlist ghi root, mẫu thành phần đường dẫn, loại mục, nguồn nhận diện, loại nội dung được phép và điều kiện loại trừ. Khởi đầu với output build đã nhận diện trong vùng DerivedData mặc định của Xcode, hoặc `.build` tại gốc Swift Package người dùng chọn khi kiểm tra được toàn bộ cây và xác minh bố cục được hỗ trợ. Chỉ tên thư mục, ngày sửa đổi hay dung lượng đều chưa đủ để cấp quyền. Chặn cả mục cha nếu có nhánh chưa xác minh.
- ModuleCache và thư mục đầu ra JVM hiện chỉ dùng cho xem trước và chạy thử. Bố cục và chữ ký đầu tệp hỗ trợ nhận diện định dạng. Xác minh khả năng phục hồi cần bằng chứng riêng.
- Chỉ thu thập inventory package, runtime, SDK và Docker. Không tự uninstall, prune, dừng container hoặc thay đổi volume. Khi không xác minh được phiên bản, trạng thái hoặc dung lượng, hiển thị chưa biết. Ngày sửa đổi chỉ được hiển thị với nhãn ngày sửa đổi.

## Xem trước, xác nhận và thực thi

1. Preview từng mục với nguồn, đường dẫn, phân loại, lý do đủ điều kiện, dung lượng ước tính và thao tác Trash. Các mục bắt đầu ở trạng thái chưa chọn. Mục chồng lấn cha và con chỉ xuất hiện một lần trong danh sách thực thi. Dung lượng ước tính không được diễn giải thành số byte đã giải phóng.
2. Gắn xác nhận từng mục với lượt scan, phiên bản policy, root, đường dẫn và danh tính filesystem của mục, gồm volume, file ID và loại mục. Hủy xác nhận khi preview đổi, lượt scan bị hủy hoặc policy đổi. Nếu không lấy được thông tin để đối chiếu, chặn mục.
3. Ngay trước mỗi thao tác, kiểm tra tất cả thành phần từ root, không theo symlink, xác minh containment theo thành phần đường dẫn và ranh giới volume. So khớp danh tính root, đối tượng và các điều kiện allowlist. Với thư mục, xác minh nội dung và chặn nếu cây đã đổi hoặc có phần không kiểm tra được. Nếu mục biến mất, bị thay hoặc chuyển tên, bỏ qua và yêu cầu quét lại.
4. Kiểm tra lại đường dẫn rồi gọi Trash theo đường dẫn vẫn có khoảng thời gian đối tượng có thể bị thay thế. P09 phải đánh giá cách ràng buộc thao tác với đối tượng đã xác minh và kiểm thử thay đổi tại ranh giới thực thi. Giữ thao tác dọn ở chế độ vô hiệu hóa với mọi quy tắc mà app chưa bảo đảm được đích. Chỉ chuyển vào Trash khi phù hợp và khả dụng. Nếu Trash thất bại, báo lỗi và giữ mục để người dùng kiểm tra. Không chuyển sang xóa vĩnh viễn.
5. Xử lý tuần tự và ghi kết quả riêng cho từng mục. Khi hủy, ngừng trước mục kế tiếp và hiển thị những mục đã hoàn thành. Mỗi lần thử lại cần quét và xác nhận lại. Báo trạng thái hoàn tất một phần khi có lỗi. Log cục bộ chỉ ghi mã kết quả và lý do cần thiết, tránh secrets và đường dẫn riêng tư.

## Kiểm thử chặn phát hành

| Fixture trong workspace | Kết quả mong đợi |
| --- | --- |
| Cache allowlist, cache tên gần giống, `.build` hợp lệ và `.build` chứa source hoặc dữ liệu lạ | Chỉ mục khớp đầy đủ quy tắc vào preview dọn. Mục bị chặn và nội dung được bảo vệ giữ nguyên. |
| Symlink ở root, mục trung gian và mục đích, vòng lặp symlink, đường dẫn có `..` và hai root có tiền tố giống nhau | Không thoát root, theo symlink hoặc chuyển mục sai. Dùng fixture thứ hai trong workspace làm đích mô phỏng bên ngoài root. |
| Đổi tên, thay thư mục bằng symlink, tạo lại mục cùng tên hoặc thêm tệp được bảo vệ sau preview | Executor bỏ qua mục bị thay đổi. Dùng điểm đồng bộ trong test để mô phỏng thay đổi ngay trước thực thi và xác nhận Trash giả chưa nhận mục sai. |
| Thiếu quyền, giới hạn duyệt, volume khác, mục không còn tồn tại hoặc Trash báo lỗi | UI hiển thị lý do và trạng thái một phần. Mô phỏng volume khác bằng adapter fixture. Không mở rộng quyền hay chuyển sang xóa trực tiếp. |
| Hủy scan, hủy cleanup sau mục đầu, hai ứng viên cha–con, nhiều mục với một mục lỗi | Không phát kết quả cũ vào lượt scan mới. Không dùng kết quả đã hủy để dọn. Không xử lý hai lần cùng cây. Kết quả từng mục khớp với filesystem fixture. |
| Inventory có metadata thiếu và dữ liệu cài đặt giả | Hiển thị trạng thái nguồn chính xác. Snapshot fixture trước và sau giống nhau. |
