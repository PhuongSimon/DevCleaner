# Rà soát an toàn và tương thích macOS 13.0

Ngày 12-12-2026 · DevCleaner · HEAD `6cf5377` và các tệp đang phát triển trong workspace.

**NO-GO cho phát hành và Clean thật. GO cho kiểm thử cô lập và dry-run trên fixture.** Chưa có bằng chứng CI cho bản đang rà. Ngay cả khi CI đạt, thao tác Trash vẫn cần bảo đảm danh tính đích và có quy tắc chứng minh được khả năng tái tạo. Các bước tái hiện dưới đây chỉ dùng dữ liệu tổng hợp trong workspace và dịch vụ Trash giả.

`git diff HEAD` lúc bắt đầu chỉ chứa checkpoint. Mã ứng dụng, test, manifest và workflow đều chưa được Git theo dõi nên đã rà trực tiếp các tệp này. Số dòng bên dưới theo bản sau sửa. Đường dẫn mã Swift tính từ `Sources/`, đường dẫn test tính từ gốc repo.

## P0

Màn hình xem trước chỉ gọi `ReviewDryRun.run`. `CleanupExecutor.run` trả trạng thái khóa cho mọi mục đã chọn, kể cả khi có xác nhận nội bộ dành cho Trash. Lời gọi API chuyển Trash đã được gỡ khỏi app.

## P1 còn mở

### 1. Đích Trash có thể bị thay ngay sau khi xác minh

**Đã chặn trong mã app. Vẫn là điều kiện chặn để bật Clean.** `ReviewSnapshot.capture` kiểm tra các thành phần đường dẫn qua descriptor và đối chiếu metadata của cây. Sau khi nó trả về, cùng một đường dẫn có thể trỏ đến thư mục khác. Cây con cũng có thể thay đổi trong khi inode của thư mục đích giữ nguyên. Cả hai trường hợp đều đã được tái hiện bằng fixture ngay khi callback giả nhận URL.

- Bỏ adapter gọi `FileManager.trashItem`. API này và `NSWorkspace.recycle` nhận URL, tài liệu không cam kết đối chiếu cây đã duyệt tại thời điểm di chuyển. [FileManager](https://developer.apple.com/documentation/foundation/filemanager/trashitem%28at%3Aresultingitemurl%3A%29), [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace/recycle%28_%3Acompletionhandler%3A%29)
- File reference URL có thể theo đối tượng khi đổi đường dẫn. Điều đó chưa bảo đảm đối tượng vẫn thuộc thư mục cha được phép hoặc cây con vẫn khớp preview. Descriptor của thư mục cha cũng chưa ràng buộc danh tính của mục theo tên ở thời điểm đổi tên. [File reference URL](https://developer.apple.com/documentation/foundation/nsurl/filereferenceurl%28%29?language=objc)
- `SafetyPolicyTests` bao phủ thay thư mục đích, thay thư mục dự án và thêm tệp được bảo vệ trong thư mục con sau lần xác minh cuối. Ca riêng xác nhận API công khai giữ nguyên thư mục và cho chạy thử trên preview chưa dùng. Tổng cộng 17 ca đạt qua Swift với assertion tạm. Typecheck macOS 13.0 trên Intel và ARM đạt. XCTest, CI và Trash thật `NOT RUN`.

### 2. Quy tắc nhận diện thiếu bằng chứng để cho dọn thật

Kiểm tra đầu tệp ngay trên descriptor đã mở trong lúc tạo preview và chạy thử. Chặn `.class` có đầu tệp sai hoặc bị cắt ngắn, PCM hoặc Swift module sai chữ ký và `modules.timestamp` chứa dữ liệu. Mỗi tệp chỉ đọc tối đa 10 byte. Giao diện ghi rõ khả năng tạo lại chưa được xác minh. [Đặc tả JVM](https://docs.oracle.com/javase/specs/jvms/se17/html/jvms-4.html), [LLVM Clang ASTWriter](https://github.com/llvm/llvm-project/blob/main/clang/lib/Serialization/ASTWriter.cpp), [Swift ModuleFormat](https://github.com/swiftlang/swift/blob/main/lib/Serialization/ModuleFormat.h)

- Đầu tệp khớp vẫn có thể do người dùng tự tạo hoặc chép từ bản cài khác. Dấu hiệu định dạng chưa kiểm chứng toàn bộ tệp, nguồn tạo, bộ công cụ, phiên bản phụ thuộc hay bản sao phục hồi. Định dạng bọc khác có thể bị bỏ qua.
- Trước khi cho dọn một loại, cần chứng minh có thể khôi phục đúng nội dung. Với ModuleCache, cần biết SDK, toolchain và đầu vào còn sẵn. Với Maven và Gradle, cần kiểm tra nguồn, cấu hình build, plugin và phụ thuộc của đúng phiên bản. Một lần build phục hồi cần được xác minh riêng trong môi trường phù hợp. App không tự chạy build trong quá trình quét.
- Fixture kiểm tra tệp giả đổi đuôi, tệp bị cắt ngắn và đổi nội dung sau preview. Các ca hardlink và tệp được bảo vệ vẫn đạt. P1 về khả năng phục hồi và P1 về danh tính đích vẫn chặn Clean.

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

### JDK · 13-12-2026

Bộ quét JDK dùng descriptor của Library hệ thống, home, prefix Homebrew hoặc thư mục JAVA_HOME được cấu hình. Mỗi nguồn lấy thiết bị của thư mục gốc làm mốc. Không đi theo symlink để nhận diện bản cài. Vì vậy có thể thiếu JDK chỉ được giới thiệu qua liên kết. Nếu javac hợp lệ nhưng release bị chặn, báo JDK chưa biết phiên bản.

Ba ca trên fixture đạt qua Swift với assertion tạm, gồm nhận diện bình thường, liên kết trong bundle và liên kết qua JAVA_HOME hoặc Homebrew. Chưa kiểm thử mount lồng. Các nguồn inventory khác vẫn cần rà riêng. Giữ khóa Clean.

### Node.js, NVM và npm · 13-12-2026

NVM giữ descriptor gốc cho các bản Node và gói npm đi kèm. Các nguồn dùng chung giới hạn liệt kê và đo kích thước. Thư mục mặc định dưới home lấy home làm mốc. Prefix hệ thống và gốc cấu hình riêng lấy chính thư mục đó làm mốc. Chặn đổi thiết bị dưới mốc và không resolve symlink để khử trùng. Gói liên kết chỉ hiện tên liên kết. Bản Node chỉ có đường dẫn qua symlink có thể bị bỏ qua. Với Homebrew, quét trực tiếp keg có receipt để vẫn nhận diện được Node.

Đạt 8 ca fixture qua Swift với assertion tạm, gồm 4 ca mới về NVM, npm, Node toàn cục và Node trong Cellar. Chưa thử mount lồng hay chạy XCTest trên CI. P1 inventory còn mở ở các nguồn khác.

### Python, pyenv và venv · 13-12-2026

Quét framework, pyenv, prefix hệ thống và framework trong keg Python có receipt bằng descriptor. Với thư mục được chọn, đọc pyvenv.cfg trực tiếp hoặc trong .venv và venv dưới cùng mốc thiết bị. Từ chối metadata có nhiều hardlink. Gốc cấu hình riêng và từng thư mục chọn là các mốc độc lập. Bản cài chỉ có symlink có thể không hiện. Khi có nhiều bộ header, chỉ dùng bộ khớp nhánh phiên bản xác định được từ thư mục.

Đạt 12 ca fixture qua Swift với assertion tạm, gồm 3 ca mới và hồi quy venv. Chưa thử volume lồng, XCTest đầy đủ hoặc máy thật. P1 còn mở cho Maven, Gradle và Docker. Clean vẫn khóa.

### Maven và Gradle · 13-12-2026

Giữ descriptor của home hoặc thư mục wrapper đã cấu hình trong suốt quá trình tìm bản cài và kiểm tra tên JAR. Dùng prefix cho Homebrew, kiểm tra libexec của keg có receipt. Thư mục cài đặt được cấu hình riêng có mốc thiết bị riêng. Chặn symlink, kể cả launcher. Bản cài chỉ có liên kết có thể bị bỏ qua. Nếu nhiều JAR lõi cùng khớp, giữ phiên bản chưa biết và đánh dấu báo cáo chưa đầy đủ.

Trước sửa, 9 assertion thất bại khi kiểm tra liên kết. Sau sửa, 16 ca fixture đạt qua Swift với assertion tạm, gồm 4 ca mới. Typecheck Intel và ARM đạt. Volume lồng, XCTest và CI chưa chạy. Docker còn cần rà. Clean vẫn khóa.

### Docker · 13-12-2026

Đọc Info.plist và nhận diện CLI qua descriptor của Applications, home hoặc prefix. Kiểm tra CLI trong bundle để nhận diện cả khi đường dẫn ngoài là symlink. Chỉ truy vấn khi Desktop đang chạy và socket dưới home đúng loại, thuộc người dùng hiện tại và có một liên kết. Kiểm tra lại thiết bị và inode trước và sau từng GET. Bỏ phản hồi khi phát hiện thay đổi và dừng các truy vấn còn lại.

**Giới hạn P1 còn mở** — curl kết nối theo đường dẫn. Việc kiểm tra trước và sau không loại trừ trường hợp socket bị đổi rồi khôi phục trong lúc kết nối, cũng không xác thực tiến trình phía bên kia. Không coi đây là bảo đảm danh tính đầu cuối.

Trước sửa, 5 assertion lỗi trên fixture. Sau sửa, 21 ca đạt với assertion tạm. Trong ca Docker, tệp thường thay socket qua điều kiện loại tệp dành cho test, truy vấn dùng phản hồi giả. Có kiểm tra riêng mã mặc định từ chối tệp thường. Chưa thử Docker thật, volume lồng, XCTest hoặc CI. Clean vẫn khóa.
