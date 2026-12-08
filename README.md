# PhishGuardVN

PhishGuardVN hỗ trợ người dùng kiểm tra dấu hiệu lừa đảo trong URL. Web và Chrome Extension gọi FastAPI để chạy Teacher Stacking v2. Android dùng Student MLP KD int8 mặc định và cho phép chọn Teacher v2 trên thiết bị.

## Sử dụng

- **Web** có URL X-Ray, Brand Detector, Similar Cases, đọc QR và OCR, trích liên kết từ tin nhắn, phân tích theo lô, đối chiếu URL và xuất báo cáo. [Mở Web](https://phishguardvn-demo.vercel.app/) · [Trạng thái API](https://phishguardvn-api.onrender.com/health)
- **Android** phân tích offline, nhận URL từ Android Share, đọc QR từ ảnh đã chọn hoặc chụp bằng camera hệ thống. Xem chữ ký và SHA-256 của APK trong ghi chú bản phát hành. [GitHub Releases](https://github.com/phuctran33/PhishGuardVN/releases) · [Chạy và build Android](mobile/app/README.md)
- **Chrome Extension** kiểm tra liên kết từ menu chuột phải. Tải ZIP trên trang Tiện ích Chrome, giải nén, bật Developer mode trong Chrome Extensions rồi chọn Load unpacked. Cấu hình API HTTPS trong Options. [Hướng dẫn](apps/extension/README.md)

Web và Extension gửi chuỗi URL tới API đã cấu hình. API phân tích bằng tài nguyên cục bộ. Android nạp model và catalog từ APK. Các nền tảng không tự mở URL đích.

Bản ứng viên hiển thị mức cảnh báo của sản phẩm cùng bằng chứng và phạm vi đã kiểm tra. Nhãn, điểm và ngưỡng ML nằm trong chi tiết. Benchmark mới kiểm tra các ngưỡng cảnh báo bổ sung và độ tổng quát hóa trên các cohort ngoài tập huấn luyện. [Báo cáo chất lượng phát hiện](reports/detection_quality.md)

| Thư mục | Nội dung |
| --- | --- |
| [apps/web](apps/web) và [apps/extension](apps/extension) | Web Flutter và Chrome Extension Manifest V3 |
| [mobile/app](mobile/app) và [mobile/packages](mobile/packages) | Android, extractor E2 Dart, giao diện Flutter dùng chung |
| [src/phishguard_vn](src/phishguard_vn) | FastAPI, phân loại URL và phân tích bằng chứng |
| [configs](configs), [models](models), [artifacts](artifacts) | Cấu hình đã khóa và các gói mô hình |
| [data](data), [notebooks](notebooks), [scripts](scripts), [reports](reports) | Dữ liệu, quy trình và kết quả nghiên cứu |
| [tests](tests) và [.github/workflows](.github/workflows) | Kiểm thử và kiểm tra bản build |

## Chạy local

Cần CPython 3.11, Flutter 3.47.9 và Node.js để chạy test Extension.

~~~sh
git clone https://github.com/phuctran33/PhishGuardVN.git
cd PhishGuardVN
python3.11 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements-teacher.txt -e '.[api,test,teacher]'
PHISHGUARD_BUNDLE_FORMAT=teacher PHISHGUARD_CORS_ORIGINS=http://127.0.0.1:3308 \
  python -m uvicorn phishguard_vn.api:app --host 127.0.0.1 --port 8000
~~~

Mở terminal thứ hai từ thư mục repo để chạy Web.

~~~sh
cd apps/web
flutter pub get --enforce-lockfile
flutter run -d web-server --web-hostname=127.0.0.1 --web-port=3308 \
  --dart-define=API_BASE_URL=http://127.0.0.1:8000
~~~

Mở `http://127.0.0.1:3308`. Xem hướng dẫn backend nếu dùng PowerShell. [Backend](docs/backend.md) · [Web](apps/web/README.md) · [Docker và triển khai](docs/deployment.md)

## Kiểm thử

Chạy tại thư mục gốc, trong môi trường Python vừa cài.

~~~sh
python -m pytest -q --teacher-root=. --teacher-api
python scripts/export_mobile_brand_catalog.py --check
node --test apps/extension/tests/*.test.mjs
(cd apps/web && flutter analyze && flutter test)
bash mobile/tool/sync_assets.sh
(cd mobile/app && flutter analyze && flutter test)
(cd mobile/packages/phishguard_features && dart pub get && dart analyze && dart test)
~~~

[Ma trận nền tảng và nghiệm thu](docs/product_acceptance.md) · [GitHub Actions](https://github.com/phuctran33/PhishGuardVN/actions)

## Machine learning

Official Test Gold/Silver có 4.332 URL, trong đó 487 là phishing.

| Model | Ngưỡng | ROC AUC | AP | Recall | FPR |
| --- | ---: | ---: | ---: | ---: | ---: |
| Teacher Stacking v2 | `0.6945740700635259` | 0,9506 | 0,7738 | 34,91% | 0,62% |
| Student MLP KD int8 | `0.72961075` | 0,9383 | 0,7137 | 32,44% | 0,70% |

Teacher bỏ sót 317 và Student bỏ sót 329 trong 487 mẫu phishing tại các ngưỡng trên. Cả 487 mẫu phishing chỉ có hostname và đến từ cùng một nguồn, nên tập kiểm thử này chưa đo khả năng phát hiện URL phishing có đường dẫn hoặc tham số. Điểm mô hình chưa được hiệu chuẩn thành xác suất an toàn. [Cách tái lập](docs/ml_evidence_handoff.md) · [Metric của sáu mô hình](reports/tables/official_test/metrics.csv) · [Nguồn dữ liệu](docs/data_sources.md)

[Tài liệu lịch sử](docs/project/history.md) · [Trích dẫn dữ liệu](CITATION.cff) · [Giấy phép](LICENSE)
