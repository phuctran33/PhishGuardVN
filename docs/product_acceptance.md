# Kiểm thử và đồng bộ sản phẩm

| Luồng | Web | Android | Chrome Extension |
| --- | --- | --- | --- |
| Phân tích URL | Teacher Stacking v2 qua API | Student MLP KD int8 mặc định, Teacher v2 tùy chọn, offline | Teacher Stacking v2 qua API |
| Nhập liệu | Dán URL, tin nhắn, ảnh QR/OCR, lô và đối chiếu | Dán URL, Android Share, ảnh QR hoặc camera hệ thống | Liên kết HTTP(S) do người dùng chọn |
| URL X-Ray | API v3 | Parser và các đặc trưng E2 trong APK | Hostname đã kiểm tra |
| Brand Detector | Danh mục v3, đối chiếu trực tiếp, ngữ cảnh và gần đúng | Snapshot v3 của tên và miền, đối chiếu trực tiếp và ngữ cảnh | Nhãn ML |
| Similar Cases | Tra cứu corpus Train từ API | — | — |
| Lịch sử và báo cáo | Lịch sử trong phiên, báo cáo đã che hostname | JSON đặc trưng E2 khi người dùng yêu cầu | Kết quả của liên kết vừa chọn |
| Giao diện | Sáng, tối, hệ thống | Sáng, tối, hệ thống, dùng chung palette và font với Web | Popup và Options của Chrome |

## Hợp đồng URL

Giới hạn đầu vào là 4.096 Unicode code point. Khi nhập tên miền trần hoặc URL bắt đầu bằng `//`, X-Ray ghi rõ giả định HTTP. Android Share, QR Android và Chrome yêu cầu scheme HTTP(S). Các luồng trích từ tin nhắn trình bày URL ứng viên trước khi phân tích.

Hợp đồng từ chối userinfo, gạch chéo ngược, phần trăm trong hostname, hostname có dấu chấm cuối, IPv4 rút gọn hoặc có số 0 dẫn đầu, khoảng trắng, ký tự điều khiển và cổng sai. Tên miền quốc tế hợp lệ được hiển thị bằng hostname Punycode. API đối chiếu thêm PSL trước khi suy luận. Nội dung URL hợp lệ đi nguyên văn vào hợp đồng suy luận đã khóa. [Fixture dùng chung](../tests/fixtures/url_input_cases.json) · [API contract](api_contract.md)

## Quyền riêng tư và hạn mức

API phân tích chuỗi URL với tài nguyên đã đóng gói. Web gửi URL đến API sau thao tác kiểm tra. QR và OCR được đọc trên thiết bị người dùng. Web lưu theme và giữ lịch sử đã che hostname trong phiên. Android lưu tùy chọn giao diện, xử lý URL và ảnh QR offline. Ảnh QR tối đa 8 MiB và 4 megapixel.

CORS cần origin cụ thể. API giới hạn JSON ở 64 KiB, nhận body trong 10 giây, xử lý tối đa 16 POST mỗi instance và một lượt suy luận mỗi process. API trả 429 khi quá tải. Readiness 204 yêu cầu Teacher, cả hai catalog và Similar Cases. [Smoke và rollback](deployment.md)

## Kiểm thử lại

- `python -m pytest -q --teacher-root=. --teacher-api` kiểm API và artifact thật. CI còn chạy QA độc lập từ `tests/week7/inspection_qa.py` và `tests/week8/similar_cases_qa.py`.
- `python scripts/benchmark_brand_inspection_v3.py --rounds 3 --output /tmp/brand-bench.json` chạy benchmark lịch sử. Ghi riêng 14 URL có dấu chấm hostname cuối bị hợp đồng mới từ chối. [Fixture đối chiếu bổ sung](../tests/fixtures/brand_product_review.json)
- `python scripts/export_mobile_brand_catalog.py --check` đối chiếu snapshot Android với catalog API. Script sync và bộ nạp Android kiểm Teacher và Student trên bytes gốc.
- `python3 tests/android_release_smoke.py APK --output test-results/android` chạy chính APK đã ký trên emulator. Workflow Android lưu commit, checksum và ảnh màn hình.
- `node scripts/qa_brand_v3_browser.cjs` kiểm release Web với Teacher qua API. [Cấu hình trình duyệt và thư mục bằng chứng](deployment.md)
