# Tuần 9 · Android: QR từ ảnh, Brand Detector offline, URL X-Ray (#37)

Nhánh đề xuất: `feat/w9-android-qr-brand-xray`, tạo từ **HEAD của `feat/w8-android-student-default-share`**
(giữ nguyên toàn bộ thay đổi W8 và bản đồng bộ UI; không đưa gì vào PR #42).

Kiểm tra nền trước khi áp patch:

```bash
git fetch origin
git switch feat/w8-android-student-default-share && git status          # phải sạch
git merge-base --is-ancestor <SHA merge PR #33 trên main> HEAD && echo "đã có #33"
git switch -c feat/w9-android-qr-brand-xray
git apply --check ui_sync_w9.patch && git apply ui_sync_w9.patch        # chỉ sửa working tree
```

## Đã làm

| Hạng mục | Kết quả |
|---|---|
| QR từ ảnh | Chọn ảnh (file_selector, SAF, không cần quyền bộ nhớ) → đọc cục bộ trong isolate (image + zxing2) → xem lại payload → **xác nhận mới phân tích** bằng engine đang chọn (mặc định Student). Giải mã xong **không** tự phân tích. |
| Nội dung QR | URL http/https: xem trước + nút "Xác nhận và phân tích". Văn bản khác (tên miền trần, ftp:, WIFI:, tel:, URL nhúng trong câu, rỗng, khoảng trắng, quá dài): hiện nguyên văn + thông báo, **không thêm scheme, không có nút phân tích**. |
| Lỗi ảnh | Rỗng/quá 8 MiB, sai định dạng (chỉ PNG/JPEG/WebP, kiểm theo nội dung tệp), quá 4 megapixel, ảnh hỏng, không có QR, nhiều QR khác nhau, lỗi chọn tệp. Người dùng đóng hộp chọn tệp: về trạng thái chờ, không báo lỗi. |
| Loading | "Đang đọc ảnh QR…" + khóa nút chọn trong lúc giải mã. |
| Brand Detector | Tín hiệu theo quy tắc từ `brand_reference_v1.csv` đóng gói sẵn: thương hiệu, vị trí (nhãn domain / subdomain / path-query), chuỗi đối chiếu, khoảng cách chỉnh sửa, domain tham chiếu, trạng thái "khớp domain chính thức", SHA-256 danh mục. Khối **tách biệt** với nhãn Student/Teacher (không đọc, không ảnh hưởng kết quả engine). |
| URL X-Ray | Đã có từ W8 (hostname, domain đăng ký, subdomain, path). W9: đổi ký hiệu subdomain rỗng thành `—` như Web, thêm bộ test đối chiếu dữ liệu với Python. |

## Thay đổi mã (tóm tắt)

- `phishguard_features`: `scanBrandFeatures(..., events:)` ghi lại lý do bật feature (một nguồn logic duy nhất với giá trị
  feature; không truyền `events` thì hành vi y như cũ); mô hình `UrlInspection`/`BrandMatch`, `inspectParsedUrl`, `E2Extractor.inspect`.
- App mới: `qr_decoder.dart`, `qr_picker.dart`, `qr_payload.dart`; viết lại `qr_panel.dart`, `brand_panel.dart`; nối vào `home_page.dart`
  (QR nằm ngay dưới thẻ nhập, Brand ngay sau X-Ray).
- `pubspec.yaml`: thêm `file_selector ^1.1.0`, `image ^4.13.1`, `zxing2 ^0.2.4` (cùng ràng buộc với `apps/web/pubspec.yaml`).
  **Chạy `flutter pub get` và commit `pubspec.lock`**; mình không tạo được lockfile ở môi trường không có Flutter/mạng.
- Không đổi: Student mặc định, Teacher tùy chọn, scoring/ngưỡng, Share Intent, bootstrap, parser, contract.

## Test

- `phishguard_features/test/inspection_test.dart` + `fixtures/inspection_cases.json` (17 URL): so khớp từng trường với `inspect_url` của Python.
  Sinh lại: `python scripts/export_inspection_cases.py`.
- App: `qr_payload_test`, `qr_decoder_test` (ảnh QR thật PNG/JPEG/WebP, 2 mã, không mã, quá cỡ, BMP, hỏng), `qr_panel_test`,
  `brand_panel_test`, `w9_home_integration_test`.
- `skeleton_panels_test.dart` được thay: các test cũ khẳng định "QR/Brand chưa hoạt động, nút bị khóa" nên không còn đúng. Hai kiểm tra
  còn lại (hai khối có mặt, hiển thị engine đang chọn) giữ nguyên ý. Các test W8 khác không sửa.

## Khác biệt có chủ đích Android ↔ Web (để Khiêm không báo nhầm là lỗi)

1. **Catalog khác nhau.** Android dùng `brand-reference-v1` (45 thương hiệu, offline). Web hiển thị `brand-catalog-v2` (Hưng, #38).
   Cùng URL có thể khác ở "Khớp domain chính thức" (ví dụ NAPAS có ở Web, không có ở reference v1). Android hiển thị tên reference,
   số thương hiệu và SHA-256 để đối chiếu.
2. **Điểm so sánh X-Ray giữ nguyên dữ liệu, khác câu chữ** ở vài ghi chú (IP, IDNA/Punycode) vì test W8 khóa chuỗi Android.
3. **Android không có** ô "tên miền không cần https://" cho QR: QR chỉ nhận URL http/https (yêu cầu W9). Web nhận cả tên miền trần.
4. **Nhiều QR:** Web không phát hiện (đọc một mã). Android phát hiện cố gắng tối đa (xem Hạn chế).

## Hạn chế đã biết

- **Chưa biên dịch / chưa chạy test** trong môi trường soạn (không có Flutter/Dart). Cần `flutter analyze && flutter test` và
  `dart test` (package) trước khi tin. Rủi ro biên dịch cao nhất: các lời gọi `image`/`zxing2` trong `qr_decoder.dart` (sao chép từ
  `apps/web/lib/qr_image.dart` nên cùng API) và `file_selector` trên Android.
- **Phát hiện nhiều QR là cố gắng tối đa:** sau khi đọc cả ảnh, quét 9 cửa sổ nửa kích thước; thấy nội dung khác thì báo nhiều QR.
  Hai mã quá gần nhau hoặc một mã bị che có thể không được phát hiện. Hai mã cùng nội dung được coi là một.
- Ảnh JPEG xoay theo EXIF không được xoay lại (ZXing đọc được mã xoay).
- Fixture `inspection_cases.json` hiện được sinh bằng **chạy nguyên văn `brand_features.py` + `url_inspection.py`** với parser giả
  (không có `url_parser.py`/`features.py` trong gói bàn giao). Hãy chạy lại script trong repo thật; nếu parser thật cho khác (hiếm,
  các URL đều đơn giản) thì xem diff.
