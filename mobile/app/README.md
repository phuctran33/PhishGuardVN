# PhishGuardVN cho Android

Android dùng Student MLP KD int8 mặc định. Có thể chọn Teacher Stacking v2 trong cùng ứng dụng. Hai mô hình chạy offline với ngưỡng và đặc trưng của từng gói phát hành.

Dán URL hoặc nhận văn bản qua Android Share rồi xác nhận phân tích. Mục Quét mã QR nhận ảnh PNG, JPEG hoặc WebP và có thể chụp một ảnh qua camera hệ thống. URL X-Ray trình bày hostname và các phần của URL. Brand Detector đối chiếu catalog offline. Trong Cài đặt giao diện, chọn Sáng, Tối hoặc Theo hệ thống.

Bản ứng viên hiển thị cảnh báo sản phẩm trước chi tiết mô hình. Catalog offline
đối chiếu nhãn domain/tenant, từ ghép, lỗi gõ và ký tự dễ nhầm. Web còn trình
bày nhóm hệ chữ Unicode. Kết quả ghi rõ khi phần URL hoặc catalog chưa được
kiểm tra đầy đủ. [Báo cáo kiểm định và mức tương đương](../../reports/detection_quality.md)

## Chạy và kiểm thử

Cần Flutter 3.47.9, JDK 17, Android SDK 36 và NDK `28.2.13676358`.

~~~sh
# Từ thư mục gốc
bash mobile/tool/sync_assets.sh
cd mobile/app
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter run
~~~

Script sync sao chép PSL, reference E2, fixtures, Teacher và Student từ repo, rồi kiểm SHA-256 và kích thước. Catalog trình bày được kiểm bằng `python scripts/export_mobile_brand_catalog.py --check` từ thư mục gốc sau khi cài package Python.

## Build bản release

Tệp local `android/key.properties` nhận `storeFile`, `storePassword`, `keyAlias` và `keyPassword`. `storeFile` là đường dẫn tới keystore dự án, tuyệt đối hoặc tương đối từ thư mục `android/`. Git bỏ qua tệp cấu hình. Khi thiếu tệp này, Gradle tạo APK release chưa ký.

~~~sh
flutter build apk --release --target-platform android-arm64 --no-pub
apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
shasum -a 256 build/app/outputs/flutter-apk/app-release.apk
~~~

Từ thư mục gốc, dùng `python3 tests/android_release_smoke.py APK --output test-results/android` để kiểm chính APK đã ký trên emulator. `apksigner` nằm trong thư mục `build-tools/36.0.0` của Android SDK. Bản ký bằng khóa QA chỉ dành cho nghiệm thu. Bản phát hành dùng khóa dự án và ghi commit, version, SHA-256 và kết quả kiểm thử. [GitHub Releases](https://github.com/phuctran33/PhishGuardVN/releases)
