# Rà soát an toàn và tương thích macOS 13.0

Ngày 12-12-2026 · DevCleaner · HEAD `6cf5377` và các tệp đang phát triển trong workspace.

**NO-GO cho phát hành và Clean thật. GO cho kiểm thử cô lập và dry-run trên fixture.** Chưa có bằng chứng CI cho bản đang rà. Ngay cả khi CI đạt, thao tác Trash vẫn cần bảo đảm danh tính đích và có quy tắc chứng minh được khả năng tái tạo. Các bước tái hiện dưới đây chỉ dùng dữ liệu tổng hợp trong workspace và dịch vụ Trash giả.

`git diff HEAD` lúc bắt đầu chỉ chứa checkpoint. Mã ứng dụng, test, manifest và workflow đều chưa được Git theo dõi nên đã rà trực tiếp các tệp này. Số dòng bên dưới theo bản sau sửa. Đường dẫn mã Swift tính từ `Sources/`, đường dẫn test tính từ gốc repo.

## P0

Chưa thấy đường thực thi từ giao diện hiện tại tới xóa tùy ý hoặc chạy shell từ dữ liệu nhập. `DevCleaner/ReviewView.swift:63,127` và `OldProjects/CleanupExecutor.swift:86–92` cùng khóa Clean. Xác nhận công khai chỉ cấp dry-run, bộ xử lý còn kiểm tra mục đích tại dòng 102–105. Trong app chỉ có một lệnh chuyển Trash, không có đường xóa vĩnh viễn hoặc dọn Trash. Kết luận này giới hạn ở cấu hình hiện tại.

## P1 còn mở

### 1. Đích Trash có thể bị thay ngay sau khi xác minh

`OldProjects/ReviewSnapshot.swift:58–99`, `OldProjects/SafetyPolicy.swift:151–156`, `OldProjects/CleanupExecutor.swift:139–157,91`. Scanner mở từng thành phần với cờ chống symlink, đối chiếu thiết bị, inode, loại, quyền và cây. Các descriptor đóng khi hàm chụp snapshot trả về. Executor sau đó chỉ giao URL cho thao tác di chuyển. Một tiến trình khác có thể đổi mục hoặc thư mục cha trong khoảng này. Rủi ro tiềm ẩn mất dữ liệu khi bật Clean.

- Tái hiện bằng cách đặt điểm đồng bộ ngay đầu callback Trash giả, đổi tên thư mục đã kiểm tra và tạo thư mục giả thứ hai cùng tên. Chỉ đối chiếu inode, dừng trước khi di chuyển. Test tại `Tests/OldProjectsTests/SafetyPolicyTests.swift:256` thay mục kế tiếp, chưa bao phủ thời điểm này của chính mục đang xử lý.
- **Task riêng** — Chứng minh thao tác cuối gắn với đúng đối tượng, cả khi thay cha, thay leaf hoặc đổi cây con. Kiểm thử từng điểm cắt. Giữ khóa nếu API đích chỉ nhận đường dẫn và vẫn còn cửa sổ thay thế.

### 2. Quy tắc nhận diện thiếu bằng chứng để cho dọn thật

`OldProjects/SafetyPolicy.swift:45–80,85–97`, `OldProjects/ReviewSnapshot.swift:128–148`. Kiểm tra bố cục, đuôi tệp và metadata có thể chấp nhận nội dung do người dùng tự lưu. Tên tệp nằm trong allowlist chưa chứng minh được nguồn tạo hoặc bản sao. Việc đối chiếu snapshot chỉ chứng minh metadata khớp lần quét.

- Tái hiện bằng project có `pom.xml` và `target/classes/A.class` chứa chuỗi fixture. Helper tại `Tests/OldProjectsTests/SafetyPolicyTests.swift:289–299` đã tạo đúng trường hợp này. Dry-run hiện chấp nhận. Tương tự với tệp đặt tên giống module SwiftPM.
- **Task riêng** — Giữ các quy tắc này ở mức xem xét. Trước khi cho dọn, xác định bằng chứng nguồn tạo và điều kiện khôi phục cho từng loại. Thêm ca dữ liệu giả đổi đuôi, hardlink phát sinh sau preview, khóa hoặc database nằm trong nhánh mới. Cần xác nhận riêng cho Trash, không dùng lại xác nhận chạy thử.

### 3. Một số nguồn inventory có thể đi qua symlink hoặc volume ngoài phạm vi

`PackageInventory/InventoryIO.swift:10–26,36–47,94–108`, `PackageInventory/PackageInventoryScanner.swift:59–68,95–103,174–179,213–218,264–275`. Các thư mục gốc có thể được mở với `follow: true`. Một số binary được resolve để suy ra thư mục cài. Đọc receipt theo đường dẫn đầy đủ vẫn có thể theo symlink trung gian. Điều này cho phép đọc metadata ngoài nguồn dự kiến và có thể gây chờ I/O khi đích là volume khác.

- Tái hiện với hai cây giả A và B. Cho Cellar trong A trỏ tới B có receipt giả. Truyền A làm `systemRoot` của `InventoryScan` với môi trường rỗng. Kiểm tra tên package từ B có xuất hiện trong báo cáo A hay không.
- **Task riêng** — Định nghĩa đích hợp lệ cho từng nguồn cài có symlink, kiểm tra từng thành phần, volume và quyền bằng descriptor. Thêm test nested link, đổi đích giữa lúc liệt kê và đọc, từ chối quyền và volume mô phỏng. Giới hạn bản sửa lần này ở venv do người dùng chọn.

## P1 đã sửa trong lượt này

| Vị trí | Vấn đề, cách kiểm tra và kết quả |
| --- | --- |
| `Tests/FixtureSupport/WorkspaceFixture.swift:10–34`, `Tests/OldProjectsTests/OldProjectsScannerTests.swift:172`, `Tests/PackageInventoryTests/PackageInventoryTests.swift:172` | Trước đây hai suite dựa vào thư mục chạy và `.build`. Tái hiện trên bản cũ bằng thư mục chạy giả với `.build` trỏ sang cây giả thứ hai. Nay helper neo vào repo theo tệp nguồn, tạo thư mục UUID mới độc quyền với mode 0700, giữ descriptor, kiểm tra owner, device, inode và đường dẫn trước teardown. Writer từ chối ghi đè. |
| `Tests/OldProjectsTests/SafetyPolicyTests.swift:10–34,280–286` | Trash giả từng di chuyển trực tiếp URL do mã đang test cung cấp. Nay chỉ nhận đúng target dự kiến và thao tác trên đường dẫn do fixture tạo. Test mới đưa target sai rồi thay thư mục trước teardown. Cả hai bị từ chối, tệp mẫu còn nguyên. |
| `PackageInventory/PackageInventoryScanner.swift:224–240`, `PackageInventory/InventoryIO.swift:36–42`, `Tests/PackageInventoryTests/PackageInventoryTests.swift:77–93` | Một `.venv` liên kết sang cây giả khác từng dẫn tới đọc `pyvenv.cfg` ngoài gốc. Nay chặn traversal, bỏ resolve trước khi đọc và mở bằng `O_NOFOLLOW_ANY`. Test xác minh venv hợp lệ vẫn hiện và nguồn bị chặn báo kết quả một phần. |

Giới hạn của fixture còn lại là thao tác Foundation theo đường dẫn sau khi kiểm tra. Test mới bao phủ thay thế trước bước kiểm tra. Thay đồng thời ngay bên trong thao tác vẫn cần kiểm chứng trên runner cô lập. Trước khi dùng checkout có tiến trình khác cùng sửa, tách việc ràng buộc ghi, đổi tên và teardown vào descriptor, kiểm tra thay cha và mount lồng. Không dùng dữ liệu cá nhân làm đích giả.

## P2 và kiểm thử còn thiếu

| Vị trí | Quan sát và cách tái hiện trên fixture | Việc cần xác minh |
| --- | --- | --- |
| `OldProjects/OldProjectsScanner.swift:93–121,321–343` | Root kiểm tra ký tự, home, tên cấm và symlink. Một số thư mục rất rộng vẫn có thể quét chỉ đọc. Root con có thể được bỏ qua khi gặp ancestor đã quét. | Dùng cây nhiều cấp và hai root chồng lấn. Đặt symlink hoặc thư mục mất quyền sau ancestor. Kiểm tra trạng thái từng root và thông báo phần chưa quét. |
| `OldProjects/ReviewSnapshot.swift:62–68,163–186`, `OldProjects/SafetyPolicy.swift:156` | Snapshot lưu cả thời gian đổi metadata của các cha. Tạo thêm một sibling trong cha fixture sau scan có thể khiến mục hợp lệ bị từ chối. Kiểm tra quyền parent chưa chứng minh Trash sẽ được ACL cho phép. | Test sibling, ACL từ chối, ổ chỉ đọc, owner khác và thay quyền sau scan. Giữ hành vi chặn khi thiếu bằng chứng. |
| `DevCleaner/ReviewView.swift:14–16,94,109,119–120`, `OldProjects/CleanupExecutor.swift:36–54` | Nhóm, sắp xếp, lọc và tìm kết quả tuyến tính trong lúc dựng UI. Tra cứu từng hàng có thể thành bậc hai khi cuộn hết danh sách. | Fixture nhiều nghìn mục, đo thời gian mở sheet, cuộn, chọn và xác nhận. Chỉ lập chỉ mục theo UUID sau khi đo. |
| `DevCleaner/DevCleanerApp.swift:122,164–180`, `DevCleaner/PackageInventoryView.swift:72,123–142`, `PackageInventory/PackageInventoryScanner.swift:44–53` | Task có kiểm tra ID và hủy worker. Nếu view biến mất khi scan, nhánh hủy có thể giữ ID cũ, dẫn đến chạy lại khi view hiện. Sort và truy vấn filesystem đồng bộ có thể trì hoãn hủy. | Chuyển tab, đóng cửa sổ, quét lại nhanh với I/O giả chậm. Kiểm tra worker cũ đã kết thúc và kết quả mới không bị ghi đè. |
| `DevCleaner/SystemOverviewView.swift:20,85–93,121–145` | Handler áp lực RAM giữ nguồn sự kiện. `defer` tháo handler và hủy nguồn khi task kết thúc. Chưa xác nhận rò bộ nhớ. | Mở và đóng nhiều cửa sổ, thu nhỏ và đổi tab giữa lượt lấy mẫu. Đo số task, nguồn dispatch, RSS và CPU khi nghỉ trên máy đích. |
| `OldProjects/OldProjectsScanner.swift:249–282`, `PackageInventory/InventoryIO.swift:59–87` | Scanner cộng `st_size` theo tên, inventory khử trùng inode trong từng cây. Hai hardlink, sparse file hoặc clone có thể cho số byte logic lớn hơn dung lượng vật lý. | Test hardlink và sparse file. UI chỉ được gọi đây là ước tính. Review chặn hardlink. Tệp trong Trash còn chiếm chỗ. |
| `PackageInventory/InventoryIO.swift:146–161`, `PackageInventory/PackageInventoryScanner.swift:293–302` | Trạng thái Docker Desktop và loại socket được kiểm tra trước truy vấn. Socket có thể đổi giữa hai GET. | Mock socket sai owner, cha là symlink, socket biến mất, timeout và JSON lỗi sau khi lấy phiên bản. Kiểm tra giữ kết quả một phần, không khởi động daemon. |

## Subprocess và credentials

Chỉ có một nơi tạo `Process` trong `PackageInventory/InventoryIO.swift:169–208`. Truyền mảng đối số trực tiếp. Không thấy nội suy shell. `system(_:)` trong `PackageInventoryScanner.swift:56` là hàm ghép URL. stdin và stderr đi tới null, stdout được đọc nonblocking theo khối 8 KiB. Môi trường con chỉ có PATH và LC_ALL. Không thấy lệnh cài đặt, cập nhật, purge, sudo hoặc thao tác với dịch vụ hệ thống.

| Executable | Mục đích và giới hạn |
| --- | --- |
| `/usr/bin/curl` tại `InventoryIO.swift:153–162` | Chỉ GET `/version` và `/volumes` trên Unix socket cục bộ. Tắt cấu hình người dùng, glob và proxy. Kết nối 1 giây, curl 3 giây, runner 4 giây mỗi lệnh, stdout tối đa 512 KiB. |
| `/bin/echo` tại `Tests/PackageInventoryTests/PackageInventoryTests.swift:141` | Kiểm tra đối số nguyên văn, 2 giây và 1 KiB. |
| `/usr/bin/yes` tại dòng 145 | Kiểm tra ngắt output, 2 giây và 1 KiB. |
| `/bin/sleep` tại dòng 152 | Kiểm tra timeout với đối số 5 giây, giới hạn 200 ms và 1 KiB. |

**P2** — Deadline bắt đầu sau `process.run()`. Khi timeout, hủy hoặc quá output, dòng 186 gửi SIGKILL cho PID của subprocess còn chạy. Chưa kiểm tra lỗi gửi tín hiệu hay xác nhận tiến trình kết thúc. Cần test hủy ngay sau khởi chạy, exit khác 0, đúng ngưỡng và vượt 1 byte, cùng nhiều lượt liên tiếp để đếm descriptor và tiến trình con. Đây là các giới hạn từng lệnh, chưa có deadline tổng cho inventory.

Rà nguồn, test và workflow chưa thấy credential nhúng. `OldProjects/CleanupExecutor.swift:110–115` ghi UUID và mã kết quả. `PackageInventoryScanner.swift:9,59–64` lấy môi trường tiến trình để chọn prefix. Đường dẫn và tên xuất hiện trong UI. Cần test chuỗi đánh dấu giả trong metadata và biến môi trường để xác minh log không chứa đường dẫn, giá trị môi trường, phản hồi Docker hay stderr. Workflow chỉ yêu cầu `contents: read`.

## Kiểm chứng và điều kiện phát hành

- `Package.swift:6` đặt macOS 13.0. Swift 5.8.1 kiểm tra kiểu nguồn và UI ở đích x86_64 và arm64 cho macOS 13.0. Kiểm tra UI dùng bản ghép nguồn tạm trong workspace. Việc kiểm tra này chưa xác minh ranh giới module, liên kết binary hoặc hành vi runtime.
- 11 ca chọn lọc đạt bằng trình thông dịch Swift và assertion tạm trong workspace, gồm 1 ca cô lập fixture, 6 ca inventory và 4 ca metric. Docker dùng dữ liệu giả. Các test scanner đi từ thư mục gốc qua home được dành cho CI theo giới hạn lượt này.
- **NOT RUN** — XCTest đầy đủ qua SwiftPM, build app, CI, smoke test giao diện, Instruments và benchmark. CLT local thiếu XCTest. Chưa chạy Clean thật.
- Trên runner macOS cô lập, chạy `swift build --product DevCleaner` và `swift test` cho đúng commit chứa cả nguồn, helper, test và workflow. Lưu kết quả test, kiểm tra kiến trúc và `minos` của executable. `.github/workflows/old-projects.yml:9–14` dùng macos-latest nên cần thêm smoke test trên macOS 13.0 hoặc 13.1 thật. Giữ Clean khóa cho đến khi xử lý các P1 liên quan và có bằng chứng CI.

## Hồi quy P0/P1 ngày 12-12-2026

Đã giới hạn đọc Homebrew Intel và ARM vào descriptor của từng prefix. Khi mở thư mục hoặc receipt, mã kiểm tra symlink và thiết bị ở từng thành phần bên dưới prefix. Thư mục symlink bị bỏ qua, còn lỗi quyền đọc vẫn xuất hiện trong báo cáo. Fixture giữ đường dẫn Intel `Homebrew/Cellar` trong phạm vi kiểm tra. Phần P1 của các nguồn inventory khác vẫn mở. Clean vẫn khóa.

| Kiểm tra | Kết quả |
| --- | --- |
| Smoke Swift trên fixture Homebrew | PASS. Cellar và Caskroom có symlink bị chặn, receipt thiếu quyền báo lỗi, Cellar Intel dự phòng vẫn đọc được. |
| Smoke Swift trên fixture scanner và safety | PASS. Scanner vẫn trả mục đọc được khi root khác thiếu quyền. Hủy và gửi lại xác nhận có kết quả riêng. Hardlink tạo sau preview bị chặn trước callback giả. |
| Compiler Swift 5.8.1 | PASS. Inventory typecheck cho macOS 13.0 x86_64 và arm64. Các tệp XCTest sửa trong lượt này qua bước kiểm tra cú pháp. |
| XCTest đầy đủ, kiểm tra `minos` của binary CI, volume lồng và smoke UI trên Ventura | NOT RUN. Local CLT báo thiếu module XCTest. Workflow macOS chuẩn bị `swift build --product DevCleaner`, kiểm tra `minos` là 13.0 và chạy `swift test`. |

Bộ XCTest còn có ca thay thư mục sau khi liệt kê bằng symlink. Các ca Review dùng `ReviewSelection` như giao diện. Go/no-go giữ theo kết luận ở đầu báo cáo.
