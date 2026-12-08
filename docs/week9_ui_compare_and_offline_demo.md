# Tuần 9 · Rà UI Android ↔ Web, demo offline và bàn giao APK cho Khiêm (#39)

## 1. Bộ ca đối chiếu cạnh nhau (chụp cả hai nền tảng)

| # | Nhóm | Thao tác | Kỳ vọng Android (Student mặc định) | Ghi chú đối chiếu Web |
|---|---|---|---|---|
| 1 | Kết quả | Nhập `https://vietcombank.com.vn.example.com/login` → Phân tích | Thẻ kết quả + X-Ray (domain `example.com`, subdomain `vietcombank.com.vn`) + Brand: subdomain, mismatch, từ khóa `login` | X-Ray giống Web; Brand giống nếu catalog có Vietcombank |
| 2 | Kết quả | `https://www.vietcombank.com.vn/` → Phân tích | Brand: "Khớp domain chính thức · Vietcombank (vietcombank.com.vn)" | Giống Web |
| 3 | Kết quả | `https://vietcombnak.com/` → Xem X-Ray | Brand: gần giống thương hiệu, khoảng cách 1; không gọi engine | Giống Web |
| 4 | Kết quả | `https://napas.com.vn/` → Phân tích | Brand: không khớp domain chính thức (NAPAS ngoài reference v1) | **Khác Web (catalog v2) — dự kiến** |
| 5 | Kết quả | `http://127.0.0.1/login` | X-Ray: IP, không domain đăng ký; Brand không có thương hiệu | Giống ý Web |
| 6 | Kết quả | `https://bücher.de/Path` | Hostname `xn--bcher-kva.de`, ghi chú IDNA | Dữ liệu giống Web |
| 7 | QR hợp lệ | Chọn `qr_url.png` (fixture) | Xem trước URL, **chưa** có kết quả; Xác nhận → kết quả | Web: cùng luồng xem lại rồi xác nhận |
| 8 | QR không phải URL | Chọn `qr_wifi.png`, `qr_bare_domain.png`, `qr_ftp.png` | Hiện nguyên văn + thông báo, không nút phân tích | **Khác Web có chủ đích** (Web nhận tên miền trần) |
| 9 | QR lỗi | `no_qr_noise.png`, `qr_two_different.png`, `too_many_pixels.png`, `unsupported.bmp` | Thông báo lỗi tương ứng; ô nhập không đổi | Web: có lỗi tương tự (không có "nhiều QR") |
| 10 | Loading | Chọn ảnh lớn (~3 MP) | "Đang đọc ảnh QR…", nút chọn bị khóa | Web: "Đang đọc ảnh…" |
| 11 | Lỗi engine | Build giả lập thiếu asset Student | Thẻ lỗi đỏ, nút Phân tích khóa, X-Ray/Brand vẫn chạy | — |
| 12 | Lỗi URL | `https://example.com:99999/` | "Không phân loại được" + X-Ray báo cổng sai + Brand "không kiểm tra được" | Giống ý Web |

Ảnh QR mẫu: `mobile/app/test/fixtures/qr/` (đưa lên điện thoại bằng `adb push <file> /sdcard/Download/`).

## 2. Demo khi tắt mạng (bật chế độ máy bay + tắt Wi-Fi trước khi mở app)

1. Mở app: engine hiển thị `Student MLP KD int8 … · mặc định`.
2. Nhập URL ca 1 → Phân tích → có kết quả, X-Ray, Brand (SHA-256 `6d434533…fbee6`, 45 thương hiệu).
3. Chọn ảnh QR ca 7 → xem trước → Xác nhận → có kết quả (ô nhập được điền sau khi xác nhận).
4. Chia sẻ một link từ trình duyệt/Zalo sang PhishGuardVN (menu Chia sẻ) → ô nhập được điền, **chưa** phân tích → bấm Phân tích.
5. Chuyển sang Teacher v2 → Phân tích lại cùng URL để đối chiếu.

## 3. Build, cài đặt, SHA

```bash
bash mobile/tool/sync_assets.sh
cd mobile/app && flutter pub get && flutter analyze && flutter test
cd ../packages/phishguard_features && dart test
cd ../../app && flutter build apk --release
sha256sum build/app/outputs/flutter-apk/app-release.apk
adb install -r build/app/outputs/flutter-apk/app-release.apk
git rev-parse HEAD   # commit đã build
```

## 4. Mẫu bằng chứng giao Khiêm

```
Commit: <sha>            Nhánh: feat/w9-android-qr-brand-xray
APK: app-release.apk     SHA-256: <sha256>
Thiết bị / Android: <model> / <version>      Chế độ máy bay: bật
flutter analyze: <kết quả>   flutter test: <x pass / y fail>   dart test (package): <kết quả>
Ca 1–12: [ ] Android chụp  [ ] Web chụp  [ ] khác biệt đã giải thích (xem mục khác biệt có chủ đích)
Demo offline: QR [ ]  Brand [ ]  X-Ray [ ]  Chia sẻ link [ ]
```
