# Báo cáo tiến độ tuần 8 — Issue #37 (Android)

Trạng thái tài liệu: **đã cập nhật kết quả kiểm thử thực tế ngày 28/11/2026**. Các mục chưa thực hiện được ghi rõ, không suy đoán.

## 1. Nền tảng

| Mục | Giá trị |
|---|---|
| Integration SHA (H8.1) | `16c9c24072bc73628eae905256021eb24dfb4aa4` |
| Nhánh làm việc | `feat/w8-android-student-default-share` |
| SHA bàn giao (commit cuối của nhánh) | _điền sau khi commit_ |
| H8.1 Release | `android-h8.1-trial-2026-11-24` (tag remote trỏ đúng Integration SHA) |

H8.1 là mốc tích hợp ban đầu (Teacher mặc định, Student experimental). Các tài
liệu #29 mô tả đúng trạng thái đó. Issue #37 là thay đổi tiếp theo trong tuần 8.

## 2. Phạm vi đã triển khai

### P0
- **Student MLP KD int8 là engine mặc định** mỗi lần mở app (không lưu qua phiên).
  Teacher v2 là lựa chọn riêng để đối chiếu, **không phải fallback ngầm**.
- **Chọn engine và trạng thái:** hai `ChoiceChip`, dòng trạng thái hiển thị tên
  engine, `modelVersion` và ngưỡng; kết quả cũ bị xóa khi đổi văn bản hoặc engine.
- **Lỗi nạp rõ ràng:** Student lỗi thì app vẫn khởi động, hiển thị lỗi theo 6 loại
  (`missingAsset`, `invalidJson`, `schemaMismatch`, `hashMismatch`,
  `contractMismatch`, `modelInit`), khóa nút Phân tích, không gọi Teacher.
  Teacher lỗi mà Student nạp được thì Student vẫn hoạt động. Chỉ khi cả hai engine
  lỗi mới hiện màn hình lỗi (có Thử lại và, nếu extractor nạp được, trang parity).
- **Share Intent:** `ACTION_SEND` + `text/plain` + category `DEFAULT`; chỉ điền URL
  vào ô nhập, **không tự phân tích**; người dùng xác nhận bằng nút Phân tích.
- **URL X-Ray offline:** hostname, domain đăng ký thực tế, subdomain, path, ghi chú
  IP/IDNA; chạy độc lập với engine (cả khi Student lỗi, qua nút "Xem X-Ray").

### Khung cho tuần 9 (chưa hoạt động)
- `qr_panel.dart`: giao diện tĩnh 4 bước (chọn ảnh → giải mã offline → xem trước
  URL → xác nhận), nút chọn ảnh bị khóa, ghi "đang phát triển (tuần 9)". **Chưa có
  chọn file, giải mã, hay dependency QR.**
- `brand_panel.dart`: khối Brand Detector riêng, ghi "đang phát triển (tuần 9)".
  **Chưa tính tín hiệu thương hiệu nào.** `brand.dart` không bị đụng.

## 3. Quy tắc Share/QR

- Chỉ nhận chuỗi bắt đầu bằng `http://` hoặc `https://` (không phân biệt hoa thường).
- Tên miền trần và URL thiếu scheme **không** được coi là URL; không tự thêm scheme.
- `ftp://`, `file://`, `javascript:` bị bỏ qua (được đếm và báo).
- Dấu câu thừa ở cuối được cắt; ngoặc đóng chỉ bị cắt khi không có ngoặc mở tương ứng.
- Giới hạn 4096 tính theo **Unicode code point** (`String.runes.length`), không dùng
  `String.length` (UTF-16). Áp dụng cho từng URL, tính cả scheme.
- Nhiều URL: người dùng chọn từ danh sách, không tự chọn. Share mới nhất thắng nếu
  nhiều intent tới trước khi Dart lấy.
- Ô nhập đang có chữ sẽ bị thay bằng URL chia sẻ và banner nói rõ.
- URL sai nội dung (ví dụ cổng 99999) vẫn được điền; lỗi hiện ở bước phân tích/X-Ray.

## 4. Chống mất / chống trùng intent

- Kotlin giữ nội dung trong kho mức tiến trình tới khi Dart gọi
  `takePendingSharedText` (lấy rồi xóa): khởi động nguội và bootstrap chậm không mất.
- `onNewIntent` chỉ gửi thông báo `sharedTextAvailable`; nếu Dart chưa lắng nghe thì
  Dart tự lấy khi `HomePage` sẵn sàng.
- Bỏ qua intent có `FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY` và khi activity được khôi
  phục (`savedInstanceState != null`). Dart bỏ qua số thứ tự đã xử lý.
- Không ghi log nội dung chia sẻ.

## 5. File thay đổi

Sửa (6): `lib/main.dart`, `lib/src/bootstrap.dart`, `lib/src/home_page.dart`,
`android/app/src/main/AndroidManifest.xml`, `.../MainActivity.kt`,
`test/widget_test.dart`.

Thêm lib (9): `engine`, `load_error_text`, `result_card`, `share_channel`,
`shared_url_extractor`, `candidate_banner`, `xray_panel`, `qr_panel`, `brand_panel`.

Thêm test (7): `shared_url_extractor_test`, `share_channel_test`, `bootstrap_test`,
`home_page_engine_test`, `xray_panel_test`, `skeleton_panels_test`,
`support/engine_fakes`.

**Không đụng:** model, ngưỡng, định nghĩa feature, `student_*`, `teacher_*`,
`input_validation`, `extractor_loader`, `brand.dart`, `pubspec.yaml`, mọi asset.

## 5b. Hạn chế đã biết

- Thẻ Student dùng chung câu cảnh báo với Teacher. Student có recall thấp hơn
  Teacher ở cùng FPR trên tập phát triển (theo handoff của Phúc); UI chỉ nêu "mô
  hình nhẹ chạy offline, kết quả có thể khác Teacher v2" và không nêu số liệu.
- Parity Student 54+9 hiện chỉ nằm trong file test chưa commit; nó được chạy chỉ
  đọc làm cổng, không thuộc commit #37.
- Hành vi cổng mặc định (`:80`, `:443`) khi URL thiếu scheme trong canonicalizer
  Student chưa được đối chiếu với Python. Share không nhận URL thiếu scheme nên
  không ảnh hưởng tuần 8; cần kiểm lại khi làm QR.
- `launchMode="singleTop"` không đảm bảo `onNewIntent` trong mọi tình huống task;
  cần kiểm trên emulator (xem mục 7).

## 6. Kiểm thử tự động

Số test sạch (từ `git archive` của commit nhánh, không có file untracked) và số
working tree (có file untracked) **được ghi riêng**.

| Lệnh | Nơi chạy | Kết quả |
|---|---|---|
| `flutter analyze` | bản archive sạch | _điền_ |
| `flutter test` | bản archive sạch | _điền: x/x_ |
| `flutter test --no-pub` | working tree (gồm file untracked) | _điền: x/x_ |
| `dart test` (package `phishguard_features`) | bản archive sạch | _điền_ |
| Baseline `16c9c240` (archive) | thư mục tạm | _điền, kỳ vọng 54/54_ |

## 7. Kiểm thử thủ công trên emulator

Thiết bị: _điền_ (emulator/thiết bị thật), Android/API _điền_, ABI _điền_,
build mode _điền_.

| Kịch bản | Kỳ vọng | Kết quả |
|---|---|---|
| `aapt2 dump xmltree` | có `SEND`, `DEFAULT`, `text/plain` | _điền_ |
| `query-activities` SEND text/plain | liệt kê `MainActivity` | _điền_ |
| Explicit adb `-n` (chỉ chứng minh MainActivity xử lý intent) | điền ô, không phân tích | _điền_ |
| Implicit adb (resolver) | app xuất hiện, điền ô | _điền_ |
| Share sheet thật từ app khác | điền ô, không phân tích | _điền_ |
| Khởi động nguội (`force-stop`) | điền ô sau khi bootstrap | _điền_ |
| Khởi động ấm (foreground/background) | ô đổi, không phân tích | _điền_ |
| Share khi đang bootstrap (2 intent liên tiếp) | không mất, không trùng, mới nhất thắng | _điền_ |
| Xoay màn hình / mở lại từ Recents / `am kill` rồi mở lại | không điền lại | _điền_ |
| Airplane Mode: khởi động nguội, phân tích bằng Student, Share | hoạt động | _điền_ |
| Quyền APK (`aapt2 dump permissions`) | không có `INTERNET` | _điền_ |

## 8. APK bàn giao

| Mục | Giá trị |
|---|---|
| Tệp | `app-release.apk` (build trong thư mục tạm từ đúng commit bàn giao) |
| SHA-256 | _điền_ |
| Ký bằng | **debug key** (`build.gradle.kts` vẫn dùng cấu hình debug; không phải key phát hành) |
| Build | `flutter build apk --release` |
| Cài | `adb install -r app-release.apk` |
| Kiểm offline | _điền_ |

## 9. H8.2 (benchmark)

Tuần 8 **không có số đo mới** trong bản báo cáo này. Các số sơ bộ đã có trong tài
liệu #29 là đo trên emulator Pixel 6 (API 35); chế độ build, số lần đo và phương
pháp chưa được ghi đủ nên không được dùng làm bằng chứng cho thiết bị vật lý.
Nếu đo thêm, phải ghi: emulator hay thiết bị thật, Android/API, ABI, build mode
(không dùng debug), số lần đo và phương pháp.

## 10. Tiến độ QR và Brand Detector (tuần 9)

- **QR:** chỉ có khung giao diện. Kế hoạch: dùng `file_selector`, `image`, `zxing2`
  như Web, giới hạn 8 MiB / 4 megapixel / một mã mỗi ảnh / chỉ http(s); giải mã
  trong isolate; xem trước URL rồi xác nhận; sau xác nhận phân tích bằng engine
  đang chọn. Trước khi thêm dependency phải kiểm tương thích với Flutter 3.47.9,
  AGP 9.1.0, Kotlin 2.4.0 và Android trong một bản sao thử.
- **Brand Detector:** chỉ có khung giao diện. Dart hiện chỉ trả 8 feature tổng hợp;
  cần port `explain_brand_matches` (rule, brand_id, key, text, value, distance,
  official_brand_ids) bằng cách dùng chung `_scan` với đường tính feature để không
  lệch, và đối chiếu golden sinh từ `inspect_url` của Python. Brand signal luôn là
  khối kết quả riêng, không trộn vào nhãn phishing/benign.


---

# PHỤ LỤC — Kết quả xác minh thực tế ngày 28/11/2026

Phụ lục này bổ sung và làm rõ các ô kết quả còn trống ở những mục bên trên.

## 6. Kiểm thử tự động — Working tree

| Lệnh | Nơi chạy | Kết quả |
|---|---|---|
| `flutter analyze --no-pub` | `mobile/app` | Đạt — No issues found |
| `flutter test --no-pub` | `mobile/app`, sau bản sửa multi-URL | Đạt — 167/167 tests |
| `flutter test test/shared_url_extractor_test.dart` | `mobile/app` | Đạt — 46 tests |
| `flutter test test/home_page_engine_test.dart` | `mobile/app` | Đạt — 35 tests |
| `dart test` | `mobile/packages/phishguard_features` | Đạt — 294/294 tests |
| Teacher adapter parity | `mobile/app` | Đạt — 41/41, phishing=25, benign=16, failures=[] |
| SVM và Teacher full pipeline parity | `phishguard_features` | Đạt — 41/41; không có failures |
| Flutter analyze/test trên git archive sạch | Chưa thực hiện | Chưa xác minh |
| Baseline H8.1 archive 54/54 | Chưa thực hiện | Chưa xác minh |

Lưu ý: kết quả 167/167 là trên working tree có các file mới của Issue #37.
Không dùng kết quả này để khẳng định archive sạch đã đạt.

## 7. Kiểm thử thủ công trên Android Emulator

Thiết bị: Android Emulator, Android 15, API 35, ABI arm64-v8a.
Build mode: Release.

| Kịch bản | Kết quả |
|---|---|
| APK cài đặt và khởi chạy | Đạt |
| Student MLP KD int8 mặc định | Đạt |
| Chuyển Student/Teacher và nhận kết quả riêng | Đạt |
| Phân tích URL khi offline | Đạt |
| X-Ray `www.vietcombank.com.vn` | Đạt |
| X-Ray `vietcombank.com.vn.example.com/login` | Đạt |
| X-Ray `login.vietcombank.com.vn.example.org/signin` | Đạt |
| Share khởi động nguội | Đạt — điền URL, không tự phân tích |
| Share khi app đang mở | Đạt — thay URL cũ, không tự phân tích |
| Share nội dung không có URL | Đạt — có thông báo |
| Share hai URL phân cách bằng dấu phẩy | Đạt — hiện danh sách để chọn |
| Share một URL sai port | Đạt — báo port không hợp lệ |
| Share URL hợp lệ kèm URL sai | Đạt luồng chính — URL hợp lệ được đưa vào ô nhập; URL sai bị bỏ qua. Banner chưa nêu rõ URL sai đã bị bỏ qua |
| Share sheet từ ứng dụng nguồn thực tế | Chưa xác minh |
| Hai intent liên tiếp trong lúc bootstrap | Chưa xác minh |
| Xoay màn hình / Recents / am kill | Chưa xác minh |
| Kiểm thử Airplane Mode chính thức | Chưa xác minh; đã thử app khi emulator tắt Wi-Fi |
| `aapt2 dump xmltree` và query-activities | Chưa xác minh |

## 8. APK bàn giao thử

| Mục | Giá trị |
|---|---|
| Tệp | `mobile/app/build/app/outputs/flutter-apk/app-release.apk` |
| Build | `flutter build apk --release` — thành công |
| Kích thước | Khoảng 50.5 MB theo output build |
| SHA-256 | `c9d8e3614a5aaa0d03fd36f647c2563698fef4f66b79e02503dddb2b12375d07` |
| Cài đặt | `adb install -r` — Success |
| Chạy thử | Đã mở trên Android Emulator |
| Kiểm tra offline | App hoạt động khi emulator tắt Wi-Fi |
| Quyền INTERNET | Không có trong APK |
| Ký APK | Debug key theo cấu hình Gradle hiện tại; không phải signing key phát hành |

## 10. Tiến độ QR và Brand Detector

- QR: mới có khung giao diện tĩnh; chưa có chọn ảnh hoặc giải mã QR.
- Brand Detector: mới có khung giao diện; chưa tính tín hiệu thương hiệu.
- Hai hạng mục này được ghi nhận là phần hoàn thiện tuần 9, hạn 06/12/2026.

## 11. Giới hạn xác minh và bàn giao

- Chưa có đối chiếu ảnh Web/Android để xác nhận đồng bộ trực quan hoàn toàn.
- Chưa xác minh toàn bộ các kịch bản intent nâng cao liệt kê ở mục 7.
- APK SHA ở mục 8 là APK build từ working tree sau bản sửa multi-URL.
- SHA bàn giao cuối cùng của nhánh sẽ được bổ sung sau khi commit.
- Báo cáo không khẳng định các kiểm thử archive sạch hoặc baseline chưa chạy.

---

# 12. CHỐT TIẾN ĐỘ W8 — 29/11/2026

## 12.1. Phạm vi công việc

Báo cáo này ghi nhận phần phát triển Android W8 (23–29/11/2026)
trên nhánh `feat/w8-android-student-default-share`.

Mốc tích hợp Android ngày 25/11 sau PR #33 đã hoàn thành trước đó,
không thuộc phần bàn giao lại của báo cáo này.

## 12.2. Đối chiếu checklist W8

| Hạng mục | Kết quả chốt |
|---|---|
| Student MLP KD int8 (`student-mlp-kd-int8-v1`) mặc định | Đã triển khai và kiểm tra |
| Share sử dụng engine mặc định | Đã kiểm tra luồng chính |
| Hiển thị engine và xử lý lỗi nạp Student | Đã triển khai; chưa smoke test lỗi nạp thực tế |
| ACTION_SEND text/plain | Đã kiểm tra nhận URL và chờ xác nhận |
| App đóng / đang mở | Đã có kết quả kiểm thử trong phụ lục ngày 28/11 |
| Nội dung thiếu URL / nhiều URL / URL lỗi | Đã có kết quả kiểm thử trong phụ lục ngày 28/11 |
| Đồng bộ UI Android với Web | Đã tích hợp UI; chưa lưu đủ ảnh đối chiếu hai nền tảng |
| URL X-Ray offline | Đã triển khai parser Dart và kiểm tra cơ bản |
| Khung QR từ ảnh | Đã có UI skeleton; chức năng giải mã thuộc W9 |
| Khung Brand Detector | Đã có UI skeleton; chức năng nhận diện thuộc W9 |

QR và Brand Detector chưa phải tính năng hoàn chỉnh trong W8.
Hai hạng mục tiếp tục được thực hiện trong tuần 9.

## 12.3. Kiểm thử bổ sung ngày 29/11

- Flutter test: 167/167 tests passed trên working tree.
- Flutter analyze: không có lỗi; còn 3 gợi ý lint mức info.
- Android Share: chia sẻ `https://example.com` từ Chrome sang PhishGuard;
  URL được điền vào ô nhập, không tự phân tích.
- Student: phân tích URL thành công bằng
  `student-mlp-kd-int8-v1`; hiển thị engine, model ID, score,
  threshold và cảnh báo về giới hạn diễn giải.
- URL X-Ray: kiểm tra `https://example.com/login?redirect=https%3A%2F%2Fexample.org`;
  hiển thị hostname, registered domain, subdomain và path.
- APK Release mới: build thành công, cài đặt thành công trên Android 15
  Emulator API 35, ABI arm64-v8a; ứng dụng khởi chạy và giao diện hiển thị bình thường.

Lưu ý: các kiểm thử trên không thay thế cho kiểm thử toàn bộ ma trận
intent, lỗi nạp Student, Airplane Mode và đối chiếu ảnh Web/Android.

## 12.4. APK Release thử nghiệm — bản chốt ngày 29/11

| Mục | Giá trị |
|---|---|
| Tệp | `mobile/app/build/app/outputs/flutter-apk/app-release.apk` |
| Build | `flutter build apk --release` — thành công |
| Kích thước | 50.7 MB |
| SHA-256 | `c0c730f49151fc9dbcd8c423edf92a0c81434e21a2ac23d9dd772774d23af215` |
| Cài đặt | Thành công trên Android 15 Emulator |
| Khởi chạy | Thành công |
| Ký APK | Debug key theo cấu hình Gradle hiện tại; không phải signing key phát hành chính thức |

SHA-256 ở mục này là SHA của APK Release mới build ngày 29/11.
Nó thay thế SHA APK Release cũ được ghi tại mục 8 và phụ lục ngày 28/11
khi sử dụng làm bản thử nghiệm W8 mới nhất.

APK debug 88 MB không phải file APK Release dùng làm bản bàn giao thử nghiệm
trong mục này.

## 12.5. Kết luận và phần tiếp tục

W8 đã triển khai các hạng mục trọng tâm: Student mặc định, Android Share,
UI sync bước đầu và URL X-Ray offline. APK Release mới đã được build,
cài đặt và khởi chạy thành công.

Các giới hạn còn lại:
- Chưa có ảnh đối chiếu Web/Android được lưu làm bằng chứng.
- Chưa kiểm tra thủ công lỗi nạp Student.
- Một số kịch bản intent nâng cao và kiểm thử offline chính thức chưa hoàn tất.
- QR và Brand Detector mới có khung giao diện.

Kế hoạch W9 (30/11–06/12):
- Hoàn thiện QR từ ảnh: giải mã offline, xem trước URL và xác nhận trước phân tích.
- Hoàn thiện Brand Detector offline và đối chiếu golden/reference.
- Đối chiếu URL X-Ray Android với Web.
- Kiểm tra UI với các trạng thái kết quả, loading và lỗi.
- Demo các luồng QR, Brand Detector, X-Ray và Share offline.
